import Foundation

public protocol SyncFileSystem: AnyObject {
    func scanLocal() -> [LocalNode]
    func stat(_ path: String) -> LocalNode?
    func localURL(_ path: String) -> URL
    func createDirectory(_ path: String) throws
    func rename(from: String, to: String) throws
    func remove(_ path: String) throws
    func install(_ temporaryFile: URL, at path: String, mtime: Double) throws
    func makeTemporaryURL() throws -> URL
}

/// Real filesystem rooted at the local folder of one library.
public final class RealFileSystem: SyncFileSystem, @unchecked Sendable {
    public let root: URL
    private let tempDirectory: URL
    private let fm = FileManager.default

    public init(root: URL, tempDirectory: URL) {
        self.root = root
        self.tempDirectory = tempDirectory
    }

    public func localURL(_ path: String) -> URL {
        path.isEmpty ? root : root.appendingPathComponent(path)
    }

    public func stat(_ path: String) -> LocalNode? {
        let url = localURL(path)
        guard let attributes = try? fm.attributesOfItem(atPath: url.path) else { return nil }
        let type = attributes[.type] as? FileAttributeType
        let isDir = type == .typeDirectory
        let size = isDir ? 0 : (attributes[.size] as? NSNumber)?.int64Value ?? 0
        let mtime = (attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        return LocalNode(path: path, isDir: isDir, size: size, mtime: mtime)
    }

    public func scanLocal() -> [LocalNode] {
        var result: [LocalNode] = []
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        guard let enumerator = fm.enumerator(at: root, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in true }) else {
            return result
        }
        let rootPrefix = root.standardizedFileURL.path
        for case let url as URL in enumerator {
            let name = url.lastPathComponent
            if PathRules.isIgnored(name: name) {
                enumerator.skipDescendants()
                continue
            }
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if values.isSymbolicLink == true {
                if values.isDirectory == true { enumerator.skipDescendants() }
                continue
            }
            let standardized = url.standardizedFileURL.path
            guard standardized.hasPrefix(rootPrefix + "/") else { continue }
            let relative = String(standardized.dropFirst(rootPrefix.count + 1))
            let isDir = values.isDirectory ?? false
            let size = isDir ? 0 : Int64(values.fileSize ?? 0)
            let mtime = values.contentModificationDate?.timeIntervalSince1970 ?? 0
            result.append(LocalNode(path: relative, isDir: isDir, size: size, mtime: mtime))
        }
        return result.sorted { $0.path < $1.path }
    }

    public func createDirectory(_ path: String) throws {
        try fm.createDirectory(at: localURL(path), withIntermediateDirectories: true)
    }

    public func rename(from: String, to: String) throws {
        let destination = localURL(to)
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.moveItem(at: localURL(from), to: destination)
    }

    public func remove(_ path: String) throws {
        let url = localURL(path)
        guard fm.fileExists(atPath: url.path) else { return }
        do {
            try fm.trashItem(at: url, resultingItemURL: nil)
        } catch {
            try fm.removeItem(at: url)
        }
    }

    public func install(_ temporaryFile: URL, at path: String, mtime: Double) throws {
        let destination = localURL(path)
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        do {
            try fm.moveItem(at: temporaryFile, to: destination)
        } catch {
            try fm.copyItem(at: temporaryFile, to: destination)
            try? fm.removeItem(at: temporaryFile)
        }
        try? fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: mtime)], ofItemAtPath: destination.path)
    }

    public func makeTemporaryURL() throws -> URL {
        try fm.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        return tempDirectory.appendingPathComponent(UUID().uuidString)
    }
}
