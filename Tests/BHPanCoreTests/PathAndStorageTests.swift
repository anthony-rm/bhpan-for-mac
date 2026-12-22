import Foundation
import Testing
@testable import BHPanCore

@Test func pathRulesBasics() {
    #expect(PathRules.parent(of: "a/b/c.txt") == "a/b")
    #expect(PathRules.parent(of: "a") == "")
    #expect(PathRules.name(of: "a/b/c.txt") == "c.txt")
    #expect(PathRules.name(of: "a") == "a")
    #expect(PathRules.join("", "x") == "x")
    #expect(PathRules.join("a", "x") == "a/x")
    #expect(PathRules.depth(of: "a/b/c") == 3)
    #expect(PathRules.isIgnored(name: ".DS_Store"))
    #expect(PathRules.isIgnored(name: ".bhpan-temp"))
    #expect(PathRules.isIgnored(name: "._file.pdf"))
    #expect(!PathRules.isIgnored(name: "notes.pdf"))
    #expect(PathRules.isIgnored(path: "dir/.DS_Store"))
    #expect(!PathRules.isIgnored(path: "dir/notes.pdf"))
    #expect(PathRules.sanitizeComponent("a/b:c") == "a_b_c")
}

@Test func conflictPathKeepsDirectoryAndExtension() {
    let date = Date(timeIntervalSince1970: 1_797_952_000) // 2026-12-22 13:46:40 UTC
    let utc = TimeZone(identifier: "UTC")!
    let path = PathRules.conflictPath(for: "docs/report.pdf", at: date, timeZone: utc)
    #expect(path.hasPrefix("docs/report (conflict 2026-12-22 "))
    #expect(path.hasSuffix(").pdf"))
    #expect(PathRules.parent(of: path) == "docs")
    let dir = PathRules.conflictPath(for: "folder", at: date, timeZone: utc)
    #expect(dir.hasPrefix("folder (conflict 2026-12-22 "))
    #expect(!dir.contains("."))
    let noExt = PathRules.conflictPath(for: "README", at: date, timeZone: utc)
    #expect(noExt.hasPrefix("README (conflict "))
}

@Test func storageRoundTrip() throws {
    let root = try makeTempDir("bhpan-storage")
    defer { try? FileManager.default.removeItem(at: root) }
    let paths = BHPanPaths(root: root)

    let session = UserSession(server: "https://bhpan.buaa.edu.cn", account: "安泰_73246201",
                              clientId: "cid", clientSecret: "secret", redirectURI: "http://127.0.0.1:8765/callback",
                              accessToken: "access", refreshToken: "refresh",
                              expiresAt: Date(timeIntervalSince1970: 1_800_000_000), publicKeyPEM: "PEM")
    let store = SessionStore(paths: paths)
    #expect(store.load() == nil)
    try store.save(session)
    #expect(store.load() == session)
    let attributes = try FileManager.default.attributesOfItem(atPath: paths.sessionFile.path)
    let permissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0
    #expect(permissions == 0o600)
    store.clear()
    #expect(store.load() == nil)

    var config = AppConfig()
    #expect(config.localRoot == "~/北航云盘")
    #expect(config.syncIntervalSeconds == 60)
    config.enabledLibraryIds = ["lib1", "lib2"]
    let configStore = ConfigStore(paths: paths)
    try configStore.save(config)
    #expect(configStore.load() == config)

    var state = SyncStateFile()
    var lib = LibrarySyncState(libraryId: "lib1", localPath: "/tmp/x")
    lib.entries["a.txt"] = SyncEntryState(docid: "d1", isDir: false, rev: "r1", size: 3, localMtime: 10, remoteModified: 5)
    state.libraries["lib1"] = lib
    let stateStore = SyncStateStore(paths: paths)
    try stateStore.save(state)
    #expect(stateStore.load() == state)
}

@Test func appConfigDecodesWithMissingFields() throws {
    let json = Data(#"{"localRoot":"~/Custom"}"#.utf8)
    let config = try JSONDecoder().decode(AppConfig.self, from: json)
    #expect(config.localRoot == "~/Custom")
    #expect(config.enabledLibraryIds.isEmpty)
    #expect(config.syncIntervalSeconds == 60)
    #expect((config.expandedLocalRoot as NSString).isAbsolutePath)
}

@Test func localCallbackServerCapturesCode() async throws {
    let server = try LocalCallbackServer(preferredPort: 18765)
    let port = server.port
    let waiter = Task.detached { try server.wait(timeout: 10) }
    try await Task.sleep(nanoseconds: 150_000_000)
    let url = URL(string: "http://127.0.0.1:\(port)/callback?code=abc123&state=st42")!
    let (data, response) = try await URLSession.shared.data(from: url)
    #expect((response as? HTTPURLResponse)?.statusCode == 200)
    #expect(String(decoding: data, as: UTF8.self).contains("登录完成"))
    let callback = try await waiter.value
    #expect(callback.code == "abc123")
    #expect(callback.state == "st42")
    #expect(callback.error == nil)
}

@Test func localCallbackServerParsesError() async throws {
    let server = try LocalCallbackServer(preferredPort: 18780)
    let port = server.port
    let waiter = Task.detached { try server.wait(timeout: 10) }
    try await Task.sleep(nanoseconds: 150_000_000)
    _ = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)/callback?error=access_denied")!)
    let callback = try await waiter.value
    #expect(callback.error == "access_denied")
    #expect(callback.code == nil)
}
