import Foundation
import Darwin

public struct QuotaInfo: Codable, Equatable, Sendable {
    public var allocated: Int64
    public var used: Int64

    public init(allocated: Int64, used: Int64) {
        self.allocated = allocated
        self.used = used
    }

    public var fraction: Double {
        guard allocated > 0 else { return 0 }
        return min(max(Double(used) / Double(allocated), 0), 1)
    }
}

// MARK: - Transfer activity (written by the FileProvider extension, read by the app)

public enum TransferKind: String, Codable, Sendable {
    case download
    case upload
}

public struct TransferRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var kind: TransferKind
    public var name: String
    public var size: Int64
    public var startedAt: Double
    public var endedAt: Double?
    public var ok: Bool?
    public var itemIdentifier: String?
    public var cancelled: Bool?
    /// Bytes transferred so far while the transfer is active.
    public var bytesDone: Int64?
    /// Last progress tick; kept separate from `startedAt` so long transfers are not
    /// pruned while they are still moving bytes.
    public var updatedAt: Double?
    /// Failure reason, kept on the recent record so the UI can explain what went wrong.
    public var error: String?
    /// Remote docid of the file/folder, for web links and conflict actions.
    public var docid: String?
    public var isDirectory: Bool?
    /// App-side upload origin, so a failed upload can be retried from the history.
    public var sourcePath: String?
    public var targetParentDocid: String?
    public var targetName: String?

    public init(id: String = UUID().uuidString, kind: TransferKind, name: String, size: Int64,
                startedAt: Double = Date().timeIntervalSince1970, endedAt: Double? = nil, ok: Bool? = nil,
                itemIdentifier: String? = nil, cancelled: Bool? = nil, bytesDone: Int64? = nil,
                error: String? = nil, docid: String? = nil, isDirectory: Bool? = nil,
                sourcePath: String? = nil, targetParentDocid: String? = nil, targetName: String? = nil) {
        self.id = id
        self.kind = kind
        self.name = name
        self.size = size
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.ok = ok
        self.itemIdentifier = itemIdentifier
        self.cancelled = cancelled
        self.bytesDone = bytesDone
        self.error = error
        self.docid = docid
        self.isDirectory = isDirectory
        self.sourcePath = sourcePath
        self.targetParentDocid = targetParentDocid
        self.targetName = targetName
    }

    var lastActivityAt: Double { max(startedAt, updatedAt ?? startedAt) }

    public var startedDate: Date { Date(timeIntervalSince1970: startedAt) }
    public var endedDate: Date? { endedAt.map { Date(timeIntervalSince1970: $0) } }
}

public struct ActivityState: Codable, Equatable, Sendable {
    public var active: [TransferRecord] = []
    public var recent: [TransferRecord] = []

    public init(active: [TransferRecord] = [], recent: [TransferRecord] = []) {
        self.active = active
        self.recent = recent
    }
}

/// Cross-process transfer ledger: the extension registers downloads/uploads while they
/// run; the app polls `snapshot()` to show live activity. Backed by a small JSON file
/// guarded with `flock` so two extension instances cannot clobber each other.
public final class ActivityStore: @unchecked Sendable {
    public static let maxRecent = 20
    public static let staleAfter: Double = 900

    private let paths: BHPanPaths

    public init(paths: BHPanPaths = .standard()) {
        self.paths = paths
    }

    public func begin(kind: TransferKind, name: String, size: Int64, identifier: String? = nil,
                      sourcePath: String? = nil, targetParentDocid: String? = nil,
                      targetName: String? = nil, isDirectory: Bool? = nil) -> String {
        let record = TransferRecord(kind: kind, name: name, size: max(size, 0), itemIdentifier: identifier,
                                    isDirectory: isDirectory, sourcePath: sourcePath,
                                    targetParentDocid: targetParentDocid, targetName: targetName)
        mutate { state in
            state.active.append(record)
        }
        return record.id
    }

