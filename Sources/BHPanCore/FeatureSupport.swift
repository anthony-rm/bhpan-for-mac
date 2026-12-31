import Foundation

// MARK: - Own share links

/// A share link owned by the signed-in account (`POST /api/shared-link/v1/document/anonymous`).
public struct OwnedShareLink: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var url: String
    public var docid: String?
    public var isDir: Bool
    /// Server-side path of the shared target (e.g. `个人文档库/Course`), when known.
    public var path: String?
    /// API `allow` list (`display`, `preview`, `download`, `create`, `modify`), when known.
    public var allow: [String]?
    public var expiresAt: String?
    public var password: String?
    public var createdAt: Double
    public var accessedTimes: Int?
    public var limitedTimes: Int?

    public init(id: String, title: String, url: String, docid: String? = nil, isDir: Bool = true,
                path: String? = nil, allow: [String]? = nil, expiresAt: String? = nil, password: String? = nil,
                createdAt: Double = Date().timeIntervalSince1970, accessedTimes: Int? = nil,
                limitedTimes: Int? = nil) {
        self.id = id
        self.title = title
        self.url = url
        self.docid = docid
        self.isDir = isDir
        self.path = path
        self.allow = allow
        self.expiresAt = expiresAt
        self.password = password
        self.createdAt = createdAt
        self.accessedTimes = accessedTimes
        self.limitedTimes = limitedTimes
    }

    public var expiresDate: Date? {
        guard let date = ShareLinkParsing.date(expiresAt), date.timeIntervalSince1970 > 0 else { return nil }
        return date
    }

    public var allowList: [String] {
        allow ?? ["display", "preview", "download"]
    }

    public var allowsPreview: Bool { allowList.contains("preview") }
    public var allowsDownload: Bool { allowList.contains("download") }
    public var allowsUpload: Bool {
        let list = allowList
        return list.contains("create") && list.contains("modify")
    }

    public func isExpired(now: Date = Date()) -> Bool {
        guard let expiresDate else { return false }
        return expiresDate < now
    }

    public static func normalizedURL(id: String, server: String = AuthFlow.defaultServer) -> String {
        server + "/link/" + id
    }
}

public final class OwnedLinkStore: @unchecked Sendable {
    private struct File: Codable {
        var version: Int = 1
        var links: [OwnedShareLink]
    }

    public let paths: BHPanPaths

    public init(paths: BHPanPaths = .standard()) {
        self.paths = paths
    }

    public func load() -> [OwnedShareLink] {
        (try? JSONFile.load(File.self, from: paths.ownedLinksFile))?.links ?? []
    }

    public func save(_ links: [OwnedShareLink]) throws {
        try paths.ensureRoot()
        try JSONFile.save(File(links: links), to: paths.ownedLinksFile, secure: true)
    }

    public func add(_ link: OwnedShareLink) throws -> [OwnedShareLink] {
        var links = load()
        links.removeAll { $0.id == link.id }
        links.insert(link, at: 0)
        try save(links)
        return links
    }

    public func remove(id: String) throws -> [OwnedShareLink] {
        var links = load()
        links.removeAll { $0.id == id }
        try save(links)
        return links
    }
}

// MARK: - Search

public struct SearchResult: Equatable, Sendable {
    public var docid: String
    public var name: String
    public var isDir: Bool
    public var size: Int64
    public var modified: Date
    public var parentPath: String?

    public init(docid: String, name: String, isDir: Bool, size: Int64, modified: Date, parentPath: String? = nil) {
        self.docid = docid
        self.name = name
        self.isDir = isDir
        self.size = size
        self.modified = modified
        self.parentPath = parentPath
    }
}

// MARK: - File revisions

public struct FileRevision: Equatable, Sendable {
    public var rev: String
    public var name: String
    public var size: Int64
    public var modified: Date
    public var editor: String?

    public init(rev: String, name: String, size: Int64, modified: Date, editor: String? = nil) {
        self.rev = rev
        self.name = name
        self.size = size
        self.modified = modified
        self.editor = editor
    }
}

