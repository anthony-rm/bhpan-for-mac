import Foundation
import Testing
@testable import BHPanCore

private let fixedNow = Date(timeIntervalSince1970: 1_797_952_000)
private let utc = TimeZone(identifier: "UTC")!

private func rnode(_ path: String, docid: String? = nil, isDir: Bool = false, rev: String = "r1",
                   size: Int64 = 5, modified: TimeInterval = 1_000) -> RemoteNode {
    RemoteNode(docid: docid ?? "doc:\(path)", path: path, isDir: isDir, size: isDir ? -1 : size,
               rev: rev, modified: Date(timeIntervalSince1970: modified))
}

private func lnode(_ path: String, isDir: Bool = false, size: Int64 = 5, mtime: TimeInterval = 100) -> LocalNode {
    LocalNode(path: path, isDir: isDir, size: isDir ? 0 : size, mtime: mtime)
}

private func entry(_ path: String, docid: String? = nil, isDir: Bool = false, rev: String = "r1",
                   size: Int64 = 5, localMtime: Double = 100, remoteModified: Double = 1_000) -> SyncEntryState {
    SyncEntryState(docid: docid ?? "doc:\(path)", isDir: isDir, rev: rev, size: isDir ? -1 : size,
                   localMtime: localMtime, remoteModified: remoteModified)
}

private func plan(_ remote: [RemoteNode], _ local: [LocalNode], _ previous: [String: SyncEntryState]) -> [SyncAction] {
    SyncPlanner.plan(remote: remote, local: local, previous: previous, now: fixedNow, timeZone: utc)
}

private func conflictCopy(_ path: String) -> String {
    PathRules.conflictPath(for: path, at: fixedNow, timeZone: utc)
}

@Test func downloadsNewRemoteFileAfterCreatingLocalDirs() {
    let dir = rnode("docs", isDir: true, rev: "d1")
    let file = rnode("docs/a.txt", docid: "f1", rev: "r1")
    #expect(plan([dir, file], [], [:]) == [.createLocalDir(dir), .download(file)])
}

@Test func downloadsNestedRemoteTreeInShallowOrder() {
    let a = rnode("a", isDir: true, rev: "a1")
    let b = rnode("a/b", isDir: true, rev: "b1")
    let c = rnode("a/b/c.txt", docid: "c", rev: "r1")
    #expect(plan([b, c, a], [], [:]) == [.createLocalDir(a), .createLocalDir(b), .download(c)])
}

@Test func uploadsNewLocalFile() {
    #expect(plan([], [lnode("new.txt", size: 3)], [:]) == [.uploadNew(path: "new.txt")])
}

@Test func noActionWhenUnchanged() {
    let remote = [rnode("a.txt", rev: "r1", size: 5)]
    let local = [lnode("a.txt", size: 5, mtime: 100)]
    let previous = ["a.txt": entry("a.txt", rev: "r1", size: 5, localMtime: 100)]
    #expect(plan(remote, local, previous).isEmpty)
}

@Test func uploadsReplaceWhenOnlyLocalChanged() {
    let remote = [rnode("a.txt", rev: "r1", size: 5)]
    let local = [lnode("a.txt", size: 7, mtime: 100)]
    let previous = ["a.txt": entry("a.txt", rev: "r1", size: 5, localMtime: 100)]
    #expect(plan(remote, local, previous) == [.uploadReplace(path: "a.txt", docid: "doc:a.txt")])
}

@Test func uploadsReplaceWhenOnlyLocalMtimeChanged() {
    let remote = [rnode("a.txt", rev: "r1", size: 5)]
    let local = [lnode("a.txt", size: 5, mtime: 400)]
    let previous = ["a.txt": entry("a.txt", rev: "r1", size: 5, localMtime: 100)]
    #expect(plan(remote, local, previous) == [.uploadReplace(path: "a.txt", docid: "doc:a.txt")])
}

@Test func downloadsWhenOnlyRemoteChanged() {
    let remote = [rnode("a.txt", rev: "r2", size: 5)]
    let local = [lnode("a.txt", size: 5, mtime: 100)]
    let previous = ["a.txt": entry("a.txt", rev: "r1", size: 5, localMtime: 100)]
    #expect(plan(remote, local, previous) == [.download(remote[0])])
}

