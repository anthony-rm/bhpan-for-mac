import Foundation
import Testing
@testable import BHPanCore

private func runSync(api: FakeRemoteAPI, rootDocid: String? = nil, localDir: URL, state: inout LibrarySyncState,
                     paths: BHPanPaths) async -> SyncReport {
    let fs = RealFileSystem(root: localDir, tempDirectory: paths.tempDir)
    return await SyncEngine().sync(rootDocid: rootDocid ?? api.rootDocid, localDir: localDir, state: &state, api: api, fs: fs)
}

@Test func engineRoundTripDownloadModifyUploadRemoteChange() async throws {
    let api = FakeRemoteAPI()
    let docs = api.addDir("docs")
    let fileId = api.addFile("a.txt", parent: docs, data: Data("hello".utf8))

    let root = try makeTempDir("bhpan-engine")
    defer { try? FileManager.default.removeItem(at: root) }
    let localDir = root.appendingPathComponent("local", isDirectory: true)
    try FileManager.default.createDirectory(at: localDir, withIntermediateDirectories: true)
    let paths = BHPanPaths(root: root.appendingPathComponent("data", isDirectory: true))
    var state = makeState()

    let first = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(first.downloaded == 1)
    #expect(first.errors.isEmpty)
    let localFile = localDir.appendingPathComponent("docs/a.txt")
    #expect(try Data(contentsOf: localFile) == Data("hello".utf8))
    #expect(state.entries["docs/a.txt"]?.docid == fileId)
    #expect(state.entries["docs/a.txt"]?.rev == api.nodes[fileId]?.rev)
    #expect(state.entries["docs"]?.isDir == true)

    let second = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(second.downloaded == 0 && second.uploaded == 0 && second.deletedLocal == 0 && second.deletedRemote == 0)
    #expect(second.errors.isEmpty)

    try Data("hello world".utf8).write(to: localFile)
    let third = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(third.uploaded == 1)
    #expect(api.nodes[fileId]?.data == Data("hello world".utf8))
    #expect(state.entries["docs/a.txt"]?.rev == api.nodes[fileId]?.rev)

    let fourth = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(fourth.uploaded == 0 && fourth.downloaded == 0)

    api.updateRemoteData(docid: fileId, data: Data("remote v2".utf8))
    let fifth = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(fifth.downloaded == 1)
    #expect(try Data(contentsOf: localFile) == Data("remote v2".utf8))

    let sixth = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(sixth.downloaded == 0 && sixth.uploaded == 0)
}

