import Foundation

public enum FinderItemKind: String, Codable, Sendable {
    case category
    case library
    case folder
    case file
}

/// Item metadata cached by the Finder extension, keyed by its stable FileProvider identifier
/// (object-leaf based, so rename/move keep the identifier). Virtual identifiers: the root,
/// the working set and category folders use fixed strings.
public enum FinderIdentifiers {
    public static let root = "NSFileProviderRootContainerItemIdentifier"
    public static let workingSet = "NSFileProviderWorkingSetContainerItemIdentifier"
    public static let categoryPrefix = "cat:"

    public static func category(_ category: LibraryCategory) -> String {
        categoryPrefix + category.rawValue
    }

    public static func asCategory(_ identifier: String) -> LibraryCategory? {
        guard identifier.hasPrefix(categoryPrefix) else { return nil }
        return LibraryCategory(rawValue: String(identifier.dropFirst(categoryPrefix.count)))
    }

    public static func isLibraryOrContent(_ identifier: String) -> Bool {
        identifier.hasPrefix("gns:")
    }

    /// efast docids are path-based (`gns://<library>/<folder>/<object>`). The last
    /// component is the object id, which survives rename and move.
    public static func docidLeaf(_ docid: String) -> String {
        guard docid.hasPrefix("gns://") else { return "" }
        return docid.split(separator: "/").last.map(String.init) ?? ""
    }

    /// Stable identifier for a docid: derived from the object leaf so a rename or move
    /// (which changes the docid path) keeps the item identifier.
    public static func stableIdentifier(forDocid docid: String) -> String {
        let leaf = docidLeaf(docid)
        return leaf.isEmpty ? docid : "gns:" + leaf
    }

    /// Rewrites a path-based docid when an ancestor folder moved.
    public static func docid(_ docid: String, replacingPrefix oldPrefix: String, with newPrefix: String) -> String {
        if docid == oldPrefix { return newPrefix }
        if docid.hasPrefix(oldPrefix + "/") { return newPrefix + docid.dropFirst(oldPrefix.count) }
        return docid
    }

    /// Virtual container holding saved share links.
    public static let links = "links"
    public static let linkSubscriptionPrefix = "link-sub:"
    public static let linkContentPrefix = "link:"

    public static func linkSubscription(_ linkID: String) -> String {
        linkSubscriptionPrefix + linkID
    }

    /// Link content ids are namespaced by link id: the same underlying docid can appear
    /// both in a library and through a link, and FileProvider identifiers must differ.
    public static func linkContent(linkID: String, docid: String) -> String {
        linkContentPrefix + linkID + ":" + docidLeaf(docid)
    }

    public static func linkID(fromSubscription identifier: String) -> String? {
        guard identifier.hasPrefix(linkSubscriptionPrefix) else { return nil }
        return String(identifier.dropFirst(linkSubscriptionPrefix.count))
    }

    public static func linkID(fromContent identifier: String) -> String? {
        guard identifier.hasPrefix(linkContentPrefix) else { return nil }
        let rest = identifier.dropFirst(linkContentPrefix.count)
        guard let colon = rest.firstIndex(of: ":") else { return nil }
        return String(rest[..<colon])
    }
}

public struct FinderItemRecord: Codable, Equatable, Sendable {
    /// Stable FileProvider identifier (object-leaf based; see `FinderIdentifiers`).
    public var id: String
    public var parentId: String
    /// Current server docid; changes on move because efast docids encode the path.
    public var docid: String
    public var name: String
    public var isDir: Bool
    public var size: Int64
    public var rev: String
    public var modified: Double
    public var created: Double
    /// Covered by an offline pin (directly or via a pinned ancestor folder).
    public var offline: Bool
    /// Directly pinned (a "取消离线" action applies to this exact item).
    public var pinned: Bool
    public var kind: FinderItemKind
    public var category: String?
    /// Share-link content is read-only in Finder (no writes back to the link).
    public var readOnly: Bool

    public init(id: String, parentId: String, docid: String = "", name: String, isDir: Bool, size: Int64, rev: String,
                modified: Double, created: Double = 0, offline: Bool = false, pinned: Bool = false,
                kind: FinderItemKind, category: String? = nil, readOnly: Bool = false) {
        self.id = id
        self.parentId = parentId
        self.docid = docid
        self.name = name
        self.isDir = isDir
        self.size = size
        self.rev = rev
        self.modified = modified
        self.created = created
        self.offline = offline
        self.pinned = pinned
        self.kind = kind
        self.category = category
        self.readOnly = readOnly
    }