// MARK: - Favourites / quick locations

public struct FavoriteItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var docid: String?
    public var isDir: Bool
    public var addedAt: Double

    public init(id: String, name: String, docid: String? = nil, isDir: Bool = true,
                addedAt: Double = Date().timeIntervalSince1970) {
        self.id = id
        self.name = name
        self.docid = docid
        self.isDir = isDir
        self.addedAt = addedAt
    }
}

public final class FavoriteStore: @unchecked Sendable {
    private struct File: Codable {
        var version: Int = 1
        var items: [FavoriteItem]
    }

    public let paths: BHPanPaths

    public init(paths: BHPanPaths = .standard()) {
        self.paths = paths
    }

    public func load() -> [FavoriteItem] {
        (try? JSONFile.load(File.self, from: paths.favoritesFile))?.items ?? []
    }

    public func save(_ items: [FavoriteItem]) throws {
        try paths.ensureRoot()
        try JSONFile.save(File(items: items), to: paths.favoritesFile, secure: true)
    }

    public func add(_ item: FavoriteItem) throws -> [FavoriteItem] {
        var items = load()
        items.removeAll { $0.id == item.id }
        items.append(item)
        try save(items)
        return items
    }

    public func remove(id: String) throws -> [FavoriteItem] {
        var items = load()
        items.removeAll { $0.id == id }
        try save(items)
        return items
    }
}

// MARK: - Offline pins

public struct PinRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var docid: String
    public var isDir: Bool
    public var addedAt: Double

    public init(id: String, name: String, docid: String, isDir: Bool,
                addedAt: Double = Date().timeIntervalSince1970) {
        self.id = id
        self.name = name
        self.docid = docid
        self.isDir = isDir
        self.addedAt = addedAt
    }
}

/// Offline coverage: a direct pin covers its own docid; a pinned folder also covers
/// every descendant path. efast docids are path-based, so prefix matching works.
public enum OfflinePolicy {
    public static func directPin(docid: String, pins: [PinRecord]) -> Bool {
        !docid.isEmpty && pins.contains { $0.docid == docid }
    }

    public static func covers(docid: String, pins: [PinRecord]) -> Bool {
        guard !docid.isEmpty else { return false }
        return pins.contains { pin in
            pin.docid == docid || (pin.isDir && docid.hasPrefix(pin.docid + "/"))
        }
    }
}

public final class PinStore: @unchecked Sendable {
    private struct File: Codable {
        var version: Int = 1
        var pins: [PinRecord]
    }

    public let paths: BHPanPaths

    public init(paths: BHPanPaths = .standard()) {
        self.paths = paths
    }

    public func load() -> [PinRecord] {
        (try? JSONFile.load(File.self, from: paths.pinsFile))?.pins ?? []
    }

    public func save(_ pins: [PinRecord]) throws {
        try paths.ensureRoot()
        try JSONFile.save(File(pins: pins), to: paths.pinsFile, secure: true)
    }

    public func add(_ pin: PinRecord) throws -> [PinRecord] {
        var pins = load()
        pins.removeAll { $0.id == pin.id }
        pins.append(pin)
        try save(pins)
        return pins
    }

    public func remove(id: String) throws -> [PinRecord] {
        var pins = load()
        pins.removeAll { $0.id == id }
        try save(pins)
        return pins
    }

    public func contains(docid: String) -> Bool {
        OfflinePolicy.covers(docid: docid, pins: load())
    }
}

// MARK: - Pending UI actions (extension -> app, since the extension may not use AppKit)

public struct ActionRequest: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case open
        case copy
        case versions
        case share
    }

    public var kind: Kind
    public var payload: String

    public init(kind: Kind, payload: String) {
        self.kind = kind
        self.payload = payload
    }
}

public final class ActionQueueStore: @unchecked Sendable {
    private struct File: Codable {
        var requests: [ActionRequest]
    }

    public let paths: BHPanPaths

    public init(paths: BHPanPaths = .standard()) {
        self.paths = paths
    }

