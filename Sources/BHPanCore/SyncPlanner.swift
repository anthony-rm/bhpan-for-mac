import Foundation

public enum SyncAction: Equatable, Sendable {
    case adopt(path: String, remote: RemoteNode)
    case recordDir(path: String, remote: RemoteNode)
    case renameLocal(from: String, to: String)
    case deleteRemoteFile(docid: String, path: String)
    case deleteRemoteDir(docid: String, path: String)
    case createRemoteDir(path: String)
    case uploadNew(path: String)
    case uploadReplace(path: String, docid: String)
    case createLocalDir(RemoteNode)
    case download(RemoteNode)
    case deleteLocalFile(path: String)
    case deleteLocalDir(path: String)
}

/// Pure function: remote tree + local tree + last-sync baseline -> ordered actions.
///
/// Safety rules:
/// - A remote item is deleted only when it is in the baseline with the same rev and has
///   vanished locally.
/// - A local item is deleted only when it is in the baseline with the same size/mtime and
///   has vanished remotely.
/// - Both-changed and type-mismatch cases keep both versions: the local file is renamed to
///   a conflict copy, uploaded as a new remote file, and the remote version is downloaded
///   to the original path.
public enum SyncPlanner {
    public static func plan(remote: [RemoteNode], local: [LocalNode], previous: [String: SyncEntryState],
                            now: Date = Date(), timeZone: TimeZone = .current) -> [SyncAction] {
        let rMap = Dictionary(remote.filter { !PathRules.isIgnored(path: $0.path) }.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        let lMap = Dictionary(local.filter { !PathRules.isIgnored(path: $0.path) }.map { ($0.path, $0) }, uniquingKeysWith: { a, _ in a })
        let allPaths = Set(rMap.keys).union(lMap.keys).sorted()

        var renames: [SyncAction] = []
        var stateOnly: [SyncAction] = []
        var remoteDeletesFiles: [SyncAction] = []
        var remoteDeletesDirs: [SyncAction] = []
        var createRemoteDirs: Set<String> = []
        var uploadsNew: [String] = []
        var uploadsReplace: [(path: String, docid: String)] = []
        var createLocalDirs: [RemoteNode] = []
        var downloads: [RemoteNode] = []
        var localDeletesFiles: [String] = []
        var localDeletesDirs: [String] = []
        var skippedPrefixes: [String] = []
        var forcedDownloadPrefixes: [String] = []
        var localDirs: [String: LocalNode] = [:]

        func conflict(_ path: String) -> String {
            PathRules.conflictPath(for: path, at: now, timeZone: timeZone)
        }

        for path in allPaths {
            if skippedPrefixes.contains(where: { path.hasPrefix($0 + "/") }) { continue }
            let r = rMap[path]
            let l = lMap[path]
            let p = previous[path]

            if let r, !r.isDir {
                let forceDownload = forcedDownloadPrefixes.contains(where: { path.hasPrefix($0 + "/") })
                if let l, !l.isDir {
                    if let p, !p.isDir {
                        let localChanged = l.size != p.size || abs(l.mtime - p.localMtime) > 1.0
                        let remoteChanged = r.rev != p.rev || r.size != p.size
                        if !localChanged && !remoteChanged { continue }
                        if localChanged && !remoteChanged {
                            uploadsReplace.append((path, r.docid))
                        } else if !localChanged && remoteChanged {
                            downloads.append(r)
                        } else {
                            let copy = conflict(path)
                            renames.append(.renameLocal(from: path, to: copy))
                            uploadsNew.append(copy)
                            downloads.append(r)
                        }
                    } else if forceDownload {
                        downloads.append(r)
                    } else if l.size == r.size {
                        stateOnly.append(.adopt(path: path, remote: r))
                    } else {
                        let copy = conflict(path)
                        renames.append(.renameLocal(from: path, to: copy))
                        uploadsNew.append(copy)
                        downloads.append(r)
                    }
                } else if l == nil {
                    if forceDownload {
                        downloads.append(r)
                    } else if let p, !p.isDir, p.rev == r.rev {
                        remoteDeletesFiles.append(.deleteRemoteFile(docid: r.docid, path: path))
                    } else {
                        downloads.append(r)
                    }
                } else {
                    // local directory vs remote file: keep the local tree as a conflict copy
                    let copy = conflict(path)
                    renames.append(.renameLocal(from: path, to: copy))
                    downloads.append(r)
                    skippedPrefixes.append(path)
                }
            } else if let r, r.isDir {
                if let l, l.isDir {
                    if p == nil || !(p?.isDir ?? false) || p?.rev != r.rev {
                        stateOnly.append(.recordDir(path: path, remote: r))
                    }
                } else if l == nil {
                    if let p, p.isDir, p.rev == r.rev {
                        remoteDeletesDirs.append(.deleteRemoteDir(docid: r.docid, path: path))
                    } else {
                        createLocalDirs.append(r)
                    }
                } else {
                    // local file vs remote directory
                    let copy = conflict(path)
                    renames.append(.renameLocal(from: path, to: copy))
                    uploadsNew.append(copy)
                    createLocalDirs.append(r)
                    forcedDownloadPrefixes.append(path)
                }
            } else if let l {
                if !l.isDir {
                    if let p, !p.isDir {
                        let localChanged = l.size != p.size || abs(l.mtime - p.localMtime) > 1.0
                        if localChanged { uploadsNew.append(path) } else { localDeletesFiles.append(path) }
                    } else {
                        uploadsNew.append(path)
                    }
                } else {
                    localDirs[path] = l
                }
            }
        }

        // Local-only directories (no remote dir at that path): decide keep (recreate remote)
        // or delete local (remote deletion + nothing changed underneath).
        let localOnlyDirs = localDirs.keys.filter { rMap[$0] == nil }.sorted { PathRules.depth(of: $0) > PathRules.depth(of: $1) }
        var keptDirs: Set<String> = []
        let uploaded = Set(uploadsNew)
        for dir in localOnlyDirs {
            let prefix = dir + "/"
            let hasUploadedDescendant = uploaded.contains(where: { $0.hasPrefix(prefix) })
            let hasKeptChildDir = keptDirs.contains(where: { $0.hasPrefix(prefix) })
            let previousEntry = previous[dir]
            let kept: Bool
            if previousEntry == nil {
                kept = true
            } else if previousEntry?.isDir == true {
                kept = hasUploadedDescendant || hasKeptChildDir
            } else {
                kept = true
            }
            if kept {
                keptDirs.insert(dir)
            } else {
                localDeletesDirs.append(dir)
            }
        }
        for dir in keptDirs {
            var current = dir
            while !current.isEmpty {
                if rMap[current] != nil { break }
                createRemoteDirs.insert(current)
                let parent = PathRules.parent(of: current)
                if parent.isEmpty { break }
                current = parent
            }
        }

        var result: [SyncAction] = []
        result += renames
        result += stateOnly
        result += remoteDeletesFiles
        result += remoteDeletesDirs.sorted { lhs, rhs in
            let ld = depthOf(lhs), rd = depthOf(rhs)
            return ld == rd ? pathOf(lhs) < pathOf(rhs) : ld > rd
        }
        result += createRemoteDirs.sorted { (PathRules.depth(of: $0), $0) < (PathRules.depth(of: $1), $1) }.map { .createRemoteDir(path: $0) }
        result += uploadsNew.sorted().map { .uploadNew(path: $0) }
        result += uploadsReplace.sorted { $0.path < $1.path }.map { .uploadReplace(path: $0.path, docid: $0.docid) }
        result += createLocalDirs.sorted { (PathRules.depth(of: $0.path), $0.path) < (PathRules.depth(of: $1.path), $1.path) }.map { .createLocalDir($0) }
        result += downloads.sorted { $0.path < $1.path }.map { .download($0) }
        result += localDeletesFiles.sorted().map { .deleteLocalFile(path: $0) }
        result += localDeletesDirs.sorted { PathRules.depth(of: $0) > PathRules.depth(of: $1) }.map { .deleteLocalDir(path: $0) }
        return result
    }

    private static func depthOf(_ action: SyncAction) -> Int {
        switch action {
        case .deleteRemoteDir(_, let path): return PathRules.depth(of: path)
        default: return 0
        }
    }

    private static func pathOf(_ action: SyncAction) -> String {
        switch action {
        case .deleteRemoteDir(_, let path): return path
        default: return ""
        }
    }
}
