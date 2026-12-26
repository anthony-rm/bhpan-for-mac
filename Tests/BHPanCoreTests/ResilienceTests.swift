import Foundation
import Testing
@testable import BHPanCore

@Suite("Cache indexing, change diff, resilient downloads", .serialized)
struct ResilienceTests {
    private func tempDir(_ prefix: String = "bhpan-resilience") throws -> URL {
        try makeTempDir(prefix)
    }

    @Test func metadataIndexReloadsAfterAnotherWriter() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("metadata.json")
        let writer = MetadataIndex(fileURL: url)
        let original = FinderItemRecord(id: "gns:A", parentId: "gns:P", docid: "gns://LIB/P/A", name: "a.txt",
                                        isDir: false, size: 1, rev: "r1", modified: 10, kind: .file)
        await writer.set([original])
        await writer.save()

        let reader = MetadataIndex(fileURL: url)
        #expect(await reader.record("gns:A")?.name == "a.txt")
        #expect(await reader.record(withDocidLeaf: "A")?.id == "gns:A")
        #expect(await reader.children(of: "gns:P").map(\.id) == ["gns:A"])

        var renamed = original
        renamed.name = "b.txt"
        await writer.set([renamed])
        await writer.save()

        await reader.reloadIfChanged()
        #expect(await reader.record("gns:A")?.name == "b.txt")
        #expect(await reader.children(of: "gns:P").map(\.id) == ["gns:A"])
    }

    @Test func metadataIndexRebuildsChildIndexOnMove() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let index = MetadataIndex(fileURL: dir.appendingPathComponent("metadata.json"))
        let item = FinderItemRecord(id: "gns:A", parentId: "gns:P1", docid: "gns://LIB/P1/A", name: "a.txt",
                                    isDir: false, size: 1, rev: "r1", modified: 10, kind: .file)
        await index.set([item])
        #expect(await index.children(of: "gns:P1").count == 1)

        var moved = item
        moved.parentId = "gns:P2"
        moved.docid = "gns://LIB/P2/A"
        await index.set([moved])
        #expect(await index.children(of: "gns:P1").isEmpty)
        #expect(await index.children(of: "gns:P2").map(\.id) == ["gns:A"])
        #expect(await index.record(withDocidLeaf: "A")?.id == "gns:A")
        #expect(await index.descendants(of: "gns:P2").map(\.id) == ["gns:A"])
    }

    @Test func saveSkipsUnchangedIndex() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("metadata.json")
        let index = MetadataIndex(fileURL: url)
        let record = FinderItemRecord(id: "gns:A", parentId: "root", docid: "gns://LIB/A", name: "a.txt",
                                      isDir: false, size: 1, rev: "r1", modified: 10, kind: .file)
        await index.set([record])
        await index.save()
        let firstStamp = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        await index.save()
        let secondStamp = try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        #expect(firstStamp == secondStamp)
        #expect(firstStamp != nil)
    }

    @Test func changeDiffReportsUpdatesAndDeletes() {
        let base = FinderItemRecord(id: "gns:A", parentId: "p", docid: "gns://L/A", name: "a.txt",
                                    isDir: false, size: 1, rev: "r1", modified: 10, kind: .file)
        var changed = base
        changed.rev = "r2"
        let fresh = FinderItemRecord(id: "gns:B", parentId: "p", docid: "gns://L/B", name: "b.txt",
                                     isDir: false, size: 2, rev: "r1", modified: 11, kind: .file)
        let diff = FinderChanges.diff(previous: [base], fresh: [changed, fresh])
        #expect(diff.updated.map(\.id) == ["gns:A", "gns:B"])
        #expect(diff.deleted.isEmpty)

        let removed = FinderChanges.diff(previous: [base, fresh], fresh: [base])
        #expect(removed.updated.isEmpty)
        #expect(removed.deleted == ["gns:B"])

        let same = FinderChanges.diff(previous: [base], fresh: [base])
        #expect(same.updated.isEmpty && same.deleted.isEmpty)
    }

    @Test func conflictFileNameSharedBetweenMirrorAndFinder() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let utc = TimeZone(identifier: "UTC")!
        let path = PathRules.conflictPath(for: "docs/report.pdf", at: date, timeZone: utc)
        let file = PathRules.conflictFileName(for: "report.pdf", at: date, timeZone: utc)
        #expect(path == "docs/" + file)
        #expect(UploadConflict.name(for: "report.pdf", date: date) == PathRules.conflictFileName(for: "report.pdf", at: date))
    }

    @Test func activityRecordsDownloadProgress() throws {
        let paths = BHPanPaths(root: try tempDir())
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let store = ActivityStore(paths: paths)
        let id = store.begin(kind: .download, name: "big.bin", size: 100)
        store.progress(id, done: 40, total: 200)
        let active = try #require(store.snapshot().active.first)
        #expect(active.bytesDone == 40)
        #expect(active.size == 200)
        store.end(id, ok: true)
        #expect(store.snapshot().recent.first?.bytesDone == 40)
    }

    private func makeExpiredStubClient() -> (client: BHPanClient, session: URLSession) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        let auth = UserSession(server: "https://bhpan.test", account: "a", clientId: "c", clientSecret: "s",
                               redirectURI: "http://127.0.0.1:8765/callback", accessToken: "tok", refreshToken: "rt",
                               expiresAt: Date().addingTimeInterval(-60))
        return (BHPanClient(session: auth, http: session), session)
    }

    @Test func refreshRejectionIsSessionExpired() async throws {
        defer { StubURLProtocol.reset() }
        StubURLProtocol.handler = { _ in
            StubResponse(status: 400, headers: [:], chunks: [Data(#"{"error":"invalid_grant"}"#.utf8)])
        }
        let (client, session) = makeExpiredStubClient()
        defer { session.invalidateAndCancel() }
        do {
            _ = try await client.quota()
            Issue.record("expected refresh failure")
        } catch let error as APIError {
            #expect(error.status == 401)
        } catch {
            Issue.record("unexpected error: \(error)")
        }
    }

    @Test func refreshServerErrorIsNotSessionExpired() async throws {
        defer { StubURLProtocol.reset() }
        StubURLProtocol.handler = { _ in
            StubResponse(status: 503, headers: [:], chunks: [Data("busy".utf8)])
        }
        let (client, session) = makeExpiredStubClient()
        defer { session.invalidateAndCancel() }
        do {
            _ = try await client.quota()
            Issue.record("expected refresh failure")
        } catch let error as APIError {
            #expect(error.status == 503)
        } catch {
            Issue.record("unexpected error: \(error)")
        }
    }

    @Test func refreshOfflineErrorIsNotSessionExpired() async throws {
        defer { StubURLProtocol.reset() }
        StubURLProtocol.handler = { _ in
            StubResponse(status: 0, headers: [:], chunks: [], immediateFailure: URLError(.notConnectedToInternet))
        }
        let (client, session) = makeExpiredStubClient()
        defer { session.invalidateAndCancel() }
        do {
            _ = try await client.quota()
            Issue.record("expected refresh failure")
        } catch let error as APIError {
            #expect(error.status == 0)
        } catch {
            Issue.record("unexpected error: \(error)")
        }
    }

    private func makeStubClient() -> (client: BHPanClient, session: URLSession) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        let auth = UserSession(server: "https://bhpan.test", account: "a", clientId: "c", clientSecret: "s",
                               redirectURI: "http://127.0.0.1:8765/callback", accessToken: "tok", refreshToken: "rt",
                               expiresAt: Date().addingTimeInterval(3600))
        return (BHPanClient(session: auth, http: session), session)
    }

    private func osdownloadStub(size: Int) -> StubResponse {
        let body = #"{"authrequest":["QUERY_STRING","https://dl.test/blob"],"size":\#(size)}"#
        return StubResponse(status: 200, headers: [:], chunks: [Data(body.utf8)])
    }

    @Test func downloadResumesFromPartialFileWithRange() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        defer { StubURLProtocol.reset() }
        let payload = Data("0123456789".utf8)
        StubURLProtocol.handler = { request in
            if (request.url?.path ?? "").hasSuffix("/file/osdownload") { return self.osdownloadStub(size: 10) }
            return StubResponse(status: 206, headers: ["Content-Range": "bytes 4-9/10", "Content-Length": "6"],
                                chunks: [Data(payload.dropFirst(4))])
        }
        let (client, session) = makeStubClient()
        defer { session.invalidateAndCancel() }
        let destination = dir.appendingPathComponent("blob.bin")
        try Data(payload.prefix(4)).write(to: destination.appendingPathExtension("part"))
        let progress = ProgressRecorder()
        let size = try await client.downloadCancellable(docid: "gns://LIB/BIG", to: destination, isCancelled: nil,
                                                        progress: { done, total in progress.record(done: done, total: total) })
        #expect(size == 10)
        #expect(try Data(contentsOf: destination) == payload)
        #expect(!FileManager.default.fileExists(atPath: destination.appendingPathExtension("part").path))
        #expect(progress.last?.done == 10)
        let ranges = StubURLProtocol.requests.compactMap { $0.value(forHTTPHeaderField: "Range") }
        #expect(ranges == ["bytes=4-"])
    }

    @Test func downloadRetriesTransientNetworkFailure() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        defer { StubURLProtocol.reset() }
        let payload = Data("hello world".utf8)
        let attempts = AttemptCounter()
        StubURLProtocol.handler = { request in
            if (request.url?.path ?? "").hasSuffix("/file/osdownload") { return self.osdownloadStub(size: payload.count) }
            let attempt = attempts.increment()
            if attempt == 1 {
                return StubResponse(status: 0, headers: [:], chunks: [], failure: URLError(.networkConnectionLost))
            }
            return StubResponse(status: 200, headers: ["Content-Length": "\(payload.count)"], chunks: [payload])
        }
        let (client, session) = makeStubClient()
        defer { session.invalidateAndCancel() }
        let destination = dir.appendingPathComponent("hello.txt")
        let size = try await client.downloadCancellable(docid: "gns://LIB/F", to: destination, isCancelled: nil)
        #expect(size == payload.count)
        #expect(try Data(contentsOf: destination) == payload)
        #expect(attempts.value == 2)
    }
}