@Test func engineConflictKeepsBothSidesAndStabilizes() async throws {
    let api = FakeRemoteAPI()
    let fileId = api.addFile("note.txt", data: Data("base".utf8))
    let root = try makeTempDir("bhpan-conflict")
    defer { try? FileManager.default.removeItem(at: root) }
    let localDir = root.appendingPathComponent("local", isDirectory: true)
    try FileManager.default.createDirectory(at: localDir, withIntermediateDirectories: true)
    let paths = BHPanPaths(root: root.appendingPathComponent("data", isDirectory: true))
    var state = makeState()

    _ = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    let localFile = localDir.appendingPathComponent("note.txt")
    #expect(try Data(contentsOf: localFile) == Data("base".utf8))

    try Data("local edit".utf8).write(to: localFile)
    api.updateRemoteData(docid: fileId, data: Data("remote edit".utf8))

    let report = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(report.conflicts == 1)
    #expect(report.errors.isEmpty)
    #expect(try Data(contentsOf: localFile) == Data("remote edit".utf8))

    let contents = try FileManager.default.contentsOfDirectory(atPath: localDir.path)
    let conflictNames = contents.filter { $0.contains("(conflict ") }
    #expect(conflictNames.count == 1)
    let conflictURL = localDir.appendingPathComponent(try #require(conflictNames.first))
    #expect(try Data(contentsOf: conflictURL) == Data("local edit".utf8))

    let server = api.files()
    #expect(server["note.txt"] == Data("remote edit".utf8))
    #expect(server[try #require(conflictNames.first)] == Data("local edit".utf8))

    let stable = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(stable.downloaded == 0 && stable.uploaded == 0 && stable.conflicts == 0)
}

@Test func enginePropagatesLocalDeleteToRemote() async throws {
    let api = FakeRemoteAPI()
    let docs = api.addDir("docs")
    api.addFile("a.txt", parent: docs, data: Data("bye".utf8))
    let root = try makeTempDir("bhpan-del-local")
    defer { try? FileManager.default.removeItem(at: root) }
    let localDir = root.appendingPathComponent("local", isDirectory: true)
    try FileManager.default.createDirectory(at: localDir, withIntermediateDirectories: true)
    let paths = BHPanPaths(root: root.appendingPathComponent("data", isDirectory: true))
    var state = makeState()

    _ = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    try FileManager.default.removeItem(at: localDir.appendingPathComponent("docs/a.txt"))

    let report = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(report.deletedRemote == 1)
    #expect(api.files()["docs/a.txt"] == nil)
    #expect(state.entries["docs/a.txt"] == nil)
}

@Test func enginePropagatesRemoteDeleteToLocal() async throws {
    let api = FakeRemoteAPI()
    let docs = api.addDir("docs")
    let fileId = api.addFile("a.txt", parent: docs, data: Data("bye".utf8))
    let root = try makeTempDir("bhpan-del-remote")
    defer { try? FileManager.default.removeItem(at: root) }
    let localDir = root.appendingPathComponent("local", isDirectory: true)
    try FileManager.default.createDirectory(at: localDir, withIntermediateDirectories: true)
    let paths = BHPanPaths(root: root.appendingPathComponent("data", isDirectory: true))
    var state = makeState()

    _ = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(FileManager.default.fileExists(atPath: localDir.appendingPathComponent("docs/a.txt").path))

    api.removeRemote(docid: fileId)
    let report = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(report.deletedLocal == 1)
    #expect(!FileManager.default.fileExists(atPath: localDir.appendingPathComponent("docs/a.txt").path))
}

@Test func engineUploadsNewLocalDirectoryTree() async throws {
    let api = FakeRemoteAPI()
    let root = try makeTempDir("bhpan-newdir")
    defer { try? FileManager.default.removeItem(at: root) }
    let localDir = root.appendingPathComponent("local", isDirectory: true)
    try FileManager.default.createDirectory(at: localDir.appendingPathComponent("newdir/sub"), withIntermediateDirectories: true)
    try Data("x".utf8).write(to: localDir.appendingPathComponent("newdir/sub/f.txt"))
    let paths = BHPanPaths(root: root.appendingPathComponent("data", isDirectory: true))
    var state = makeState()

    let report = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(report.uploaded == 1)
    #expect(report.errors.isEmpty)
    #expect(api.files()["newdir/sub/f.txt"] == Data("x".utf8))
    #expect(state.entries["newdir"]?.isDir == true)
    #expect(state.entries["newdir/sub/f.txt"] != nil)

    let again = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(again.uploaded == 0 && again.downloaded == 0)
}

@Test func engineScopedRootOnlyTouchesThatSubtree() async throws {
    let api = FakeRemoteAPI()
    let target = api.addDir("target")
    api.addFile("in.txt", parent: target, data: Data("in".utf8))
    let other = api.addDir("other")
    api.addFile("out.txt", parent: other, data: Data("out".utf8))
    let root = try makeTempDir("bhpan-scope")
    defer { try? FileManager.default.removeItem(at: root) }
    let localDir = root.appendingPathComponent("local", isDirectory: true)
    try FileManager.default.createDirectory(at: localDir, withIntermediateDirectories: true)
    let paths = BHPanPaths(root: root.appendingPathComponent("data", isDirectory: true))
    var state = makeState()

    let report = await runSync(api: api, rootDocid: target, localDir: localDir, state: &state, paths: paths)
    #expect(report.downloaded == 1)
    #expect(FileManager.default.fileExists(atPath: localDir.appendingPathComponent("in.txt").path))
    #expect(!FileManager.default.fileExists(atPath: localDir.appendingPathComponent("out.txt").path))
}

@Test func engineReportsErrorAndRecoversNextCycle() async throws {
    let api = FakeRemoteAPI()
    let f1 = api.addFile("one.txt", data: Data("1".utf8))
    api.addFile("two.txt", data: Data("2".utf8))
    api.failingDocids = [f1]
    let root = try makeTempDir("bhpan-error")
    defer { try? FileManager.default.removeItem(at: root) }
    let localDir = root.appendingPathComponent("local", isDirectory: true)
    try FileManager.default.createDirectory(at: localDir, withIntermediateDirectories: true)
    let paths = BHPanPaths(root: root.appendingPathComponent("data", isDirectory: true))
    var state = makeState()

    let first = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(first.errors.count == 1)
    #expect(first.downloaded == 1)
    #expect(state.entries["one.txt"] == nil)
    #expect(state.entries["two.txt"] != nil)

    api.failingDocids = []
    let second = await runSync(api: api, localDir: localDir, state: &state, paths: paths)
    #expect(second.errors.isEmpty)
    #expect(second.downloaded == 1)
    #expect(try Data(contentsOf: localDir.appendingPathComponent("one.txt")) == Data("1".utf8))
}

@Test func remoteTreeLoaderSkipsIgnoredNames() async throws {
    let api = FakeRemoteAPI()
    api.addFile(".DS_Store", data: Data("junk".utf8))
    let dir = api.addDir("dir")
    api.addFile("a.txt", parent: dir, data: Data("x".utf8))
    let tree = try await SyncEngine().loadRemoteTree(rootDocid: api.rootDocid, api: api)
    #expect(tree.map(\.path) == ["dir", "dir/a.txt"])
}
