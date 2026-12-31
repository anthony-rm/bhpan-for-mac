import Foundation

/// Checkpoint of an in-flight multipart upload: the upload session plus the parts
/// already accepted by the server. Lets a failed or interrupted upload resume with
/// only the missing parts instead of restarting from zero.
public struct MultipartUploadState: Codable, Equatable, Sendable {
    public var key: String
    public var filePath: String
    public var fileSize: Int64
    public var fileModified: Double
    public var parent: String
    public var name: String
    public var existingDocId: String?
    public var uploadid: String
    public var docid: String
    public var rev: String
    public var chunkSize: Int
    public var partCount: Int
    /// Part index (1-based, string key) -> ETag returned by the part upload.
    public var etags: [String: String]
    public var sizes: [String: Int]
    public var updatedAt: Double

    public init(key: String, filePath: String, fileSize: Int64, fileModified: Double, parent: String,
                name: String, existingDocId: String?, uploadid: String, docid: String, rev: String,
                chunkSize: Int, partCount: Int, etags: [String: String] = [:], sizes: [String: Int] = [:],
                updatedAt: Double = Date().timeIntervalSince1970) {
        self.key = key
        self.filePath = filePath
        self.fileSize = fileSize
        self.fileModified = fileModified
        self.parent = parent
        self.name = name
        self.existingDocId = existingDocId
        self.uploadid = uploadid
        self.docid = docid
        self.rev = rev
        self.chunkSize = chunkSize
        self.partCount = partCount
        self.etags = etags
        self.sizes = sizes
        self.updatedAt = updatedAt
    }

    public var completedPartCount: Int { etags.count }
}

public final class UploadResumeStore: @unchecked Sendable {
    private let directory: URL

    public init(paths: BHPanPaths = .standard()) {
        self.directory = paths.root.appendingPathComponent("uploads", isDirectory: true)
    }

    public init(root: URL) {
        self.directory = root
    }

    /// Stable key for a source file + destination; changing the file (size/mtime) or
    /// the destination yields a different key so stale checkpoints never match.
    public static func key(fileURL: URL, length: Int64, parent: String, name: String,
                           existingDocId: String?) -> String {
        let mtime = (try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.modificationDate] as? Date)?
            .timeIntervalSince1970 ?? 0
        let raw = "\(fileURL.path)|\(length)|\(mtime)|\(parent)|\(name)|\(existingDocId ?? "")"
        return "u\(stableHash(raw))-\(length)"
    }

    /// FNV-1a 64-bit, hex encoded (stable across runs, no Foundation randomness).
    public static func stableHash(_ text: String) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return String(hash, radix: 16)
    }

    public func load(key: String) -> MultipartUploadState? {
        let url = fileURL(for: key)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(MultipartUploadState.self, from: data)
    }

    public func save(_ state: MultipartUploadState) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(state) else { return }
        let url = fileURL(for: state.key)
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    public func remove(key: String) {
        try? FileManager.default.removeItem(at: fileURL(for: key))
    }

    /// Drops checkpoints untouched for a week (or for a file that disappeared).
    public func prune(olderThan seconds: Double = 7 * 86400) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        let cutoff = Date().timeIntervalSince1970 - seconds
        for url in files {
            let stamp = ((try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date)?
                .timeIntervalSince1970) ?? 0
            if stamp < cutoff { try? FileManager.default.removeItem(at: url) }
        }
    }

    private func fileURL(for key: String) -> URL {
        let safe = key.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return directory.appendingPathComponent("upload-\(safe).json")
    }
}