    public func enqueue(_ request: ActionRequest) {
        try? paths.ensureRoot()
        var file = (try? JSONFile.load(File.self, from: paths.actionsFile)) ?? File(requests: [])
        file.requests.append(request)
        try? JSONFile.save(file, to: paths.actionsFile, secure: true)
    }

    public func drain() -> [ActionRequest] {
        guard let file = try? JSONFile.load(File.self, from: paths.actionsFile), !file.requests.isEmpty else {
            return []
        }
        try? FileManager.default.removeItem(at: paths.actionsFile)
        return file.requests
    }
}

// MARK: - Web URLs

public enum WebURL {
    public static let portalBasePath = "/anyshare"

    /// `https://<host>/anyshare/<lang>/dir/<lib>/<folder>/<leaf>?sel=<leaf>` for files,
    /// `/dir/<lib>/<folder>` for folders (route used by the AnyShare web client).
    public static func item(docid: String, isDir: Bool, server: String = AuthFlow.defaultServer,
                            language: String = "zh-cn") -> URL? {
        let trimmed = docid.hasPrefix("gns://") ? String(docid.dropFirst(6)) : docid
        guard !trimmed.isEmpty else { return nil }
        let components = trimmed.split(separator: "/").map(String.init)
        guard !components.isEmpty else { return nil }
        let encoded = components.map(percentEncode).joined(separator: "/")
        let leaf = components.last ?? ""
        let parent = components.dropLast().map(percentEncode).joined(separator: "/")
        var url = server + "\(portalBasePath)/\(language)/dir/" + (isDir ? encoded : parent)
        if !isDir, !leaf.isEmpty {
            url += "?sel=" + percentEncode(leaf)
        }
        return URL(string: url)
    }

    public static func shareLink(id: String, server: String = AuthFlow.defaultServer) -> URL? {
        URL(string: server + "/link/" + id)
    }

    private static func percentEncode(_ component: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return component.addingPercentEncoding(withAllowedCharacters: allowed) ?? component
    }
}

// MARK: - Upload conflict handling

public enum ConflictUploadOutcome: Sendable {
    case overwritten(UploadedFile)
    case conflictCopy(UploadedFile, name: String)
}

public enum UploadConflict {
    public static func name(for name: String, date: Date = Date()) -> String {
        PathRules.conflictFileName(for: name, at: date)
    }

    public static func hasConflict(remote: [DirEntry], existingDocid: String, cachedRev: String) -> Bool {
        guard !cachedRev.isEmpty else { return false }
        let leaf = FinderIdentifiers.docidLeaf(existingDocid)
        let match = remote.first { entry in
            entry.docid == existingDocid || (!leaf.isEmpty && FinderIdentifiers.docidLeaf(entry.docid) == leaf)
        }
        guard let match, !match.rev.isEmpty else { return false }
        return match.rev != cachedRev
    }
}

public extension RemoteAPI {
    /// Overwrites `existingDocid` unless the server revision advanced past `cachedRev`;
    /// in that case the local edit is uploaded as a timestamped conflict copy instead.
    func uploadResolvingConflict(parentDocid: String?, name: String, existingDocid: String, cachedRev: String,
                                 fileURL: URL, length: Int64) async throws -> ConflictUploadOutcome {
        if let parentDocid, let remote = try? await listDir(docid: parentDocid),
           UploadConflict.hasConflict(remote: remote, existingDocid: existingDocid, cachedRev: cachedRev) {
            let copyName = UploadConflict.name(for: name)
            let uploaded = try await upload(parent: parentDocid, name: copyName, existingDocId: nil, fileURL: fileURL, length: length)
            return .conflictCopy(uploaded, name: copyName)
        }
        let uploaded = try await upload(parent: parentDocid ?? existingDocid, name: name, existingDocId: existingDocid,
                                        fileURL: fileURL, length: length)
        return .overwritten(uploaded)
    }
}

