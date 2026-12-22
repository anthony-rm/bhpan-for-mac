import Foundation
import Testing
@testable import BHPanCore

@Suite("Finder metadata index & identifiers")
struct FileProviderSupportTests {
    private func tempURL(_ name: String) -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("bhpan-idx-\(UUID().uuidString)-\(name)")
    }

    @Test func categoryIdentifiersRoundTrip() {
        for category in LibraryCategory.allCases {
            let id = FinderIdentifiers.category(category)
            #expect(FinderIdentifiers.asCategory(id) == category)
        }
        #expect(FinderIdentifiers.asCategory("gns://abc") == nil)
        #expect(FinderIdentifiers.isLibraryOrContent("gns://abc"))
        #expect(!FinderIdentifiers.isLibraryOrContent(FinderIdentifiers.category(.personal)))
    }

    @Test func childrenPruneAndSort() async throws {
        let index = MetadataIndex(fileURL: tempURL("meta.json"))
        let dir = FinderItemRecord(id: "d1", parentId: "root", name: "b-folder", isDir: true, size: -1, rev: "", modified: 0, kind: .folder)
        let file = FinderItemRecord(id: "f1", parentId: "root", name: "a.txt", isDir: false, size: 3, rev: "r1", modified: 0, kind: .file)
        let stale = FinderItemRecord(id: "old", parentId: "root", name: "old.txt", isDir: false, size: 1, rev: "r0", modified: 0, kind: .file)
        await index.setChildren(of: "root", records: [stale])
        await index.setChildren(of: "root", records: [file, dir])
        let children = await index.children(of: "root")
        #expect(children.map(\.id) == ["d1", "f1"])
        #expect(await index.record("old") == nil)
        #expect(await index.record("d1")?.isDir == true)
    }

    @Test func subtreeRemovalAndDescendants() async throws {
        let index = MetadataIndex(fileURL: tempURL("meta.json"))
        let parent = FinderItemRecord(id: "p", parentId: "root", name: "p", isDir: true, size: -1, rev: "", modified: 0, kind: .folder)
        let child = FinderItemRecord(id: "c", parentId: "p", name: "c", isDir: true, size: -1, rev: "", modified: 0, kind: .folder)
        let grandchild = FinderItemRecord(id: "g", parentId: "c", name: "g.txt", isDir: false, size: 1, rev: "r", modified: 0, kind: .file)
        let sibling = FinderItemRecord(id: "s", parentId: "root", name: "s.txt", isDir: false, size: 1, rev: "r", modified: 0, kind: .file)
        await index.set([parent, child, grandchild, sibling])
        #expect(Set(await index.descendants(of: "p").map(\.id)) == ["c", "g"])
        await index.removeSubtree("p")
        #expect(await index.record("p") == nil)
        #expect(await index.record("c") == nil)
        #expect(await index.record("g") == nil)
        #expect(await index.record("s") != nil)
    }

    @Test func persistsAcrossInstances() async throws {
        let url = tempURL("meta.json")
        let first = MetadataIndex(fileURL: url)
        let record = FinderItemRecord(id: "x", parentId: "root", name: "x.txt", isDir: false, size: 9, rev: "rev1", modified: 100, kind: .file)
        await first.set([record])
        await first.save()
        let second = MetadataIndex(fileURL: url)
        #expect(await second.record("x") == record)
    }

    @Test func recordFromDirEntry() {
        let entry = DirEntry(docid: "gns://1/2", name: "notes.docx", isDir: false, size: 42, rev: "R1", modified: Date(timeIntervalSince1970: 1000))
        let record = FinderItemRecord.entryRecord(entry, parentId: "gns://1")
        #expect(record.kind == .file)
        #expect(record.parentId == "gns://1")
        #expect(record.size == 42)
        #expect(record.modified == 1000)
        let dirEntry = DirEntry(docid: "gns://1/3", name: "folder", isDir: true, size: -1, rev: "", modified: .distantPast)
        #expect(FinderItemRecord.entryRecord(dirEntry, parentId: "gns://1").kind == .folder)
    }

    @Test func configDecodesOlderFilesWithoutNewFields() throws {
        let legacy = #"{"localRoot":"~/北航云盘","enabledLibraryIds":["gns://a"],"syncIntervalSeconds":60}"#
        let config = try JSONDecoder().decode(AppConfig.self, from: Data(legacy.utf8))
        #expect(config.enabledLibraryIds == ["gns://a"])
        #expect(config.mirrorEnabled == false)
        #expect(config.language == "system")
    }
}
