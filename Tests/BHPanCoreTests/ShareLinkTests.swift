import Foundation
import Testing
@testable import BHPanCore

@Suite("Share links")
struct ShareLinkTests {
    @Test func linkIDParsing() {
        #expect(ShareLinkClient.linkID(from: "https://bhpan.buaa.edu.cn/link/AAA985F9FA66EF4F1AA47BB009E5532B42") == "AAA985F9FA66EF4F1AA47BB009E5532B42")
        #expect(ShareLinkClient.linkID(from: "bhpan.buaa.edu.cn/link/AAA985F9FA66EF4F1AA47BB009E5532B42/") == "AAA985F9FA66EF4F1AA47BB009E5532B42")
        #expect(ShareLinkClient.linkID(from: "https://bhpan.buaa.edu.cn/anyshare/link/AAA985F9FA66EF4F1AA47BB009E5532B42?x=1") == "AAA985F9FA66EF4F1AA47BB009E5532B42")
        #expect(ShareLinkClient.linkID(from: "  AAA985F9FA66EF4F1AA47BB009E5532B42 ") == "AAA985F9FA66EF4F1AA47BB009E5532B42")
        #expect(ShareLinkClient.linkID(from: "short") == nil)
        #expect(ShareLinkClient.linkID(from: "") == nil)
        #expect(ShareLinkClient.linkID(from: "https://bhpan.buaa.edu.cn/link/bad%20id") == nil)
    }

    @Test func infoDecodingAndExpiry() throws {
        let json = #"{"id":"AAA985F9FA66EF4F1AA47BB009E5532B42","title":"Course","expires_at":"1970-01-01T08:00:00+08:00","password_required":false,"verify_mobile":false,"type":"anonymous","item":{"belongs_to":"document","type":"folder"}}"#
        let info = try JSONDecoder().decode(ShareLinkInfo.self, from: Data(json.utf8))
        #expect(info.title == "Course")
        #expect(info.itemType == "folder")
        #expect(!info.passwordRequired)
        #expect(info.expiresDate == nil)
        #expect(!info.isExpired())
        let expiring = #"{"id":"X","expires_at":"2020-01-01T00:00:00Z","password_required":true}"#
        let expiringInfo = try JSONDecoder().decode(ShareLinkInfo.self, from: Data(expiring.utf8))
        #expect(expiringInfo.passwordRequired)
        #expect(expiringInfo.isExpired())
    }

    @Test func passwordFormParsingAndEncoding() {
        let html = """
        <form action="/link" method="POST"><input type="hidden" name="id" value="ABC" /><input type="hidden" name="title" value="a &amp; b" /><input class="password-input" type="password" name="password" value="" /><button type="submit">OK</button></form>
        """
        let form = ShareLinkClient.parsePasswordForm(html)
        #expect(form?.fields["id"] == "ABC")
        #expect(form?.fields["title"] == "a & b")
        #expect(form?.fields["password"] == nil)
        #expect(ShareLinkClient.encodedForm(["a": "x y+z", "b": "1"]) == "a=x%20y%2Bz&b=1")
        #expect(ShareLinkClient.parsePasswordForm("<html>no form</html>") == nil)
    }

    @Test func entryParsing() throws {
        let entries = #"[{"id":"gns://L/OBJ1","name":"folder","type":"folder","rev":"R1","modified_at":"2026-12-20T12:02:19Z"},{"id":"gns://L/OBJ2","name":"a.txt","type":"file","size":42,"rev":"R2","modified_at":"2026-12-20T12:02:19Z"}]"#
        let parsed = try ShareLinkClient.parseEntryItems(Data(entries.utf8))
        #expect(parsed.count == 2)
        #expect(parsed[0].isDir && parsed[0].size == -1 && parsed[0].docid == "gns://L/OBJ1")
        #expect(!parsed[1].isDir && parsed[1].size == 42)
        #expect(parsed[1].modified.timeIntervalSince1970 > 1_700_000_000)
        let listed = #"{"dirs":[{"docid":"gns://L/D","name":"sub","rev":"R","modified":1797956853491002}],"files":[{"docid":"gns://L/F","name":"x.bin","size":10,"rev":"R2","modified":1000}]}"#
        let list = try ShareLinkClient.parseDirList(Data(listed.utf8))
        #expect(list.count == 2)
        #expect(list[0].isDir)
        #expect(list[1].size == 10)
    }

    @Test func storePersistsSecurely() throws {
        let dir = try makeTempDir("links-store")
        let store = ShareLinkStore(paths: BHPanPaths(root: dir))
        #expect(store.load().isEmpty)
        let link = ShareLink(id: "AAA985F9FA66EF4F1AA47BB009E5532B42",
                             url: "https://bhpan.buaa.edu.cn/link/AAA985F9FA66EF4F1AA47BB009E5532B42",
                             title: "Course", password: "abcd", addedAt: 1)
        _ = try store.add(link)
        _ = try store.add(ShareLink(id: "AAA985F9FA66EF4F1AA47BB009E5532B43",
                                    url: "https://bhpan.buaa.edu.cn/link/AAA985F9FA66EF4F1AA47BB009E5532B43",
                                    title: "Other", addedAt: 2))
        let loaded = store.load()
        #expect(loaded.count == 2)
        #expect(loaded.first == link)
        let attrs = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)
        #expect((attrs[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        _ = try store.remove(id: link.id)
        #expect(store.load().map(\.id) == ["AAA985F9FA66EF4F1AA47BB009E5532B43"])
        _ = try store.add(link)
        _ = try store.add(ShareLink(id: link.id, url: link.url, title: "Renamed", addedAt: 3))
        #expect(store.load().first(where: { $0.id == link.id })?.title == "Renamed")
        try? FileManager.default.removeItem(at: dir)
    }

    @Test func linkIdentifiersAreNamespaced() throws {
        let sub = FinderIdentifiers.linkSubscription("LINK1")
        #expect(sub == "link-sub:LINK1")
        #expect(FinderIdentifiers.linkID(fromSubscription: sub) == "LINK1")
        #expect(FinderIdentifiers.linkID(fromSubscription: "links") == nil)
        let content = FinderIdentifiers.linkContent(linkID: "LINK1", docid: "gns://LIB/OBJ1")
        #expect(content == "link:LINK1:OBJ1")
        #expect(FinderIdentifiers.linkID(fromContent: content) == "LINK1")
        #expect(FinderIdentifiers.linkID(fromContent: "link-sub:LINK1") == nil)
        let record = FinderItemRecord(id: content, parentId: sub, docid: "gns://LIB/OBJ1", name: "a.txt", isDir: false,
                                      size: 1, rev: "R", modified: 0, kind: .file, readOnly: true)
        #expect(record.readOnly)
        let legacy = #"{"id":"gns://lib/folder/OBJ1","parentId":"gns:folder","name":"a.txt","isDir":false,"size":3,"rev":"r1","modified":100,"kind":"file"}"#
        let decoded = try JSONDecoder().decode(FinderItemRecord.self, from: Data(legacy.utf8))
        #expect(!decoded.readOnly)
    }
}
