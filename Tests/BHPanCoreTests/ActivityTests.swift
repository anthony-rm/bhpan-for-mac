import Foundation
import Testing
@testable import BHPanCore

@Suite("Activity ledger, quota, cache stats")
struct ActivityTests {
    private func tempPaths() -> BHPanPaths {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bhpan-activity-\(UUID().uuidString)", isDirectory: true)
        return BHPanPaths(root: dir)
    }

    @Test func transfersMoveFromActiveToRecent() {
        let store = ActivityStore(paths: tempPaths())
        let first = store.begin(kind: .download, name: "a.pdf", size: 100)
        let second = store.begin(kind: .upload, name: "b.txt", size: 5)
        var snapshot = store.snapshot()
        #expect(snapshot.active.map(\.id) == [first, second])
        store.end(first, ok: true)
        store.end(second, ok: false)
        snapshot = store.snapshot()
        #expect(snapshot.active.isEmpty)
        #expect(snapshot.recent.count == 2)
        #expect(snapshot.recent.first?.id == second)
        #expect(snapshot.recent.first?.ok == false)
        #expect(snapshot.recent.last?.ok == true)
        #expect(snapshot.recent.allSatisfy { $0.endedAt != nil })
    }

    @Test func ledgerPersistsAcrossInstances() {
        let paths = tempPaths()
        let first = ActivityStore(paths: paths)
        let id = first.begin(kind: .download, name: "big.zip", size: 42)
        let second = ActivityStore(paths: paths)
        #expect(second.snapshot().active.map(\.id) == [id])
        second.end(id, ok: true)
        #expect(first.snapshot().recent.first?.name == "big.zip")
    }

    @Test func staleActiveEntriesArePruned() throws {
        let paths = tempPaths()
        try paths.ensureRoot()
        let old = TransferRecord(kind: .download, name: "stuck.bin", size: 7, startedAt: Date().timeIntervalSince1970 - 5000)
        let data = try JSONEncoder().encode(ActivityState(active: [old], recent: []))
        try data.write(to: paths.root.appendingPathComponent("activity.json"))
        let snapshot = ActivityStore(paths: paths).snapshot()
        #expect(snapshot.active.isEmpty)
        #expect(snapshot.recent.first?.ok == false)
    }

    @Test func recentIsCapped() {
        let store = ActivityStore(paths: tempPaths())
        for index in 0..<(ActivityStore.maxRecent + 5) {
            let id = store.begin(kind: .download, name: "f\(index)", size: 1)
            store.end(id, ok: true)
        }
        #expect(store.snapshot().recent.count == ActivityStore.maxRecent)
        #expect(store.snapshot().recent.first?.name == "f\(ActivityStore.maxRecent + 4)")
    }

    @Test func quotaFractions() throws {
        #expect(QuotaInfo(allocated: 200, used: 10).fraction == 0.05)
        #expect(QuotaInfo(allocated: 0, used: 10).fraction == 0)
        #expect(QuotaInfo(allocated: 10, used: 20).fraction == 1)
        let decoded = try JSONDecoder().decode(QuotaInfo.self, from: Data(#"{"allocated":214748364800,"used":10728072395}"#.utf8))
        #expect(decoded.allocated == 214748364800)
        #expect(decoded.used == 10728072395)
    }

    @Test func cacheAnalyzerStatsAllocatedBytes() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("bhpan-cache-\(UUID().uuidString)", isDirectory: true)
        let folder = root.appendingPathComponent("我的文档库/安泰_73246201/docs", isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let fileURL = folder.appendingPathComponent("note.txt")
        try Data(repeating: 0x41, count: 20_000).write(to: fileURL)
        let missingURL = folder.appendingPathComponent("missing.txt")

        let metadataFile = root.appendingPathComponent("metadata.json")
        let index = MetadataIndex(fileURL: metadataFile)
        let category = FinderItemRecord.categoryRecord(.personal)
        let library = FinderItemRecord(id: "lib1", parentId: category.id, name: "安泰_73246201", isDir: true, size: -1, rev: "", modified: 0, kind: .library)
        let docs = FinderItemRecord(id: "docs1", parentId: "lib1", name: "docs", isDir: true, size: -1, rev: "", modified: 0, kind: .folder)
        let note = FinderItemRecord(id: "note1", parentId: "docs1", name: "note.txt", isDir: false, size: 20_000, rev: "r", modified: 0, kind: .file)
        let missing = FinderItemRecord(id: "miss1", parentId: "docs1", name: "missing.txt", isDir: false, size: 10, rev: "r", modified: 0, kind: .file)
        await index.set([category, library, docs, note, missing])
        await index.save()

        let stats = await CacheAnalyzer.analyze(index: index, locationRoot: root, metadataFile: metadataFile)
        #expect(stats.records == 5)
        #expect(stats.files == 2)
        #expect(stats.downloadedFiles == 1)
        let allocated = CacheAnalyzer.allocatedBytes(atPath: fileURL.path)
        #expect(allocated > 0)
        #expect(stats.downloadedBytes == allocated)
        #expect(stats.metadataBytes > 0)
        #expect(CacheAnalyzer.allocatedBytes(atPath: missingURL.path) == 0)
        try? fm.removeItem(at: root)
        try? fm.removeItem(at: root.deletingLastPathComponent().appendingPathComponent("bhpan-cache"))
    }
}

@Suite("Domain enablement plist parsing")
struct DomainPlistTests {
    @Test func parsesEnabledFlag() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("bhpan-plist-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("Domains.plist")
        let trueData = try PropertyListSerialization.data(fromPropertyList: ["bhpan": ["Enabled": true, "DisplayName": "北航云盘"]], format: .xml, options: 0)
        try trueData.write(to: url)
        #expect(BHPanShared.domainEnabled(domainIdentifier: "bhpan", plistURL: url))
        let falseData = try PropertyListSerialization.data(fromPropertyList: ["bhpan": ["Enabled": false]], format: .binary, options: 0)
        try falseData.write(to: url)
        #expect(!BHPanShared.domainEnabled(domainIdentifier: "bhpan", plistURL: url))
        #expect(!BHPanShared.domainEnabled(domainIdentifier: "other", plistURL: url))
        #expect(!BHPanShared.domainEnabled(domainIdentifier: "bhpan", plistURL: dir.appendingPathComponent("missing.plist")))
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func probeOverridesStalePlist() {
        #expect(BHPanShared.resolvedEnabled(probe: true, plist: false))
        #expect(!BHPanShared.resolvedEnabled(probe: false, plist: true))
        #expect(BHPanShared.resolvedEnabled(probe: nil, plist: true))
        #expect(!BHPanShared.resolvedEnabled(probe: nil, plist: false))
    }
}
