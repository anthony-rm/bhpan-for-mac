import Foundation
import Testing
@testable import BHPanCore

@Suite("Feature support")
struct FeatureSupportTests {
    private func tempPaths() -> BHPanPaths {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("bhpan-feature-tests-\(UUID().uuidString)", isDirectory: true)
        return BHPanPaths(root: root)
    }

    @Test func webURLs() {
        let server = "https://bhpan.buaa.edu.cn"
        let file = WebURL.item(docid: "gns://LIB/FOLDER/OBJ", isDir: false, server: server)
        #expect(file?.absoluteString == "https://bhpan.buaa.edu.cn/anyshare/zh-cn/dir/LIB/FOLDER?sel=OBJ")
        let folder = WebURL.item(docid: "gns://LIB/FOLDER", isDir: true, server: server)
        #expect(folder?.absoluteString == "https://bhpan.buaa.edu.cn/anyshare/zh-cn/dir/LIB/FOLDER")
        let encoded = WebURL.item(docid: "gns://LIB/我的 文档/文件 a.pdf", isDir: false, server: server)
        #expect(encoded?.absoluteString.contains("%E6%88%91%E7%9A%84%20%E6%96%87%E6%A1%A3") == true)
        #expect(encoded?.absoluteString.contains("sel=%E6%96%87%E4%BB%B6%20a.pdf") == true)
        #expect(WebURL.shareLink(id: "ABC", server: server)?.absoluteString == "https://bhpan.buaa.edu.cn/link/ABC")
        #expect(WebURL.item(docid: "", isDir: false, server: server) == nil)
    }