public extension BHPanClient {
    func uploadResolvingConflict(parentDocid: String?, name: String, existingDocid: String, cachedRev: String,
                                 fileURL: URL, length: Int64,
                                 isCancelled: (@Sendable () async -> Bool)?,
                                 progress: (@Sendable (Int64, Int64) -> Void)? = nil) async throws -> ConflictUploadOutcome {
        if let parentDocid, let remote = try? await listDir(docid: parentDocid),
           UploadConflict.hasConflict(remote: remote, existingDocid: existingDocid, cachedRev: cachedRev) {
            let copyName = UploadConflict.name(for: name)
            let uploaded = try await uploadCancellable(parent: parentDocid, name: copyName, existingDocId: nil,
                                                       fileURL: fileURL, length: length, isCancelled: isCancelled,
                                                       progress: progress)
            return .conflictCopy(uploaded, name: copyName)
        }
        let uploaded = try await uploadCancellable(parent: parentDocid ?? existingDocid, name: name,
                                                   existingDocId: existingDocid, fileURL: fileURL, length: length,
                                                   isCancelled: isCancelled, progress: progress)
        return .overwritten(uploaded)
    }

    /// Recursively uploads a local directory under `parentDocid`, creating a uniquely named folder.
    func uploadDirectory(at localDir: URL, parentDocid: String) async throws -> String {
        try await uploadDirectory(at: localDir, parentDocid: parentDocid, progress: nil, isCancelled: nil,
                                  preserveCheckpointOnCancel: nil)
    }

    func uploadDirectory(at localDir: URL, parentDocid: String,
                         progress: (@Sendable (Int64, Int64) -> Void)?,
                         isCancelled: (@Sendable () async -> Bool)? = nil,
                         preserveCheckpointOnCancel: (@Sendable () async -> Bool)? = nil) async throws -> String {
        let name = try await ShareLinkImporter.uniqueName(base: localDir.lastPathComponent, in: parentDocid, api: self)
        let docid = try await createDir(parent: parentDocid, name: name)
        let counter = UploadByteCounter()
        let total = Self.directorySize(at: localDir)
        progress?(0, max(total, 1))
        try await uploadDirectoryContents(at: localDir, parentDocid: docid, total: max(total, 1),
                                          counter: counter, progress: progress, isCancelled: isCancelled,
                                          preserveCheckpointOnCancel: preserveCheckpointOnCancel)
        return docid
    }

    private static func directorySize(at directory: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
                                             options: [.skipsHiddenFiles]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            if values?.isRegularFile == true { total += Int64(values?.fileSize ?? 0) }
        }
        return total
    }

    private func uploadDirectoryContents(at localDir: URL, parentDocid: String, total: Int64,
                                         counter: UploadByteCounter,
                                         progress: (@Sendable (Int64, Int64) -> Void)?,
                                         isCancelled: (@Sendable () async -> Bool)?,
                                         preserveCheckpointOnCancel: (@Sendable () async -> Bool)?) async throws {
        let children = try FileManager.default.contentsOfDirectory(at: localDir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        for child in children.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            try Task.checkCancellation()
            if let isCancelled, await isCancelled() { throw CancellationError() }
            let values = try child.resourceValues(forKeys: [.isDirectoryKey])
            if values.isDirectory == true {
                let name = try await ShareLinkImporter.uniqueName(base: child.lastPathComponent, in: parentDocid, api: self)
                let docid = try await createDir(parent: parentDocid, name: name)
                try await uploadDirectoryContents(at: child, parentDocid: docid, total: total, counter: counter,
                                                  progress: progress, isCancelled: isCancelled,
                                                  preserveCheckpointOnCancel: preserveCheckpointOnCancel)
            } else {
                let size = (try FileManager.default.attributesOfItem(atPath: child.path)[.size] as? NSNumber)?.int64Value ?? 0
                let name = child.lastPathComponent
                _ = try await uploadCancellable(parent: parentDocid, name: name, existingDocId: nil,
                                                fileURL: child, length: size, isCancelled: isCancelled,
                                                progress: { done, _ in
                    let overall = counter.base + done
                    progress?(overall, total)
                }, preserveCheckpointOnCancel: preserveCheckpointOnCancel)
                counter.advance(by: size)
                progress?(counter.base, total)
            }
        }
    }
}