@Test func conflictKeepsBothWhenBothChanged() {
    let remote = [rnode("docs/a.txt", docid: "f1", rev: "r2", size: 8)]
    let local = [lnode("docs/a.txt", size: 7, mtime: 100)]
    let previous = ["docs/a.txt": entry("docs/a.txt", docid: "f1", rev: "r1", size: 5, localMtime: 100)]
    let copy = conflictCopy("docs/a.txt")
    #expect(plan(remote, local, previous) == [
        .renameLocal(from: "docs/a.txt", to: copy),
        .uploadNew(path: copy),
        .download(remote[0]),
    ])
}

@Test func adoptsEqualSizedFileWithoutBaseline() {
    let remote = [rnode("a.txt", docid: "f1", rev: "r1", size: 5)]
    let local = [lnode("a.txt", size: 5, mtime: 100)]
    #expect(plan(remote, local, [:]) == [.adopt(path: "a.txt", remote: remote[0])])
}

@Test func conflictOnUnequalSizeWithoutBaseline() {
    let remote = [rnode("a.txt", docid: "f1", rev: "r1", size: 5)]
    let local = [lnode("a.txt", size: 9, mtime: 100)]
    let copy = conflictCopy("a.txt")
    #expect(plan(remote, local, [:]) == [
        .renameLocal(from: "a.txt", to: copy),
        .uploadNew(path: copy),
        .download(remote[0]),
    ])
}

@Test func deletesRemoteWhenLocalRemovedAndRemoteUnchanged() {
    let remote = [rnode("a.txt", docid: "f1", rev: "r1")]
    let previous = ["a.txt": entry("a.txt", docid: "f1", rev: "r1")]
    #expect(plan(remote, [], previous) == [.deleteRemoteFile(docid: "f1", path: "a.txt")])
}

@Test func restoresWhenLocalRemovedButRemoteChanged() {
    let remote = [rnode("a.txt", docid: "f1", rev: "r2")]
    let previous = ["a.txt": entry("a.txt", docid: "f1", rev: "r1")]
    #expect(plan(remote, [], previous) == [.download(remote[0])])
}

@Test func deletesLocalWhenRemoteRemovedAndLocalUnchanged() {
    let local = [lnode("a.txt", size: 5, mtime: 100)]
    let previous = ["a.txt": entry("a.txt", docid: "f1", rev: "r1", size: 5, localMtime: 100)]
    #expect(plan([], local, previous) == [.deleteLocalFile(path: "a.txt")])
}

@Test func uploadsWhenRemoteRemovedButLocalModified() {
    let local = [lnode("a.txt", size: 9, mtime: 100)]
    let previous = ["a.txt": entry("a.txt", docid: "f1", rev: "r1", size: 5, localMtime: 100)]
    #expect(plan([], local, previous) == [.uploadNew(path: "a.txt")])
}

@Test func createsRemoteDirForNewLocalDirectory() {
    let local = [lnode("newdir", isDir: true, mtime: 100), lnode("newdir/a.txt", size: 2, mtime: 100)]
    #expect(plan([], local, [:]) == [.createRemoteDir(path: "newdir"), .uploadNew(path: "newdir/a.txt")])
}

@Test func recreatesRemoteDirWhenLocalDirHasChanges() {
    let local = [lnode("d", isDir: true, mtime: 100), lnode("d/a.txt", size: 9, mtime: 100)]
    let previous = [
        "d": entry("d", docid: "dd", isDir: true, rev: "d1", localMtime: 100),
        "d/a.txt": entry("d/a.txt", docid: "f1", rev: "r1", size: 5, localMtime: 100),
    ]
    #expect(plan([], local, previous) == [.createRemoteDir(path: "d"), .uploadNew(path: "d/a.txt")])
}

@Test func deletesLocalDirWhenRemoteDirDeletedAndNothingChanged() {
    let local = [lnode("d", isDir: true, mtime: 50), lnode("d/a.txt", size: 5, mtime: 100)]
    let previous = [
        "d": entry("d", docid: "dd", isDir: true, rev: "d1", localMtime: 50),
        "d/a.txt": entry("d/a.txt", docid: "f1", rev: "r1", size: 5, localMtime: 100),
    ]
    #expect(plan([], local, previous) == [.deleteLocalFile(path: "d/a.txt"), .deleteLocalDir(path: "d")])
}

