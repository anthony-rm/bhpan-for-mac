import Foundation

public enum FinderItemKind: String, Codable, Sendable {
    case category
    case library
    case folder
    case file
}

/// Item metadata cached by the Finder extension, keyed by its FileProvider identifier.
/// Virtual identifiers: the root, the working set and category folders use fixed strings;
/// libraries, folders and files use their efast docid (gns://…).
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
        identifier.hasPrefix("gns://")
    }
}

public struct FinderItemRecord: Codable, Equatable, Sendable {
    public var id: String
    public var parentId: String
    public var name: String
    public var isDir: Bool
    public var size: Int64
    public var rev: String
    public var modified: Double
    public var kind: FinderItemKind
    public var category: String?

    public init(id: String, parentId: String, name: String, isDir: Bool, size: Int64, rev: String,
                modified: Double, kind: FinderItemKind, category: String? = nil) {
        self.id = id
        self.parentId = parentId
        self.name = name
        self.isDir = isDir
        self.size = size
        self.rev = rev
        self.modified = modified
        self.kind = kind
        self.category = category
    }

    public static func categoryRecord(_ category: LibraryCategory) -> FinderItemRecord {
        FinderItemRecord(id: FinderIdentifiers.category(category), parentId: FinderIdentifiers.root,
                         name: category.folderName, isDir: true, size: -1, rev: "", modified: 0,
                         kind: .category, category: category.rawValue)
    }

    public static func libraryRecord(_ library: Library) -> FinderItemRecord {
        FinderItemRecord(id: library.id, parentId: FinderIdentifiers.category(library.category),
                         name: library.name, isDir: true, size: -1, rev: library.rev ?? "", modified: 0,
                         kind: .library, category: library.category.rawValue)
    }

    public static func entryRecord(_ entry: DirEntry, parentId: String) -> FinderItemRecord {
        FinderItemRecord(id: entry.docid, parentId: parentId, name: entry.name, isDir: entry.isDir,
                         size: entry.size, rev: entry.rev, modified: entry.modified.timeIntervalSince1970,
                         kind: entry.isDir ? .folder : .file)
    }

    public var modifiedDate: Date { Date(timeIntervalSince1970: modified) }
}

/// Persistent metadata cache used by the Finder extension to answer `item(for:)`
/// without a network round-trip. Every enumeration refreshes the matching subtree.
public actor MetadataIndex {
    private struct File: Codable {
        var version: Int = 1
        var items: [String: FinderItemRecord]
    }

    private var items: [String: FinderItemRecord] = [:]
    private let fileURL: URL
    private var loaded = false

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    private func ensureLoaded() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: fileURL),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return }
        items = file.items
    }

    public func save() {
        ensureLoaded()
        let file = File(items: items)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(file) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }

    public func set(_ records: [FinderItemRecord]) {
        ensureLoaded()
        for record in records { items[record.id] = record }
    }

    public func setChildren(of parentId: String, records: [FinderItemRecord], prune: Bool = true) {
        ensureLoaded()
        let newIds = Set(records.map(\.id))
        if prune {
            for (id, record) in items where record.parentId == parentId && !newIds.contains(id) {
                items.removeValue(forKey: id)
            }
        }
        for record in records { items[record.id] = record }
    }

    public func record(_ id: String) -> FinderItemRecord? {
        ensureLoaded()
        return items[id]
    }

    public func children(of parentId: String) -> [FinderItemRecord] {
        ensureLoaded()
        return items.values.filter { $0.parentId == parentId }
            .sorted { a, b in
                if a.isDir != b.isDir { return a.isDir }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
    }

    public func remove(_ id: String) {
        ensureLoaded()
        items.removeValue(forKey: id)
    }

    public func removeSubtree(_ id: String) {
        ensureLoaded()
        var stack = [id]
        while let current = stack.popLast() {
            items.removeValue(forKey: current)
            stack += items.values.filter { $0.parentId == current }.map(\.id)
        }
    }

    public func descendants(of id: String) -> [FinderItemRecord] {
        ensureLoaded()
        var out: [FinderItemRecord] = []
        var stack = [id]
        while let current = stack.popLast() {
            let kids = items.values.filter { $0.parentId == current }
            out += kids
            stack += kids.map(\.id)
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
