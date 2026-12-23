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
        #expect(FinderIdentifiers.isLibraryOrContent("gns:ABC"))
        #expect(!FinderIdentifiers.isLibraryOrContent(FinderIdentifiers.category(.personal)))
    }

    @Test func stableIdentifiersSurviveMoves() {
        let docid = "gns://libA/folderA/OBJ1"
        #expect(FinderIdentifiers.docidLeaf(docid) == "OBJ1")
        #expect(FinderIdentifiers.stableIdentifier(forDocid: docid) == "gns:OBJ1")
        #expect(FinderIdentifiers.stableIdentifier(forDocid: "gns://libA/OBJ1") == "gns:OBJ1")
        #expect(FinderIdentifiers.stableIdentifier(forDocid: "gns://libA/newParent/OBJ1") == "gns:OBJ1")
        #expect(FinderIdentifiers.stableIdentifier(forDocid: "plain") == "plain")
        #expect(FinderIdentifiers.docid("gns://libA/folderA/OBJ1", replacingPrefix: "gns://libA/folderA", with: "gns://libA/folderB") == "gns://libA/folderB/OBJ1")
        #expect(FinderIdentifiers.docid("gns://libA/folderA", replacingPrefix: "gns://libA/folderA", with: "gns://libA/folderB") == "gns://libA/folderB")
        #expect(FinderIdentifiers.docid("gns://libA/other/OBJ1", replacingPrefix: "gns://libA/folderA", with: "gns://libA/folderB") == "gns://libA/other/OBJ1")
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
        let record = FinderItemRecord.entryRecord(entry, parentId: "gns:1")
        #expect(record.kind == .file)
        #expect(record.parentId == "gns:1")
        #expect(record.id == "gns:2")
        #expect(record.docid == "gns://1/2")
        #expect(record.size == 42)
        #expect(record.modified == 1000)
        let dirEntry = DirEntry(docid: "gns://1/3", name: "folder", isDir: true, size: -1, rev: "", modified: .distantPast)
        #expect(FinderItemRecord.entryRecord(dirEntry, parentId: "gns:1").kind == .folder)
        let library = FinderItemRecord.libraryRecord(Library(id: "gns://LIB1", name: "个人文档库", category: .personal))
        #expect(library.id == "gns:LIB1")
        #expect(library.docid == "gns://LIB1")
    }

    @Test func legacyCacheWithoutDocidDecodes() async throws {
        let url = tempURL("meta-legacy.json")
        let legacy = #"{"version":1,"items":{"gns://lib/folder/OBJ1":{"id":"gns://lib/folder/OBJ1","parentId":"gns:folder","name":"a.txt","isDir":false,"size":3,"rev":"r1","modified":100,"kind":"file"}}}"#
        try Data(legacy.utf8).write(to: url)
        let index = MetadataIndex(fileURL: url)
        let record = await index.record("gns://lib/folder/OBJ1")
        #expect(record?.docid == "gns://lib/folder/OBJ1")
        #expect(record?.name == "a.txt")
        #expect(record?.offline == false)
        #expect(record?.pinned == false)
        #expect(await index.record(withDocidLeaf: "OBJ1")?.id == "gns://lib/folder/OBJ1")
    }

    @Test func finderRecordKeepsCloudCreationAndModificationDates() throws {
        let entry = DirEntry(docid: "gns://LIB/F", name: "f.txt", isDir: false, size: 3, rev: "r1",
                             modified: Date(timeIntervalSince1970: 2000),
                             created: Date(timeIntervalSince1970: 1000))
        let record = FinderItemRecord.entryRecord(entry, parentId: FinderIdentifiers.root)
        let data = try JSONEncoder().encode(record)
        let decoded = try JSONDecoder().decode(FinderItemRecord.self, from: data)
        #expect(decoded.created == 1000)
        #expect(decoded.modified == 2000)
        #expect(decoded.createdDate == Date(timeIntervalSince1970: 1000))

        let library = Library(id: "gns://LIB", name: "Lib", category: .personal, rev: "r",
                              created: Date(timeIntervalSince1970: 3000), modified: Date(timeIntervalSince1970: 4000))
        let libRecord = FinderItemRecord.libraryRecord(library)
        #expect(libRecord.created == 3000)
        #expect(libRecord.modified == 4000)
        #expect(Date.bhDate(iso: "2023-09-02T03:59:14Z") == Date(timeIntervalSince1970: 1693627154))
    }

    @Test func configDecodesOlderFilesWithoutNewFields() throws {
        let legacy = #"{"localRoot":"~/北航云盘","enabledLibraryIds":["gns://a"],"syncIntervalSeconds":60}"#
        let config = try JSONDecoder().decode(AppConfig.self, from: Data(legacy.utf8))
        #expect(config.localRoot == "~/北航云盘")
        #expect(config.mirrorEnabled == false)
        #expect(config.language == "system")
    }
}