@Test func deletesRemoteDirWhenLocalDirRemovedAndRemoteUnchanged() {
    let remote = [
        rnode("d", docid: "dd", isDir: true, rev: "d1"),
        rnode("d/a.txt", docid: "f1", rev: "r1"),
    ]
    let previous = [
        "d": entry("d", docid: "dd", isDir: true, rev: "d1", localMtime: 50),
        "d/a.txt": entry("d/a.txt", docid: "f1", rev: "r1", size: 5, localMtime: 100),
    ]
    #expect(plan(remote, [], previous) == [
        .deleteRemoteFile(docid: "f1", path: "d/a.txt"),
        .deleteRemoteDir(docid: "dd", path: "d"),
    ])
}

@Test func remoteFileAgainstLocalDirKeepsLocalTreeAsConflictCopy() {
    let remote = [rnode("x", docid: "fx", rev: "r1", size: 5)]
    let local = [lnode("x", isDir: true, mtime: 50), lnode("x/inner.txt", size: 3, mtime: 50)]
    let previous = [
        "x": entry("x", docid: "fx", isDir: true, rev: "old", localMtime: 50, remoteModified: 0),
        "x/inner.txt": entry("x/inner.txt", docid: "fi", rev: "r1", size: 3, localMtime: 50),
    ]
    let copy = conflictCopy("x")
    let actions = plan(remote, local, previous)
    #expect(actions == [.renameLocal(from: "x", to: copy), .download(remote[0])])
    #expect(!actions.contains { action in
        if case .deleteLocalFile = action { return true }
        return false
    })
}

@Test func localFileAgainstRemoteDirDownloadsChildrenWithoutDeletingThem() {
    let dir = rnode("x", docid: "dx", isDir: true, rev: "d2")
    let c1 = rnode("x/c1.txt", docid: "f1", rev: "r1")
    let c2 = rnode("x/c2.txt", docid: "f2", rev: "r2")
    let local = [lnode("x", size: 7, mtime: 100)]
    let previous = [
        "x": entry("x", docid: "dx", rev: "r0", size: 5, localMtime: 100),
        "x/c1.txt": entry("x/c1.txt", docid: "f1", rev: "r1", size: 5, localMtime: 100),
        "x/c2.txt": entry("x/c2.txt", docid: "f2", rev: "r2", size: 5, localMtime: 100),
    ]
    let copy = conflictCopy("x")
    #expect(plan([dir, c1, c2], local, previous) == [
        .renameLocal(from: "x", to: copy),
        .uploadNew(path: copy),
        .createLocalDir(dir),
        .download(c1),
        .download(c2),
    ])
}

@Test func ignoresDotFilesOnBothSides() {
    let remote = [rnode(".DS_Store", rev: "r1"), rnode("a.txt", docid: "f1")]
    let local = [lnode(".DS_Store", size: 5, mtime: 100)]
    #expect(plan(remote, local, [:]) == [.download(remote[1])])
}

@Test func recordsNewRemoteDirWhenLocalDirExists() {
    let dir = rnode("d", docid: "dd", isDir: true, rev: "d1")
    let local = [lnode("d", isDir: true, mtime: 50)]
    #expect(plan([dir], local, [:]) == [.recordDir(path: "d", remote: dir)])
}

@Test func emptyNewLocalDirectoryIsSynced() {
    let local = [lnode("empty", isDir: true, mtime: 100)]
    #expect(plan([], local, [:]) == [.createRemoteDir(path: "empty")])
}

@Test func existingRemoteDirIsCreatedLocallyWhenMissing() {
    let dir = rnode("d", docid: "dd", isDir: true, rev: "d1")
    #expect(plan([dir], [], [:]) == [.createLocalDir(dir)])
}

@Test func createsNestedLocalDirsRemoteBeforeUploading() {
    let local = [lnode("a", isDir: true), lnode("a/b", isDir: true), lnode("a/b/f.txt", size: 2)]
    #expect(plan([], local, [:]) == [
        .createRemoteDir(path: "a"),
        .createRemoteDir(path: "a/b"),
        .uploadNew(path: "a/b/f.txt"),
    ])
}