final class UploadByteCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Int64 = 0

    var base: Int64 {
        lock.lock(); defer { lock.unlock() }
        return value
    }

    func advance(by bytes: Int64) {
        lock.lock(); defer { lock.unlock() }
        value += bytes
    }
}

// MARK: - Shared link import (download through the anonymous client, upload to own library)

public enum ShareLinkImporter {
    public static func importLink(_ link: ShareLink, linkClient: ShareLinkClient, api: BHPanClient,
                                  intoParent parentDocid: String, name: String,
                                  progress: (@Sendable (_ done: Int, _ total: Int, _ name: String) async -> Void)? = nil) async throws -> String {
        let rootEntries = try await linkClient.entries(for: link)
        let flat = rootEntries.count == 1 && rootEntries[0].isDir
        let entries = flat ? try await linkClient.listDir(link, docid: rootEntries[0].docid) : rootEntries

        let folderName = try await uniqueName(base: name.isEmpty ? link.title : name, in: parentDocid, api: api)
        let rootDocid = try await api.createDir(parent: parentDocid, name: folderName)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("bhpan-import-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let counter = ImportCounter()
        let total = try await countFiles(link: link, linkClient: linkClient, entries: entries)
        await progress?(0, total, "")
        try await importItems(link: link, linkClient: linkClient, api: api, items: entries, targetDocid: rootDocid,
                              tempDir: tempDir, counter: counter, total: total, progress: progress)
        return rootDocid
    }

    private final class ImportCounter: @unchecked Sendable {
        var done = 0
    }

    private static func countFiles(link: ShareLink, linkClient: ShareLinkClient, entries: [DirEntry]) async throws -> Int {
        var total = 0
        for entry in entries {
            if entry.isDir {
                let kids = try await linkClient.listDir(link, docid: entry.docid)
                total += try await countFiles(link: link, linkClient: linkClient, entries: kids)
            } else {
                total += 1
            }
        }
        return total
    }

    private static func importItems(link: ShareLink, linkClient: ShareLinkClient, api: BHPanClient, items: [DirEntry],
                                    targetDocid: String, tempDir: URL, counter: ImportCounter, total: Int,
                                    progress: (@Sendable (_ done: Int, _ total: Int, _ name: String) async -> Void)?) async throws {
        var index = 0
        for item in items {
            if item.isDir {
                let childDocid = try await uniqueDirCreate(parent: targetDocid, name: item.name, api: api)
                let kids = try await linkClient.listDir(link, docid: item.docid)
                try await importItems(link: link, linkClient: linkClient, api: api, items: kids, targetDocid: childDocid,
                                      tempDir: tempDir, counter: counter, total: total, progress: progress)
            } else {
                let temp = tempDir.appendingPathComponent("f-\(index)-\(item.name)")
                index += 1
                _ = try await linkClient.download(link, docid: item.docid, rev: item.rev, to: temp)
                let size = (try? FileManager.default.attributesOfItem(atPath: temp.path)[.size] as? NSNumber)?.int64Value ?? item.size
                _ = try await api.upload(parent: targetDocid, name: item.name, existingDocId: nil, fileURL: temp, length: size)
                try? FileManager.default.removeItem(at: temp)
                counter.done += 1
                await progress?(counter.done, max(total, 1), item.name)
            }
        }
    }

    private static func uniqueDirCreate(parent: String, name: String, api: BHPanClient) async throws -> String {
        let unique = try await uniqueName(base: name, in: parent, api: api)
        return try await api.createDir(parent: parent, name: unique)
    }

    public static func uniqueName(base: String, in parent: String, api: BHPanClient) async throws -> String {
        let entries = (try? await api.listDir(docid: parent)) ?? []
        let existing = Set(entries.map(\.name))
        if !existing.contains(base) { return base }
        let ext = (base as NSString).pathExtension
        let stem = ext.isEmpty ? base : (base as NSString).deletingPathExtension
        var index = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem) (\(index))" : "\(stem) (\(index)).\(ext)"
            if !existing.contains(candidate) { return candidate }
            index += 1
        }
    }
}
