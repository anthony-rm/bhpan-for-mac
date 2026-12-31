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
        #expect(PathRules.originalName(fromConflict: "report (conflict 2026-12-22 21.45.03).pdf") == "report.pdf")
        #expect(PathRules.originalName(fromConflict: "report.pdf") == nil)
        #expect(PathRules.isConflictName(PathRules.conflictFileName(for: "a b.txt", at: date)))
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
        #expect(store.snapshot().recent.first?.bytesDone == 200)
        let failedID = store.begin(kind: .upload, name: "fail.bin", size: 10)
        store.end(failedID, ok: false, error: "HTTP 403")
        #expect(store.snapshot().recent.first?.error == "HTTP 403")
    }

    @Test func configDecodesNewDefaults() throws {
        let legacy = Data(#"{"localRoot":"~/x","syncIntervalSeconds":30,"mirrorEnabled":false,"language":"en"}"#.utf8)
        let config = try JSONDecoder().decode(AppConfig.self, from: legacy)
        #expect(config.localRoot == "~/x")
        #expect(config.hotkey == AppConfig.defaultHotkey)
        #expect(config.completionSound == false)
        #expect(config.uploadLibraryID == nil)
    }

    @Test func resumeKeyChangesWhenFileOrDestinationChanges() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("file.bin")
        try Data("12345678".utf8).write(to: url)
        let first = UploadResumeStore.key(fileURL: url, length: 8, parent: "gns://LIB", name: "file.bin", existingDocId: nil)
        let otherDest = UploadResumeStore.key(fileURL: url, length: 8, parent: "gns://OTHER", name: "file.bin", existingDocId: nil)
        #expect(first != otherDest)
        let store = UploadResumeStore(root: dir.appendingPathComponent("uploads"))
        let state = MultipartUploadState(key: first, filePath: url.path, fileSize: 8, fileModified: 0, parent: "gns://LIB",
                                         name: "file.bin", existingDocId: nil, uploadid: "u", docid: "d", rev: "r",
                                         chunkSize: 4, partCount: 2)
        store.save(state)
        #expect(store.load(key: first)?.uploadid == "u")
        store.remove(key: first)
        #expect(store.load(key: first) == nil)
        try Data("1234567890".utf8).write(to: url)
        let changed = UploadResumeStore.key(fileURL: url, length: 10, parent: "gns://LIB", name: "file.bin", existingDocId: nil)
        #expect(changed != first)
    }

    @Test func readPartSlicesFileByChunk() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("data.bin")
        let payload = Data((0..<10).map { UInt8($0) })
        try payload.write(to: url)
        let fd = open(url.path, O_RDONLY)
        defer { close(fd) }
        #expect(try BHPanClient.readPart(descriptor: fd, index: 1, chunkSize: 4, length: 10) == Data(payload[0..<4]))
        #expect(try BHPanClient.readPart(descriptor: fd, index: 2, chunkSize: 4, length: 10) == Data(payload[4..<8]))
        #expect(try BHPanClient.readPart(descriptor: fd, index: 3, chunkSize: 4, length: 10) == Data(payload[8..<10]))
    }

    @Test func completeResponseParsesMultilineAuthrequest() throws {
        let body = """
        --bnd
        Content-Type: text/xml

        <CompleteMultipartUpload><Part><PartNumber>1</PartNumber></Part></CompleteMultipartUpload>
        --bnd
        Content-Type: application/json

        {
          "authrequest": ["PUT", "https://up.test/finalize", "Content-Type: application/xml"]
        }
        --bnd--
        """
        let parsed = try #require(BHPanClient.parseCompleteResponse(body))
        #expect(parsed.xml.hasPrefix("<CompleteMultipartUpload>"))
        #expect(parsed.authrequest == ["PUT", "https://up.test/finalize", "Content-Type: application/xml"])
    }

    @Test func multipartUploadSignsPartsInBatchesAndReportsProgress() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        defer { StubURLProtocol.reset() }
        let payload = Data((0..<10).map { UInt8($0) })
        let url = dir.appendingPathComponent("ten.bin")
        try payload.write(to: url)
        let (client, session) = makeStubClient()
        defer { session.invalidateAndCancel() }
        StubURLProtocol.handler = { request in
            if (request.url?.path ?? "").hasSuffix("/file/osuploadpart") {
                let state = UploadStubState.shared
                let batch = state.batchIndex
                state.batchIndex += 1
                let ranges = [Array(1...2), Array(3...4), [5]]
                var map: [String: [String]] = [:]
                for index in ranges[min(batch, ranges.count - 1)] {
                    map[String(index)] = ["PUT", "https://up.test/part/\(index)?sig=batch\(batch)",
                                          "Content-Type: application/octet-stream"]
                }
                let data = try! JSONSerialization.data(withJSONObject: ["authrequests": map])
                return StubResponse(status: 200, headers: [:], chunks: [data])
            }
            if (request.url?.path ?? "").hasSuffix("/file/osinitmultiupload") {
                return StubResponse(status: 200, headers: [:],
                                    chunks: [Data(#"{"uploadid":"u1","docid":"gns://LIB/NEW","rev":"r1"}"#.utf8)])
            }
            if (request.url?.path ?? "").hasSuffix("/file/oscompleteupload") {
                let body = """
                --bnd
                Content-Type: text/xml

                <CompleteMultipartUpload><Part><PartNumber>1</PartNumber></Part></CompleteMultipartUpload>
                --bnd
                Content-Type: application/json

                {
                  "authrequest": ["PUT", "https://up.test/finalize", "Content-Type: application/xml"]
                }
                --bnd--
                """
                return StubResponse(status: 200, headers: ["Content-Type": "multipart/mixed"], chunks: [Data(body.utf8)])
            }
            if (request.url?.path ?? "").contains("/finalize") {
                return StubResponse(status: 200, headers: [:], chunks: [])
            }
            if (request.url?.path ?? "").hasSuffix("/file/osendupload") {
                return StubResponse(status: 200, headers: [:], chunks: [Data("{}".utf8)])
            }
            if (request.url?.path ?? "").hasPrefix("/part/") {
                let index = (request.url?.path ?? "").replacingOccurrences(of: "/part/", with: "")
                return StubResponse(status: 200, headers: ["ETag": "etag-\(index)"], chunks: [])
            }
            return StubResponse(status: 404, headers: [:], chunks: [])
        }
        UploadStubState.shared.batchIndex = 0
        let progress = ProgressRecorder()
        let uploaded = try await client.uploadChunked(parent: "gns://LIB", name: "ten.bin", existingDocId: nil,
                                                      fileURL: url, length: 10, isCancelled: nil,
                                                      progress: { done, total in progress.record(done: done, total: total) },
                                                      chunkSize: 2, partBatchSize: 2, maxConcurrentParts: 1)
        #expect(uploaded.docid == "gns://LIB/NEW")
        #expect(progress.last?.done == 10)
        #expect(progress.last?.total == 10)
        let partRequests = StubURLProtocol.requests.filter { ($0.url?.path ?? "").hasPrefix("/part/") }
        #expect(partRequests.count == 5)
        let signRequests = StubURLProtocol.requests.filter { ($0.url?.path ?? "").hasSuffix("/file/osuploadpart") }
        #expect(signRequests.count == 3)
    }

    @Test func multipartUploadResignsWhenPartSignatureExpired() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        defer { StubURLProtocol.reset() }
        let payload = Data("01234567".utf8)
        let url = dir.appendingPathComponent("eight.bin")
        try payload.write(to: url)
        UploadStubState.shared.batchIndex = 0
        let state = UploadResignState()
        StubURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/file/osinitmultiupload") {
                return StubResponse(status: 200, headers: [:],
                                    chunks: [Data(#"{"uploadid":"u1","docid":"gns://LIB/NEW","rev":"r1"}"#.utf8)])
            }
            if path.hasSuffix("/file/osuploadpart") {
                let resign = state.registerSign()
                let indexes = resign == 1 ? [1, 2] : [2]
                var map: [String: [String]] = [:]
                for index in indexes {
                    map[String(index)] = ["PUT", "https://up.test/part/\(index)?sig=\(resign)",
                                          "Content-Type: application/octet-stream"]
                }
                let data = try! JSONSerialization.data(withJSONObject: ["authrequests": map])
                return StubResponse(status: 200, headers: [:], chunks: [data])
            }
            if path.hasSuffix("/file/oscompleteupload") {
                let body = """
                --bnd
                Content-Type: text/xml

                <CompleteMultipartUpload><Part><PartNumber>1</PartNumber></Part></CompleteMultipartUpload>
                --bnd
                Content-Type: application/json

                {"authrequest": ["PUT", "https://up.test/finalize"]}
                --bnd--
                """
                return StubResponse(status: 200, headers: [:], chunks: [Data(body.utf8)])
            }
            if path.contains("/finalize") {
                return StubResponse(status: 200, headers: [:], chunks: [])
            }
            if path.hasSuffix("/file/osendupload") {
                return StubResponse(status: 200, headers: [:], chunks: [Data("{}".utf8)])
            }
            if path.hasPrefix("/part/") {
                let query = request.url?.query ?? ""
                if query.contains("sig=1") && path.hasSuffix("/part/2") {
                    return StubResponse(status: 403, headers: [:], chunks: [Data("expired".utf8)])
                }
                let index = path.replacingOccurrences(of: "/part/", with: "")
                return StubResponse(status: 200, headers: ["ETag": "etag-\(index)"], chunks: [])
            }
            return StubResponse(status: 404, headers: [:], chunks: [])
        }
        let (client, session) = makeStubClient()
        defer { session.invalidateAndCancel() }
        let uploaded = try await client.uploadChunked(parent: "gns://LIB", name: "eight.bin", existingDocId: nil,
                                                      fileURL: url, length: 8, isCancelled: nil, progress: nil,
                                                      chunkSize: 4, partBatchSize: 2, maxConcurrentParts: 1)
        #expect(uploaded.docid == "gns://LIB/NEW")
        #expect(state.signCalls == 2)
        let partPaths = StubURLProtocol.requests.filter { ($0.url?.path ?? "").hasPrefix("/part/") }
            .compactMap { $0.url?.absoluteString }
        #expect(partPaths.contains("https://up.test/part/2?sig=1"))
        #expect(partPaths.contains("https://up.test/part/2?sig=2"))
    }

    @Test func multipartUploadRetriesServerFailure() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        defer { StubURLProtocol.reset() }
        let payload = Data("0123".utf8)
        let url = dir.appendingPathComponent("four.bin")
        try payload.write(to: url)
        let attempts = AttemptCounter()
        StubURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/file/osinitmultiupload") {
                return StubResponse(status: 200, headers: [:],
                                    chunks: [Data(#"{"uploadid":"u1","docid":"gns://LIB/NEW","rev":"r1"}"#.utf8)])
            }
            if path.hasSuffix("/file/osuploadpart") {
                return StubResponse(status: 200, headers: [:],
                                    chunks: [Data(#"{"authrequests":{"1":["PUT","https://up.test/part/1"]}}"#.utf8)])
            }
            if path.hasSuffix("/file/oscompleteupload") {
                let body = """
                --bnd
                Content-Type: text/xml

                <CompleteMultipartUpload><Part><PartNumber>1</PartNumber></Part></CompleteMultipartUpload>
                --bnd
                Content-Type: application/json

                {"authrequest": ["PUT", "https://up.test/finalize"]}
                --bnd--
                """
                return StubResponse(status: 200, headers: [:], chunks: [Data(body.utf8)])
            }
            if path.contains("/finalize") {
                return StubResponse(status: 200, headers: [:], chunks: [])
            }
            if path.hasSuffix("/file/osendupload") {
                return StubResponse(status: 200, headers: [:], chunks: [Data("{}".utf8)])
            }
            if path.hasPrefix("/part/") {
                if attempts.increment() == 1 {
                    return StubResponse(status: 503, headers: [:], chunks: [Data("busy".utf8)])
                }
                return StubResponse(status: 200, headers: ["ETag": "etag-1"], chunks: [])
            }
            return StubResponse(status: 404, headers: [:], chunks: [])
        }
        let (client, session) = makeStubClient()
        defer { session.invalidateAndCancel() }
        let uploaded = try await client.uploadChunked(parent: "gns://LIB", name: "four.bin", existingDocId: nil,
                                                      fileURL: url, length: 4, isCancelled: nil, progress: nil,
                                                      chunkSize: 4, partBatchSize: 1, maxConcurrentParts: 1)
        #expect(uploaded.docid == "gns://LIB/NEW")
        #expect(attempts.value == 2)
    }

    private static func completeStub() -> StubResponse {
        let body = """
        --bnd
        Content-Type: text/xml

        <CompleteMultipartUpload><Part><PartNumber>1</PartNumber></Part></CompleteMultipartUpload>
        --bnd
        Content-Type: application/json

        {"authrequest": ["PUT", "https://up.test/finalize"]}
        --bnd--
        """
        return StubResponse(status: 200, headers: [:], chunks: [Data(body.utf8)])
    }

    @Test func multipartUploadResumesFromCheckpointWithoutReuploadingParts() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        defer { StubURLProtocol.reset() }
        let payload = Data("0123456789".utf8)
        let url = dir.appendingPathComponent("ten.bin")
        try payload.write(to: url)
        let resumeRoot = dir.appendingPathComponent("uploads", isDirectory: true)
        let store = UploadResumeStore(root: resumeRoot)
        let key = UploadResumeStore.key(fileURL: url, length: 10, parent: "gns://LIB", name: "ten.bin", existingDocId: nil)
        let mtime = ((try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)?
            .timeIntervalSince1970) ?? 0
        var saved = MultipartUploadState(key: key, filePath: url.path, fileSize: 10, fileModified: mtime,
                                         parent: "gns://LIB", name: "ten.bin", existingDocId: nil,
                                         uploadid: "u-saved", docid: "gns://LIB/NEW", rev: "r1",
                                         chunkSize: 4, partCount: 3)
        saved.etags["1"] = "etag-old"
        saved.sizes["1"] = 4
        store.save(saved)
        StubURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/file/osuploadpart") {
                let map: [String: [String]] = [
                    "1": ["PUT", "https://up.test/part/1"],
                    "2": ["PUT", "https://up.test/part/2"],
                    "3": ["PUT", "https://up.test/part/3"],
                ]
                let data = try! JSONSerialization.data(withJSONObject: ["authrequests": map])
                return StubResponse(status: 200, headers: [:], chunks: [data])
            }
            if path.hasSuffix("/file/oscompleteupload") { return Self.completeStub() }
            if path.contains("/finalize") { return StubResponse(status: 200, headers: [:], chunks: []) }
            if path.hasSuffix("/file/osendupload") { return StubResponse(status: 200, headers: [:], chunks: [Data("{}".utf8)]) }
            if path.hasPrefix("/part/") {
                let index = path.replacingOccurrences(of: "/part/", with: "")
                return StubResponse(status: 200, headers: ["ETag": "etag-\(index)"], chunks: [])
            }
            return StubResponse(status: 500, headers: [:], chunks: [Data("unexpected".utf8)])
        }
        let (client, session) = makeStubClient(resumeRoot: resumeRoot)
        defer { session.invalidateAndCancel() }
        let uploaded = try await client.uploadChunked(parent: "gns://LIB", name: "ten.bin", existingDocId: nil,
                                                      fileURL: url, length: 10, isCancelled: nil, progress: nil,
                                                      chunkSize: 4, partBatchSize: 2, maxConcurrentParts: 1)
        #expect(uploaded.docid == "gns://LIB/NEW")
        let partPaths = StubURLProtocol.requests.compactMap { request -> String? in
            let path = request.url?.path ?? ""
            return path.hasPrefix("/part/") ? path : nil
        }.sorted()
        #expect(partPaths == ["/part/2", "/part/3"])
        let initCalls = StubURLProtocol.requests.filter { ($0.url?.path ?? "").hasSuffix("/file/osinitmultiupload") }
        #expect(initCalls.isEmpty)
        #expect(store.load(key: key) == nil)
    }

    @Test func multipartUploadRestartsWhenSavedSessionExpired() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        defer { StubURLProtocol.reset() }
        let payload = Data("0123456789".utf8)
        let url = dir.appendingPathComponent("ten.bin")
        try payload.write(to: url)
        let resumeRoot = dir.appendingPathComponent("uploads", isDirectory: true)
        let store = UploadResumeStore(root: resumeRoot)
        let key = UploadResumeStore.key(fileURL: url, length: 10, parent: "gns://LIB", name: "ten.bin", existingDocId: nil)
        let mtime = ((try FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)?
            .timeIntervalSince1970) ?? 0
        var saved = MultipartUploadState(key: key, filePath: url.path, fileSize: 10, fileModified: mtime,
                                         parent: "gns://LIB", name: "ten.bin", existingDocId: nil,
                                         uploadid: "u-expired", docid: "gns://LIB/OLD", rev: "r0",
                                         chunkSize: 4, partCount: 3)
        saved.etags["1"] = "etag-old"
        saved.sizes["1"] = 4
        store.save(saved)
        let signCalls = AttemptCounter()
        StubURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/file/osinitmultiupload") {
                return StubResponse(status: 200, headers: [:],
                                    chunks: [Data(#"{"uploadid":"u-new","docid":"gns://LIB/NEW","rev":"r1"}"#.utf8)])
            }
            if path.hasSuffix("/file/osuploadpart") {
                if signCalls.increment() == 1 {
                    return StubResponse(status: 404, headers: [:], chunks: [Data("expired".utf8)])
                }
                let map: [String: [String]] = [
                    "1": ["PUT", "https://up.test/part/1"],
                    "2": ["PUT", "https://up.test/part/2"],
                    "3": ["PUT", "https://up.test/part/3"],
                ]
                let data = try! JSONSerialization.data(withJSONObject: ["authrequests": map])
                return StubResponse(status: 200, headers: [:], chunks: [data])
            }
            if path.hasSuffix("/file/oscompleteupload") { return Self.completeStub() }
            if path.contains("/finalize") { return StubResponse(status: 200, headers: [:], chunks: []) }
            if path.hasSuffix("/file/osendupload") { return StubResponse(status: 200, headers: [:], chunks: [Data("{}".utf8)]) }
            if path.hasPrefix("/part/") {
                let index = path.replacingOccurrences(of: "/part/", with: "")
                return StubResponse(status: 200, headers: ["ETag": "etag-\(index)"], chunks: [])
            }
            return StubResponse(status: 404, headers: [:], chunks: [])
        }
        let (client, session) = makeStubClient(resumeRoot: resumeRoot)
        defer { session.invalidateAndCancel() }
        let uploaded = try await client.uploadChunked(parent: "gns://LIB", name: "ten.bin", existingDocId: nil,
                                                      fileURL: url, length: 10, isCancelled: nil, progress: nil,
                                                      chunkSize: 4, partBatchSize: 2, maxConcurrentParts: 1)
        #expect(uploaded.docid == "gns://LIB/NEW")
        let initCalls = StubURLProtocol.requests.filter { ($0.url?.path ?? "").hasSuffix("/file/osinitmultiupload") }
        #expect(initCalls.count == 1)
        let partRequests = StubURLProtocol.requests.filter { ($0.url?.path ?? "").hasPrefix("/part/") }
        #expect(partRequests.count == 3)
    }

    @Test func multipartUploadPreservesCheckpointWhenPaused() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        defer { StubURLProtocol.reset() }
        let url = dir.appendingPathComponent("eight.bin")
        try Data("01234567".utf8).write(to: url)
        let resumeRoot = dir.appendingPathComponent("uploads", isDirectory: true)
        StubURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/file/osinitmultiupload") {
                return StubResponse(status: 200, headers: [:],
                                    chunks: [Data(#"{"uploadid":"u1","docid":"gns://LIB/NEW","rev":"r1"}"#.utf8)])
            }
            if path.hasSuffix("/file/osabortmultiupload") {
                return StubResponse(status: 200, headers: [:], chunks: [Data("{}".utf8)])
            }
            return StubResponse(status: 404, headers: [:], chunks: [])
        }
        let (client, session) = makeStubClient(resumeRoot: resumeRoot)
        defer { session.invalidateAndCancel() }
        do {
            _ = try await client.uploadChunked(parent: "gns://LIB", name: "eight.bin", existingDocId: nil,
                                               fileURL: url, length: 8, isCancelled: { true }, progress: nil,
                                               preserveCheckpointOnCancel: { true },
                                               chunkSize: 4, partBatchSize: 2, maxConcurrentParts: 1)
            Issue.record("expected cancellation")
        } catch is CancellationError {
            // expected
        }
        let key = UploadResumeStore.key(fileURL: url, length: 8, parent: "gns://LIB", name: "eight.bin", existingDocId: nil)
        let store = UploadResumeStore(root: resumeRoot)
        #expect(store.load(key: key)?.uploadid == "u1")
        try await Task.sleep(nanoseconds: 300_000_000)
        let aborts = StubURLProtocol.requests.filter { ($0.url?.path ?? "").hasSuffix("/file/osabortmultiupload") }
        #expect(aborts.isEmpty)
    }

    @Test func multipartUploadCancellationAbortsAndDropsCheckpoint() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        defer { StubURLProtocol.reset() }
        let url = dir.appendingPathComponent("eight.bin")
        try Data("01234567".utf8).write(to: url)
        let resumeRoot = dir.appendingPathComponent("uploads", isDirectory: true)
        StubURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            if path.hasSuffix("/file/osinitmultiupload") {
                return StubResponse(status: 200, headers: [:],
                                    chunks: [Data(#"{"uploadid":"u1","docid":"gns://LIB/NEW","rev":"r1"}"#.utf8)])
            }
            if path.hasSuffix("/file/osabortmultiupload") {
                return StubResponse(status: 200, headers: [:], chunks: [Data("{}".utf8)])
            }
            return StubResponse(status: 404, headers: [:], chunks: [])
        }
        let (client, session) = makeStubClient(resumeRoot: resumeRoot)
        defer { session.invalidateAndCancel() }
        do {
            _ = try await client.uploadChunked(parent: "gns://LIB", name: "eight.bin", existingDocId: nil,
                                               fileURL: url, length: 8, isCancelled: { true }, progress: nil,
                                               chunkSize: 4, partBatchSize: 2, maxConcurrentParts: 1)
            Issue.record("expected cancellation")
        } catch is CancellationError {
            // expected
        }
        let key = UploadResumeStore.key(fileURL: url, length: 8, parent: "gns://LIB", name: "eight.bin", existingDocId: nil)
        let store = UploadResumeStore(root: resumeRoot)
        #expect(store.load(key: key) == nil)
        try await Task.sleep(nanoseconds: 300_000_000)
        let aborts = StubURLProtocol.requests.filter { ($0.url?.path ?? "").hasSuffix("/file/osabortmultiupload") }
        #expect(aborts.count == 1)
    }

    private func makeExpiredStubClient() -> (client: BHPanClient, session: URLSession) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        let auth = UserSession(server: "https://bhpan.test", account: "a", clientId: "c", clientSecret: "s",
                               redirectURI: "http://127.0.0.1:8765/callback", accessToken: "tok", refreshToken: "rt",
                               expiresAt: Date().addingTimeInterval(-60))
        return (BHPanClient(session: auth, http: session, resumeStore: Self.testResumeStore()), session)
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

    private func makeStubClient(resumeRoot: URL? = nil) -> (client: BHPanClient, session: URLSession) {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: config)
        let auth = UserSession(server: "https://bhpan.test", account: "a", clientId: "c", clientSecret: "s",
                               redirectURI: "http://127.0.0.1:8765/callback", accessToken: "tok", refreshToken: "rt",
                               expiresAt: Date().addingTimeInterval(3600))
        let resume = resumeRoot.map { UploadResumeStore(root: $0) } ?? Self.testResumeStore()
        return (BHPanClient(session: auth, http: session, resumeStore: resume), session)
    }

    private static func testResumeStore() -> UploadResumeStore {
        UploadResumeStore(root: FileManager.default.temporaryDirectory
            .appendingPathComponent("bhpan-test-uploads", isDirectory: true))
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

final class UploadStubState: @unchecked Sendable {
    static let shared = UploadStubState()
    private let lock = NSLock()
    private var index = 0

    var batchIndex: Int {
        get { lock.lock(); defer { lock.unlock() }; return index }
        set { lock.lock(); index = newValue; lock.unlock() }
    }
}

final class UploadResignState: @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0

    func registerSign() -> Int {
        lock.lock(); defer { lock.unlock() }
        calls += 1
        return calls
    }

    var signCalls: Int {
        lock.lock(); defer { lock.unlock() }
        return calls
    }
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