    public func end(_ id: String, ok: Bool, cancelled: Bool = false, error: String? = nil, docid: String? = nil) {
        mutate { state in
            guard let index = state.active.firstIndex(where: { $0.id == id }) else { return }
            var record = state.active.remove(at: index)
            record.endedAt = Date().timeIntervalSince1970
            record.ok = ok
            record.cancelled = cancelled ? true : nil
            record.error = ok ? nil : error
            if let docid, !docid.isEmpty { record.docid = docid }
            if ok, record.size > 0 { record.bytesDone = record.size }
            state.recent.insert(record, at: 0)
            if state.recent.count > Self.maxRecent {
                state.recent = Array(state.recent.prefix(Self.maxRecent))
            }
        }
    }

    public func clearRecent() {
        mutate { state in state.recent.removeAll() }
    }

    /// Drops an active transfer without recording an outcome (used when a queue is
    /// paused: the item is re-queued and should not leave a "cancelled" entry).
    public func discard(_ id: String) {
        mutate { state in state.active.removeAll { $0.id == id } }
    }

    public func progress(_ id: String, done: Int64, total: Int64) {
        mutate { state in
            guard let index = state.active.firstIndex(where: { $0.id == id }) else { return }
            state.active[index].bytesDone = done
            state.active[index].updatedAt = Date().timeIntervalSince1970
            if total > 0 { state.active[index].size = total }
        }
    }

    public func snapshot() -> ActivityState {
        var result = ActivityState()
        withLock {
            var state = loadUnlocked()
            pruneStale(&state)
            result = state
        }
        return result
    }

    private func mutate(_ body: (inout ActivityState) -> Void) {
        withLock {
            var state = loadUnlocked()
            pruneStale(&state)
            body(&state)
            saveUnlocked(state)
        }
    }

    private func pruneStale(_ state: inout ActivityState) {
        let cutoff = Date().timeIntervalSince1970 - Self.staleAfter
        let stale = state.active.filter { $0.lastActivityAt < cutoff }
        guard !stale.isEmpty else { return }
        let staleIDs = Set(stale.map(\.id))
        state.active.removeAll { staleIDs.contains($0.id) }
        for var record in stale {
            record.endedAt = record.endedAt ?? Date().timeIntervalSince1970
            record.ok = false
            state.recent.insert(record, at: 0)
        }
        if state.recent.count > Self.maxRecent {
            state.recent = Array(state.recent.prefix(Self.maxRecent))
        }
    }

    private var fileURL: URL { paths.root.appendingPathComponent("activity.json") }
    private var lockURL: URL { paths.root.appendingPathComponent("activity.lock") }

    private func withLock(_ body: () -> Void) {
        try? FileManager.default.createDirectory(at: paths.root, withIntermediateDirectories: true)
        let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
        if fd >= 0 { _ = flock(fd, LOCK_EX) }
        defer {
            if fd >= 0 {
                flock(fd, LOCK_UN)
                close(fd)
            }
        }
        body()
    }

    private func loadUnlocked() -> ActivityState {
        let decoder = JSONDecoder()
        guard let data = try? Data(contentsOf: fileURL),
              let state = try? decoder.decode(ActivityState.self, from: data) else { return ActivityState() }
        return state
    }

    private func saveUnlocked(_ state: ActivityState) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}

/// Cross-process cancellation requests (app writes, extension polls while transferring).
public final class CancelRequestStore: @unchecked Sendable {
    private struct File: Codable {
        var ids: [String] = []
    }

    private let paths: BHPanPaths

    public init(paths: BHPanPaths = .standard()) {
        self.paths = paths
    }

    private var fileURL: URL { paths.cancelRequestsFile }
    private var lockURL: URL { paths.root.appendingPathComponent("cancel-requests.lock") }

    public func request(_ id: String) {
        mutate { ids in
            if !ids.contains(id) { ids.append(id) }
            if ids.count > 64 { ids = Array(ids.suffix(64)) }
        }
    }

    public func isRequested(_ id: String) -> Bool {
        withLock { load().ids.contains(id) }
    }

    public func clear(_ id: String) {
        mutate { ids in ids.removeAll { $0 == id } }
    }

    private func mutate(_ body: (inout [String]) -> Void) {
        withLock {
            var file = load()
            body(&file.ids)
            save(file)
        }
    }