    private enum CodingKeys: String, CodingKey {
        case id, parentId, docid, name, isDir, size, rev, modified, created, offline, pinned, kind, category, readOnly
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let storedId = try c.decode(String.self, forKey: .id)
        id = storedId
        parentId = try c.decode(String.self, forKey: .parentId)
        // Cache files written before `docid` existed stored the docid in `id`.
        docid = try c.decodeIfPresent(String.self, forKey: .docid) ?? storedId
        name = try c.decode(String.self, forKey: .name)
        isDir = try c.decode(Bool.self, forKey: .isDir)
        size = try c.decode(Int64.self, forKey: .size)
        rev = try c.decode(String.self, forKey: .rev)
        modified = try c.decode(Double.self, forKey: .modified)
        created = try c.decodeIfPresent(Double.self, forKey: .created) ?? 0
        offline = try c.decodeIfPresent(Bool.self, forKey: .offline) ?? false
        pinned = try c.decodeIfPresent(Bool.self, forKey: .pinned) ?? false
        kind = try c.decode(FinderItemKind.self, forKey: .kind)
        category = try c.decodeIfPresent(String.self, forKey: .category)
        readOnly = try c.decodeIfPresent(Bool.self, forKey: .readOnly) ?? false
    }

    public static func categoryRecord(_ category: LibraryCategory) -> FinderItemRecord {
        FinderItemRecord(id: FinderIdentifiers.category(category), parentId: FinderIdentifiers.root,
                         docid: "", name: category.folderName, isDir: true, size: -1, rev: "", modified: 0,
                         kind: .category, category: category.rawValue)
    }

    public static func libraryRecord(_ library: Library) -> FinderItemRecord {
        FinderItemRecord(id: FinderIdentifiers.stableIdentifier(forDocid: library.id),
                         parentId: FinderIdentifiers.category(library.category), docid: library.id, name: library.name,
                         isDir: true, size: -1, rev: library.rev ?? "",
                         modified: library.modified?.timeIntervalSince1970 ?? 0,
                         created: library.created?.timeIntervalSince1970 ?? 0,
                         kind: .library, category: library.category.rawValue)
    }

    public static func entryRecord(_ entry: DirEntry, parentId: String) -> FinderItemRecord {
        FinderItemRecord(id: FinderIdentifiers.stableIdentifier(forDocid: entry.docid), parentId: parentId,
                         docid: entry.docid, name: entry.name, isDir: entry.isDir,
                         size: entry.size, rev: entry.rev, modified: entry.modified.timeIntervalSince1970,
                         created: entry.created.timeIntervalSince1970,
                         kind: entry.isDir ? .folder : .file)
    }

    public var modifiedDate: Date { Date(timeIntervalSince1970: modified) }
    public var createdDate: Date? { created > 0 ? Date(timeIntervalSince1970: created) : nil }
}

