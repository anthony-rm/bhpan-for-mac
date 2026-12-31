import Foundation

public struct SyncProgress: Equatable, Sendable {
    public enum Phase: String, Sendable {
        case scanning
        case planning
        case transferring
    }

    public var phase: Phase
    public var done: Int
    public var total: Int
    public var current: String

    public init(phase: Phase, done: Int = 0, total: Int = 0, current: String = "") {
        self.phase = phase
        self.done = done
        self.total = total
        self.current = current
    }
}

public struct SyncReport: Equatable, Sendable {
    public var downloaded = 0
    public var uploaded = 0
    public var deletedRemote = 0
    public var deletedLocal = 0
    public var conflicts = 0
    public var errors: [String] = []
    public var localRoot: String = ""

    public init() {}

    public var hadErrors: Bool { !errors.isEmpty }
}

public enum SyncError: Error, LocalizedError, Equatable {
    case missingParent(String)
    case missingLocalFile(String)
    case notAFile(String)

    public var errorDescription: String? {
        switch self {
        case .missingParent(let p): return L10n.t("缺少远端父目录记录: \(p)", "Missing remote parent record: \(p)", "Enregistrement parent distant manquant : \(p)")
        case .missingLocalFile(let p): return L10n.t("本地文件不存在: \(p)", "Local file does not exist: \(p)", "Le fichier local n’existe pas : \(p)")
        case .notAFile(let p): return L10n.t("不是文件: \(p)", "Not a file: \(p)", "Ce n’est pas un fichier : \(p)")
        }
    }
}

/// Applies a sync plan against a RemoteAPI and a SyncFileSystem, updating the baseline state.
public struct SyncEngine: Sendable {
    public init() {}

    public func sync(rootDocid: String, localDir: URL, state: inout LibrarySyncState,
                     api: RemoteAPI, fs: SyncFileSystem,
                     progress: ((SyncProgress) -> Void)? = nil) async -> SyncReport {
        var report = SyncReport()
        report.localRoot = localDir.path

        progress?(SyncProgress(phase: .scanning))
        let localNodes = fs.scanLocal()
        let remoteNodes: [RemoteNode]
        do {
            remoteNodes = try await loadRemoteTree(rootDocid: rootDocid, api: api)
        } catch {
            report.errors.append(L10n.t("读取远端目录失败: \(error.localizedDescription)", "Could not read the remote folder: \(error.localizedDescription)", "Impossible de lire le dossier distant : \(error.localizedDescription)"))
            return report
        }

        progress?(SyncProgress(phase: .planning))
        let actions = SyncPlanner.plan(remote: remoteNodes, local: localNodes, previous: state.entries)
        let total = actions.count
        var done = 0

        for action in actions {
            done += 1
            progress?(SyncProgress(phase: .transferring, done: done, total: total, current: describe(action)))
            do {
                try await apply(action, rootDocid: rootDocid, state: &state, api: api, fs: fs, report: &report)
            } catch {
                report.errors.append("\(describe(action)): \(error.localizedDescription)")
            }
        }

        // Prune baseline entries for items that no longer exist on either side.
        let remotePaths = Set(remoteNodes.map(\.path))
        for key in Array(state.entries.keys) where !remotePaths.contains(key) {
            if fs.stat(key) == nil {
                state.entries.removeValue(forKey: key)
            }
        }
        return report
    }