    @Test func ownedLinkStoreRoundTrip() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let store = OwnedLinkStore(paths: paths)
        #expect(store.load().isEmpty)
        let never = OwnedShareLink(id: "L1", title: "Course", url: "https://bhpan.buaa.edu.cn/link/L1", docid: "gns://LIB/F", isDir: true,
                                   expiresAt: "1970-01-01T08:00:00+08:00", password: nil, accessedTimes: 3, limitedTimes: -1)
        #expect(never.expiresDate == nil)
        #expect(!never.isExpired())
        _ = try store.add(never)
        #expect(store.load().first?.accessedTimes == 3)
        #expect(store.load().first?.limitedTimes == -1)
        let expiring = OwnedShareLink(id: "L2", title: "Old", url: "https://bhpan.buaa.edu.cn/link/L2",
                                      expiresAt: "2020-01-01T00:00:00Z", password: "abcd")
        #expect(expiring.expiresDate != nil)
        #expect(expiring.isExpired())
        let links = try store.add(expiring)
        #expect(links.map(\.id) == ["L2", "L1"])
        _ = try store.add(OwnedShareLink(id: "L1", title: "Renamed", url: "https://bhpan.buaa.edu.cn/link/L1"))
        #expect(store.load().count == 2)
        #expect(store.load().first(where: { $0.id == "L1" })?.title == "Renamed")
        _ = try store.remove(id: "L2")
        #expect(store.load().map(\.id) == ["L1"])
        let attrs = try FileManager.default.attributesOfItem(atPath: paths.ownedLinksFile.path)
        #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func favoriteStoreRoundTrip() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let store = FavoriteStore(paths: paths)
        _ = try store.add(FavoriteItem(id: "gns:A", name: "Folder", docid: "gns://LIB/A", isDir: true))
        _ = try store.add(FavoriteItem(id: "gns:B", name: "File", isDir: false))
        _ = try store.add(FavoriteItem(id: "gns:A", name: "Folder 2", isDir: true))
        #expect(store.load().count == 2)
        #expect(store.load().first?.id == "gns:B")
        _ = try store.remove(id: "gns:A")
        #expect(store.load().map(\.id) == ["gns:B"])
    }

    @Test func pinStoreMatchesDescendants() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let store = PinStore(paths: paths)
        _ = try store.add(PinRecord(id: "gns:D", name: "Dir", docid: "gns://LIB/DIR", isDir: true))
        _ = try store.add(PinRecord(id: "gns:F", name: "File", docid: "gns://LIB/OTHER/FILE", isDir: false))
        #expect(store.contains(docid: "gns://LIB/DIR"))
        #expect(store.contains(docid: "gns://LIB/DIR/SUB/FILE"))
        #expect(!store.contains(docid: "gns://LIB/DIR2/FILE"))
        #expect(store.contains(docid: "gns://LIB/OTHER/FILE"))
        #expect(!store.contains(docid: "gns://LIB/OTHER/FILE2"))
        _ = try store.remove(id: "gns:D")
        #expect(!store.contains(docid: "gns://LIB/DIR/SUB"))
    }

    @Test func actionQueueDrainsOnce() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let store = ActionQueueStore(paths: paths)
        store.enqueue(ActionRequest(kind: .open, payload: "https://bhpan.buaa.edu.cn/link/X"))
        store.enqueue(ActionRequest(kind: .copy, payload: "https://bhpan.buaa.edu.cn/anyshare/zh-cn/dir/LIB"))
        let drained = store.drain()
        #expect(drained.count == 2)
        #expect(drained[0].kind == .open)
        #expect(drained[1].payload.hasSuffix("/dir/LIB"))
        #expect(store.drain().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: paths.actionsFile.path))
    }

    @Test func uploadConflictDetection() async throws {
        let api = FakeRemoteAPI()
        let folder = try await api.createDir(parent: "gns://LIB", name: "Folder")
        let temp = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: temp) }
        let original = temp.appendingPathComponent("note.txt")
        try Data("v1".utf8).write(to: original)
        let first = try await api.upload(parent: folder, name: "note.txt", existingDocId: nil, fileURL: original, length: 2)
        let entry = try await api.listDir(docid: folder).first { $0.name == "note.txt" }!
        let cachedRev = entry.rev

        try Data("v2 remote".utf8).write(to: original)
        _ = try await api.upload(parent: folder, name: "note.txt", existingDocId: first.docid, fileURL: original, length: 9)

        try Data("local edit".utf8).write(to: original)
        let conflict = try await api.uploadResolvingConflict(parentDocid: folder, name: "note.txt", existingDocid: first.docid,
                                                             cachedRev: cachedRev, fileURL: original, length: 10)
        guard case .conflictCopy(let copy, let copyName) = conflict else {
            Issue.record("expected conflict copy")
            return
        }
        #expect(copyName.hasPrefix("note (conflict "))
        #expect(copyName.hasSuffix(").txt"))
        #expect(copy.docid != first.docid)
        let entries = try await api.listDir(docid: folder)
        #expect(entries.count == 2)
        let originalData = api.nodes[first.docid]?.data ?? Data()
        #expect(String(decoding: originalData, as: UTF8.self) == "v2 remote")
        let copyData = api.nodes[copy.docid]?.data ?? Data()
        #expect(String(decoding: copyData, as: UTF8.self) == "local edit")

        let freshRev = entries.first { $0.docid == first.docid }!.rev
        try Data("v3".utf8).write(to: original)
        let overwrite = try await api.uploadResolvingConflict(parentDocid: folder, name: "note.txt", existingDocid: first.docid,
                                                              cachedRev: freshRev, fileURL: original, length: 2)
        guard case .overwritten(let updated) = overwrite else {
            Issue.record("expected overwrite")
            return
        }
        #expect(updated.docid == first.docid)
        let finalData = api.nodes[first.docid]?.data ?? Data()
        #expect(String(decoding: finalData, as: UTF8.self) == "v3")
    }

    @Test func conflictNameFormatting() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let withExt = UploadConflict.name(for: "report.final.pdf", date: date)
        #expect(withExt.hasPrefix("report.final (conflict "))
        #expect(withExt.hasSuffix(").pdf"))
        let noExt = UploadConflict.name(for: "README", date: date)
        #expect(noExt.hasPrefix("README (conflict "))
        #expect(noExt.hasSuffix(")"))
    }

    @Test func cancelRequestStoreRoundTrip() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let store = CancelRequestStore(paths: paths)
        #expect(!store.isRequested("T1"))
        store.request("T1")
        store.request("T1")
        #expect(store.isRequested("T1"))
        store.request("T2")
        #expect(store.isRequested("T2"))
        store.clear("T1")
        #expect(!store.isRequested("T1"))
        #expect(store.isRequested("T2"))
        store.clear("T2")
        let attrs = try FileManager.default.attributesOfItem(atPath: paths.cancelRequestsFile.path)
        #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
    }

    @Test func activityMarksCancelledTransfers() throws {
        let paths = tempPaths()
        defer { try? FileManager.default.removeItem(at: paths.root) }
        let store = ActivityStore(paths: paths)
        let id = store.begin(kind: .download, name: "big.bin", size: 100, identifier: "gns:BIG")
        store.end(id, ok: false, cancelled: true)
        let snapshot = store.snapshot()
        #expect(snapshot.active.isEmpty)
        let record = try #require(snapshot.recent.first)
        #expect(record.id == id)
        #expect(record.ok == false)
        #expect(record.cancelled == true)
        #expect(record.itemIdentifier == "gns:BIG")
        let completed = store.begin(kind: .upload, name: "small.txt", size: 1)
        store.end(completed, ok: true)
        #expect(store.snapshot().recent.first?.cancelled == nil)
    }

    @Test func cancellableOperationHonoursRequests() async throws {
        let start = Date()
        do {
            _ = try await CancellableOperation.run(isCancelled: { Date().timeIntervalSince(start) > 0.05 }) {
                try await Task.sleep(nanoseconds: 5_000_000_000)
                return 1
            }
            Issue.record("expected cancellation")
        } catch is CancellationError {
            #expect(Date().timeIntervalSince(start) < 3)
        }
        let value = try await CancellableOperation.run(isCancelled: { false }) { 42 }
        #expect(value == 42)
    }

    @Test func conflictDetectionFromDirectoryListing() {
        let now = Date()
        let entry = DirEntry(docid: "gns://LIB/D/FILE", name: "a.txt", isDir: false, size: 3, rev: "rev2", modified: now)
        #expect(UploadConflict.hasConflict(remote: [entry], existingDocid: "gns://OLD/FILE", cachedRev: "rev1"))
        #expect(!UploadConflict.hasConflict(remote: [entry], existingDocid: entry.docid, cachedRev: "rev2"))
        #expect(!UploadConflict.hasConflict(remote: [entry], existingDocid: entry.docid, cachedRev: ""))
        #expect(!UploadConflict.hasConflict(remote: [], existingDocid: entry.docid, cachedRev: "rev1"))
    }

    @Test func transferRecordDecodesLegacyWithoutIdentifier() throws {
        let legacy = #"{"id":"T1","kind":"download","name":"a.pdf","size":12,"startedAt":100.0,"endedAt":101.0,"ok":true}"#
        let record = try JSONDecoder().decode(TransferRecord.self, from: Data(legacy.utf8))
        #expect(record.id == "T1")
        #expect(record.itemIdentifier == nil)
        #expect(record.cancelled == nil)
        let modern = TransferRecord(id: "T2", kind: .upload, name: "b.pdf", size: 5, itemIdentifier: "gns:B")
        let encoded = try JSONEncoder().encode(modern)
        let decoded = try JSONDecoder().decode(TransferRecord.self, from: encoded)
        #expect(decoded.itemIdentifier == "gns:B")
    }

    @Test func offlinePolicyCoversPinnedFilesAndFolderDescendants() {
        let folder = PinRecord(id: "gns:F", name: "Docs", docid: "gns://LIB/DOCS", isDir: true)
        let file = PinRecord(id: "gns:A", name: "a.txt", docid: "gns://LIB/A", isDir: false)
        let pins = [folder, file]
        #expect(OfflinePolicy.directPin(docid: "gns://LIB/DOCS", pins: pins))
        #expect(OfflinePolicy.covers(docid: "gns://LIB/DOCS", pins: pins))
        #expect(OfflinePolicy.covers(docid: "gns://LIB/DOCS/sub/deep.txt", pins: pins))
        #expect(!OfflinePolicy.directPin(docid: "gns://LIB/DOCS/sub/deep.txt", pins: pins))
        #expect(OfflinePolicy.directPin(docid: "gns://LIB/A", pins: pins))
        #expect(OfflinePolicy.covers(docid: "gns://LIB/A", pins: pins))
        #expect(!OfflinePolicy.covers(docid: "gns://LIB/AB", pins: pins))
        #expect(!OfflinePolicy.covers(docid: "gns://LIB/OTHER", pins: pins))
        #expect(!OfflinePolicy.covers(docid: "", pins: pins))
    }

    @Test func actionRequestSupportsShareKind() throws {
        let request = ActionRequest(kind: .share, payload: "gns:ITEM")
        let decoded = try JSONDecoder().decode(ActionRequest.self, from: try JSONEncoder().encode(request))
        #expect(decoded == request)
        #expect(ActionRequest.Kind(rawValue: "share") == .share)
    }

    @Test func parsesServerOwnShareLinksPage() throws {
        let json = #"{"entries":[{"doc":{"id":"gns://LIB/FOLDER","path":"LIB/Folder","type":"folder"},"link_configs":[{"id":"AAA","title":"Folder","allow":["display","preview","download","create","modify"],"created_at":"2026-12-21T20:37:19+08:00","expires_at":"1970-01-01T08:00:00+08:00","password":"","accessed_times":12,"limited_times":-1}]},{"doc":{"id":"gns://LIB/FILE","path":"LIB/a.zip","type":"file"},"link_configs":[{"id":"BBB","title":"","allow":["display","download"],"created_at":"2026-10-20T22:12:52+08:00","password":"1234","accessed_times":0,"limited_times":5}]}],"total_count":5}"#
        let page = try BHPanClient.parseOwnShareLinksPage(Data(json.utf8), server: "https://bhpan.buaa.edu.cn")
        #expect(page.entries == 2)
        #expect(page.total == 5)
        #expect(page.links.count == 2)
        let first = try #require(page.links.first)
        #expect(first.id == "AAA")
        #expect(first.title == "Folder")
        #expect(first.docid == "gns://LIB/FOLDER")
        #expect(first.isDir == true)
        #expect(first.path == "LIB/Folder")
        #expect(first.password == nil)
        #expect(first.accessedTimes == 12)
        #expect(first.limitedTimes == -1)
        #expect(first.expiresDate == nil)
        #expect(first.url == "https://bhpan.buaa.edu.cn/link/AAA")
        #expect(first.allowList == ["display", "preview", "download", "create", "modify"])
        #expect(first.allowsPreview && first.allowsDownload && first.allowsUpload)
        let second = try #require(page.links.last)
        #expect(second.isDir == false)
        #expect(second.title == "")
        #expect(second.password == "1234")
        #expect(second.limitedTimes == 5)
        #expect(second.allowsPreview == false && second.allowsDownload && second.allowsUpload == false)
    }
}