/// Persistent metadata cache used by the Finder extension to answer `item(for:)`
/// without a network round-trip. Every enumeration refreshes the matching subtree.
/// Lookups are indexed (parent -> children, docid leaf -> id) and `save()` skips the
/// encode + write when nothing changed, so large folders do not rescan or rewrite
/// the whole cache on every operation.
public actor MetadataIndex {
    private struct File: Codable {
        var version: Int = 2
        var items: [String: FinderItemRecord]
    }

    private struct FileStamp: Equatable {
        var modified: Double
        var size: Int64
        var inode: UInt64
    }

    private var items: [String: FinderItemRecord] = [:]
    private var childrenByParent: [String: Set<String>] = [:]
    private var leafToId: [String: String] = [:]
    private let fileURL: URL
    private var loaded = false
    private var dirty = false
    private var stamp: FileStamp?

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    private func ensureLoaded() {
        guard !loaded else { return }
        loaded = true
        loadFromDisk()
    }

    private func loadFromDisk() {
        items.removeAll(keepingCapacity: true)
        childrenByParent.removeAll(keepingCapacity: true)
        leafToId.removeAll(keepingCapacity: true)
        dirty = false
        stamp = Self.fileStamp(fileURL)
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return }
        items = file.items
        for record in items.values { index(record) }
    }

    private static func fileStamp(_ url: URL) -> FileStamp? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        let modified = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
        return FileStamp(modified: modified, size: size, inode: inode)
    }

    private func index(_ record: FinderItemRecord) {
        childrenByParent[record.parentId, default: []].insert(record.id)
        let leaf = FinderIdentifiers.docidLeaf(record.docid)
        if !leaf.isEmpty { leafToId[leaf] = record.id }
    }

    private func unindex(_ record: FinderItemRecord) {
        if var siblings = childrenByParent[record.parentId] {
            siblings.remove(record.id)
            if siblings.isEmpty {
                childrenByParent.removeValue(forKey: record.parentId)
            } else {
                childrenByParent[record.parentId] = siblings
            }
        }
        let leaf = FinderIdentifiers.docidLeaf(record.docid)
        if !leaf.isEmpty, leafToId[leaf] == record.id {
            leafToId.removeValue(forKey: leaf)
        }
    }

    private func put(_ record: FinderItemRecord) {
        if let old = items[record.id] {
            if old == record { return }
            unindex(old)
        }
        items[record.id] = record
        index(record)
        dirty = true
    }

    /// Reloads when another process (the extension or the app) replaced the file.
    public func reloadIfChanged() {
        ensureLoaded()
        guard !dirty, let current = Self.fileStamp(fileURL), current != stamp else { return }
        loadFromDisk()
    }

    public func save() {
        ensureLoaded()
        guard dirty else { return }
        let file = File(items: items)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(file) else { return }
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
            dirty = false
            stamp = Self.fileStamp(fileURL)
        } catch {
            return
        }
    }

    public func set(_ records: [FinderItemRecord]) {
        ensureLoaded()
        for record in records { put(record) }
    }

    public func setChildren(of parentId: String, records: [FinderItemRecord], prune: Bool = true) {
        ensureLoaded()
        let newIds = Set(records.map(\.id))
        if prune, let existing = childrenByParent[parentId] {
            for id in existing where !newIds.contains(id) {
                guard let old = items[id] else { continue }
                items.removeValue(forKey: id)
                unindex(old)
                dirty = true
            }
        }
        for record in records { put(record) }
    }

    public func record(_ id: String) -> FinderItemRecord? {
        ensureLoaded()
        return items[id]
    }

    /// Finds an existing record by the object leaf of its docid, so items keep their
    /// identifier after a move (the docid path changes, the leaf does not).
    public func record(withDocidLeaf leaf: String) -> FinderItemRecord? {
        ensureLoaded()
        guard !leaf.isEmpty, let id = leafToId[leaf] else { return nil }
        return items[id]
    }

    public func children(of parentId: String) -> [FinderItemRecord] {
        ensureLoaded()
        guard let ids = childrenByParent[parentId] else { return [] }
        return ids.compactMap { items[$0] }
            .sorted { a, b in
                if a.isDir != b.isDir { return a.isDir }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
    }

    public func remove(_ id: String) {
        ensureLoaded()
        guard let old = items.removeValue(forKey: id) else { return }
        unindex(old)
        dirty = true
    }

    public func removeSubtree(_ id: String) {
        ensureLoaded()
        var stack = [id]
        var doomed: [String] = []
        while let current = stack.popLast() {
            guard items[current] != nil else { continue }
            doomed.append(current)
            stack += childrenByParent[current] ?? []
        }
        guard !doomed.isEmpty else { return }
        for current in doomed {
            guard let old = items.removeValue(forKey: current) else { continue }
            unindex(old)
        }
        dirty = true
    }

    public func descendants(of id: String) -> [FinderItemRecord] {
        ensureLoaded()
        var out: [FinderItemRecord] = []
        var stack = [id]
        while let current = stack.popLast() {
            for childId in childrenByParent[current] ?? [] {
                guard let record = items[childId] else { continue }
                out.append(record)
                stack.append(childId)
            }
        }
        return out
    }

    public func records(inSubtreeOf id: String) -> [FinderItemRecord] {
        ensureLoaded()
        var out: [FinderItemRecord] = []
        if let self_ = items[id] { out.append(self_) }
        out += descendants(of: id)
        return out
    }

    public func allRecords() -> [FinderItemRecord] {
        ensureLoaded()
        return Array(items.values)
    }

    public var metadataFilePath: URL { fileURL }
}