    private func apply(_ action: SyncAction, rootDocid: String, state: inout LibrarySyncState,
                       api: RemoteAPI, fs: SyncFileSystem, report: inout SyncReport) async throws {
        switch action {
        case .adopt(let path, let remote):
            guard let local = fs.stat(path), !local.isDir else { return }
            state.entries[path] = entry(for: remote, localMtime: local.mtime)

        case .recordDir(let path, let remote):
            state.entries[path] = dirEntry(for: remote, localMtime: fs.stat(path)?.mtime ?? Date().timeIntervalSince1970)

        case .renameLocal(let from, let to):
            try fs.rename(from: from, to: to)
            let prefix = from + "/"
            for key in Array(state.entries.keys) where key == from || key.hasPrefix(prefix) {
                state.entries.removeValue(forKey: key)
            }
            report.conflicts += 1

        case .deleteRemoteFile(let docid, let path):
            try await api.deleteFile(docid: docid)
            state.entries.removeValue(forKey: path)
            report.deletedRemote += 1

        case .deleteRemoteDir(let docid, let path):
            try await api.deleteDir(docid: docid)
            removeEntries(prefix: path, from: &state)
            report.deletedRemote += 1

        case .createRemoteDir(let path):
            let parentId = try parentDocid(of: path, rootDocid: rootDocid, entries: state.entries)
            let docid = try await api.createDir(parent: parentId, name: PathRules.name(of: path))
            var rev = ""
            var modified = Date().timeIntervalSince1970
            if let found = try? await api.listDir(docid: parentId).first(where: { $0.docid == docid }) {
                rev = found.rev
                modified = found.modified.timeIntervalSince1970
            }
            state.entries[path] = SyncEntryState(
                docid: docid, isDir: true, rev: rev, size: -1,
                localMtime: fs.stat(path)?.mtime ?? Date().timeIntervalSince1970, remoteModified: modified)

        case .uploadNew(let path):
            guard let local = fs.stat(path) else { throw SyncError.missingLocalFile(path) }
            guard !local.isDir else { throw SyncError.notAFile(path) }
            let parentId = try parentDocid(of: path, rootDocid: rootDocid, entries: state.entries)
            let uploaded = try await api.upload(parent: parentId, name: PathRules.name(of: path), existingDocId: nil,
                                                fileURL: fs.localURL(path), length: local.size)
            state.entries[path] = SyncEntryState(
                docid: uploaded.docid, isDir: false, rev: uploaded.rev, size: local.size,
                localMtime: local.mtime, remoteModified: Date().timeIntervalSince1970)
            report.uploaded += 1

        case .uploadReplace(let path, let docid):
            guard let local = fs.stat(path) else { throw SyncError.missingLocalFile(path) }
            guard !local.isDir else { throw SyncError.notAFile(path) }
            let parentId = try parentDocid(of: path, rootDocid: rootDocid, entries: state.entries)
            let uploaded = try await api.upload(parent: parentId, name: PathRules.name(of: path), existingDocId: docid,
                                                fileURL: fs.localURL(path), length: local.size)
            state.entries[path] = SyncEntryState(
                docid: docid, isDir: false, rev: uploaded.rev, size: local.size,
                localMtime: local.mtime, remoteModified: Date().timeIntervalSince1970)
            report.uploaded += 1

        case .createLocalDir(let remote):
            try fs.createDirectory(remote.path)
            state.entries[remote.path] = dirEntry(for: remote, localMtime: fs.stat(remote.path)?.mtime ?? Date().timeIntervalSince1970)

        case .download(let remote):
            let temporary = try fs.makeTemporaryURL()
            _ = try await api.download(docid: remote.docid, to: temporary)
            try fs.install(temporary, at: remote.path, mtime: remote.modified.timeIntervalSince1970)
            let local = fs.stat(remote.path)
            state.entries[remote.path] = SyncEntryState(
                docid: remote.docid, isDir: false, rev: remote.rev, size: local?.size ?? remote.size,
                localMtime: local?.mtime ?? remote.modified.timeIntervalSince1970,
                remoteModified: remote.modified.timeIntervalSince1970)
            report.downloaded += 1

        case .deleteLocalFile(let path):
            try fs.remove(path)
            state.entries.removeValue(forKey: path)
            report.deletedLocal += 1

        case .deleteLocalDir(let path):
            try fs.remove(path)
            removeEntries(prefix: path, from: &state)
            report.deletedLocal += 1
        }
    }

    // MARK: - Helpers

    private func entry(for remote: RemoteNode, localMtime: Double) -> SyncEntryState {
        SyncEntryState(docid: remote.docid, isDir: false, rev: remote.rev, size: remote.size,
                       localMtime: localMtime, remoteModified: remote.modified.timeIntervalSince1970)
    }

    private func dirEntry(for remote: RemoteNode, localMtime: Double) -> SyncEntryState {
        SyncEntryState(docid: remote.docid, isDir: true, rev: remote.rev, size: -1,
                       localMtime: localMtime, remoteModified: remote.modified.timeIntervalSince1970)
    }

    private func removeEntries(prefix path: String, from state: inout LibrarySyncState) {
        let prefix = path + "/"
        for key in Array(state.entries.keys) where key == path || key.hasPrefix(prefix) {
            state.entries.removeValue(forKey: key)
        }
    }

    private func parentDocid(of path: String, rootDocid: String, entries: [String: SyncEntryState]) throws -> String {
        let parent = PathRules.parent(of: path)
        if parent.isEmpty { return rootDocid }
        guard let entry = entries[parent], entry.isDir else { throw SyncError.missingParent(parent) }
        return entry.docid
    }

    private func describe(_ action: SyncAction) -> String {
        switch action {
        case .adopt(let path, _): return "adopt \(path)"
        case .recordDir(let path, _): return "record \(path)"
        case .renameLocal(let from, let to): return "conflict \(from) -> \(to)"
        case .deleteRemoteFile(_, let path): return "delete remote \(path)"
        case .deleteRemoteDir(_, let path): return "delete remote dir \(path)"
        case .createRemoteDir(let path): return "create remote dir \(path)"
        case .uploadNew(let path): return "upload \(path)"
        case .uploadReplace(let path, _): return "upload \(path)"
        case .createLocalDir(let node): return "create folder \(node.path)"
        case .download(let node): return "download \(node.path)"
        case .deleteLocalFile(let path): return "delete local \(path)"
        case .deleteLocalDir(let path): return "delete local dir \(path)"
        }
    }

    /// Recursively lists the remote tree under `rootDocid`, skipping ignored names.
    public func loadRemoteTree(rootDocid: String, api: RemoteAPI) async throws -> [RemoteNode] {
        var result: [RemoteNode] = []
        var visited: Set<String> = [rootDocid]
        var stack: [(docid: String, prefix: String, depth: Int)] = [(rootDocid, "", 0)]
        while let current = stack.popLast() {
            guard current.depth < 64 else { continue }
            let entries = try await api.listDir(docid: current.docid)
            for entry in entries {
                if PathRules.isIgnored(name: entry.name) { continue }
                let path = PathRules.join(current.prefix, entry.name)
                result.append(RemoteNode(docid: entry.docid, path: path, isDir: entry.isDir,
                                         size: entry.size, rev: entry.rev, modified: entry.modified))
                if entry.isDir, !visited.contains(entry.docid) {
                    visited.insert(entry.docid)
                    stack.append((entry.docid, path, current.depth + 1))
                }
            }
        }
        return result.sorted { $0.path < $1.path }
    }
}