final class AttemptCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int {
        lock.lock(); defer { lock.unlock() }
        return count
    }
    func increment() -> Int {
        lock.lock(); defer { lock.unlock() }
        count += 1
        return count
    }
}

final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [(done: Int64, total: Int64)] = []
    func record(done: Int64, total: Int64) {
        lock.lock(); defer { lock.unlock() }
        entries.append((done, total))
    }
    var last: (done: Int64, total: Int64)? {
        lock.lock(); defer { lock.unlock() }
        return entries.last
    }
}

struct StubResponse {
    var status: Int
    var headers: [String: String]
    var chunks: [Data]
    var failure: Error?
    var immediateFailure: Error? = nil
}

final class StubURLProtocol: URLProtocol {
    static let lock = NSLock()
    static var handler: ((URLRequest) -> StubResponse)?
    static var requests: [URLRequest] = []

    static func reset() {
        lock.lock()
        handler = nil
        requests = []
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let request = self.request
        Self.lock.lock()
        Self.requests.append(request)
        let handler = Self.handler
        Self.lock.unlock()
        guard let response = handler?(request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.unknown))
            return
        }
        if let failure = response.immediateFailure {
            client?.urlProtocol(self, didFailWithError: failure)
            return
        }
        let url = request.url ?? URL(string: "https://bhpan.test")!
        let http = HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1",
                                   headerFields: response.headers)!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        for chunk in response.chunks {
            client?.urlProtocol(self, didLoad: chunk)
        }
        if let failure = response.failure {
            // Let the loaded chunks reach the delegate before the connection drops.
            let client = self.client
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { [weak self] in
                guard let self else { return }
                client?.urlProtocol(self, didFailWithError: failure)
            }
        } else {
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