    private func withLock<T>(_ body: () -> T) -> T {
        try? FileManager.default.createDirectory(at: paths.root, withIntermediateDirectories: true)
        let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
        if fd >= 0 { _ = flock(fd, LOCK_EX) }
        defer {
            if fd >= 0 {
                flock(fd, LOCK_UN)
                close(fd)
            }
        }
        return body()
    }

    private func load() -> File {
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return File() }
        return file
    }

    private func save(_ file: File) {
        guard let data = try? JSONEncoder().encode(file) else { return }
        try? data.write(to: fileURL, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}

/// Runs an async operation while polling `isCancelled`; cancelling throws `CancellationError`
/// (URLSession reports its own task cancellation as `URLError.cancelled`, normalised here).
public enum CancellableOperation {
    public static func run<T: Sendable>(isCancelled: (@Sendable () async -> Bool)?,
                                        _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        guard let isCancelled else { return try await operation() }
        return try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                while !Task.isCancelled {
                    if await isCancelled() { throw CancellationError() }
                    try? await Task.sleep(nanoseconds: 250_000_000)
                }
                throw CancellationError()
            }
            defer { group.cancelAll() }
            do {
                guard let result = try await group.next() else { throw CancellationError() }
                return result
            } catch let error as URLError where error.code == .cancelled {
                throw CancellationError()
            }
        }
    }
}

// MARK: - Local cache statistics

public struct CacheStats: Equatable, Sendable {
    public var records: Int = 0
    public var files: Int = 0
    public var downloadedFiles: Int = 0
    public var downloadedBytes: Int64 = 0
    public var metadataBytes: Int64 = 0
    public var scannedAt: Double = 0

    public init(records: Int = 0, files: Int = 0, downloadedFiles: Int = 0, downloadedBytes: Int64 = 0,
                metadataBytes: Int64 = 0, scannedAt: Double = 0) {
        self.records = records
        self.files = files
        self.downloadedFiles = downloadedFiles
        self.downloadedBytes = downloadedBytes
        self.metadataBytes = metadataBytes
        self.scannedAt = scannedAt
    }
}

public enum CacheAnalyzer {
    /// Bytes actually allocated on disk for `path` (0 for dataless FileProvider placeholders).
    public static func allocatedBytes(atPath path: String) -> Int64 {
        var info = stat()
        guard lstat(path, &info) == 0 else { return 0 }
        return Int64(info.st_blocks) * 512
    }

    /// Walks the cached metadata and stats every known file under `locationRoot`
    /// (stat only — never enumerates the cloud directory, so no API traffic).
    public static func analyze(index: MetadataIndex, locationRoot: URL?, metadataFile: URL) async -> CacheStats {
        let records = await index.allRecords()
        var stats = CacheStats(records: records.count, scannedAt: Date().timeIntervalSince1970)
        stats.metadataBytes = (try? FileManager.default.attributesOfItem(atPath: metadataFile.path)[.size] as? NSNumber)?.int64Value ?? 0
        guard let locationRoot else { return stats }
        var byId: [String: FinderItemRecord] = [:]
        for record in records { byId[record.id] = record }
        for record in records where !record.isDir && record.kind == .file {
            stats.files += 1
            guard let url = resolvePath(record, byId: byId, root: locationRoot) else { continue }
            let allocated = allocatedBytes(atPath: url.path)
            if allocated > 0 {
                stats.downloadedFiles += 1
                stats.downloadedBytes += allocated
            }
        }
        return stats
    }

    private static func resolvePath(_ record: FinderItemRecord, byId: [String: FinderItemRecord], root: URL) -> URL? {
        var components = [record.name]
        var current = record
        var seen = Set<String>()
        var steps = 0
        while steps < 64 {
            steps += 1
            guard seen.insert(current.id).inserted else { return nil }
            if let category = FinderIdentifiers.asCategory(current.parentId) {
                components.append(category.folderName)
                var url = root
                for component in components.reversed() { url.appendPathComponent(component) }
                return url
            }
            guard let parent = byId[current.parentId] else { return nil }
            components.append(parent.name)
            current = parent
        }
        return nil
    }
}
