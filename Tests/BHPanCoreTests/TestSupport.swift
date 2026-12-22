import Foundation
import Testing
@testable import BHPanCore

func makeTempDir(_ prefix: String = "bhpan-tests") throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// In-memory efast server used by engine and resolver tests.
final class FakeRemoteAPI: RemoteAPI, @unchecked Sendable {
    struct Node {
        var docid: String
        var name: String
        var isDir: Bool
        var data: Data
        var rev: String
        var modified: Date
    }

    let rootDocid = "root"
    private(set) var nodes: [String: Node] = [:]
    private(set) var parents: [String: String] = [:]
    private var nextId = 1
    private var revCounter = 0
    var failingDocids: Set<String> = []

    init() {
        nodes[rootDocid] = Node(docid: rootDocid, name: "root", isDir: true, data: Data(),
                                rev: "root-rev", modified: Date(timeIntervalSince1970: 1_600_000_000))
    }

    func nextRev() -> String {
        revCounter += 1
        return String(format: "rev-%04d", revCounter)
    }

    @discardableResult
    func addDir(_ name: String, parent: String? = nil, modified: Date? = nil) -> String {
        let docid = "doc-\(nextId)"
        nextId += 1
        nodes[docid] = Node(docid: docid, name: name, isDir: true, data: Data(), rev: nextRev(),
                            modified: modified ?? Date(timeIntervalSince1970: 1_700_000_000))
        parents[docid] = parent ?? rootDocid
        return docid
    }

    @discardableResult
    func addFile(_ name: String, parent: String? = nil, data: Data, modified: Date? = nil) -> String {
        let docid = "doc-\(nextId)"
        nextId += 1
        nodes[docid] = Node(docid: docid, name: name, isDir: false, data: data, rev: nextRev(),
                            modified: modified ?? Date(timeIntervalSince1970: 1_700_000_000))
        parents[docid] = parent ?? rootDocid
        return docid
    }

    func updateRemoteData(docid: String, data: Data) {
        guard var node = nodes[docid] else { return }
        node.data = data
        node.rev = nextRev()
        node.modified = Date(timeIntervalSince1970: 1_700_100_000)
        nodes[docid] = node
    }

    func removeRemote(docid: String) {
        for child in children(docid) { removeRemote(docid: child.docid) }
        nodes.removeValue(forKey: docid)
        parents.removeValue(forKey: docid)
    }

    func children(_ parent: String) -> [Node] {
        nodes.values.filter { parents[$0.docid] == parent }.sorted { $0.name < $1.name }
    }

    func find(parent: String, name: String) -> Node? {
        children(parent).first { $0.name == name }
    }

    func docid(of path: String) -> String? {
        var current = rootDocid
        for component in path.split(separator: "/").map(String.init) {
            guard let child = find(parent: current, name: component) else { return nil }
            current = child.docid
        }
        return current
    }

    func files() -> [String: Data] {
        var result: [String: Data] = [:]
        for node in nodes.values where !node.isDir {
            var parts = [node.name]
            var cursor = parents[node.docid]
            while let c = cursor, c != rootDocid, let parent = nodes[c] {
                parts.insert(parent.name, at: 0)
                cursor = parents[c]
            }
            result[parts.joined(separator: "/")] = node.data
        }
        return result
    }

    // MARK: RemoteAPI

    func listDir(docid: String) async throws -> [DirEntry] {
        guard nodes[docid] != nil else {
            throw APIError(status: 404, code: 404002006, message: "not found")
        }
        return children(docid).map { node in
            DirEntry(docid: node.docid, name: node.name, isDir: node.isDir, size: node.isDir ? -1 : Int64(node.data.count),
                     rev: node.rev, modified: node.modified)
        }
    }

    func createDir(parent: String, name: String) async throws -> String {
        addDir(name, parent: parent)
    }

    func deleteFile(docid: String) async throws {
        removeRemote(docid: docid)
    }

    func deleteDir(docid: String) async throws {
        removeRemote(docid: docid)
    }

    func upload(parent: String, name: String, existingDocId: String?, fileURL: URL, length: Int64) async throws -> UploadedFile {
        let data = try Data(contentsOf: fileURL)
        if let existingDocId, var node = nodes[existingDocId] {
            node.data = data
            node.rev = nextRev()
            node.modified = Date(timeIntervalSince1970: 1_700_200_000)
            nodes[existingDocId] = node
            return UploadedFile(docid: existingDocId, rev: node.rev, size: Int64(data.count), name: node.name)
        }
        let docid = addFile(name, parent: parent, data: data)
        let node = nodes[docid]!
        return UploadedFile(docid: docid, rev: node.rev, size: Int64(data.count), name: name)
    }

    func download(docid: String, to: URL) async throws -> Int64 {
        if failingDocids.contains(docid) {
            throw APIError(status: 500, code: nil, message: "simulated failure")
        }
        guard let node = nodes[docid] else {
            throw APIError(status: 404, code: 404002006, message: "not found")
        }
        try node.data.write(to: to)
        return Int64(node.data.count)
    }

    func rename(docid: String, name: String, isDir: Bool) async throws {
        guard var node = nodes[docid] else {
            throw APIError(status: 404, code: 404002006, message: "not found")
        }
        let parent = parents[docid] ?? rootDocid
        if children(parent).contains(where: { $0.docid != docid && $0.name == name }) {
            throw APIError(status: 403, code: 403002039, message: "name exists")
        }
        node.name = name
        nodes[docid] = node
    }

    func move(docid: String, destParentDocid: String, isDir: Bool) async throws -> String {
        guard let node = nodes[docid], nodes[destParentDocid] != nil else {
            throw APIError(status: 404, code: 404002006, message: "not found")
        }
        if children(destParentDocid).contains(where: { $0.docid != docid && $0.name == node.name }) {
            throw APIError(status: 403, code: 403002039, message: "name exists")
        }
        parents[docid] = destParentDocid
        return docid
    }
}

func makeState(_ entries: [String: SyncEntryState] = [:], libraryId: String = "root") -> LibrarySyncState {
    LibrarySyncState(libraryId: libraryId, entries: entries)
}

extension LibrarySyncState {
    mutating func set(_ path: String, docid: String, rev: String, size: Int64, isDir: Bool = false, localMtime: Double, remoteModified: Double = 0) {
        entries[path] = SyncEntryState(docid: docid, isDir: isDir, rev: rev, size: size, localMtime: localMtime, remoteModified: remoteModified)
    }
}
