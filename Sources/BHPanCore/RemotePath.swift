import Foundation

public struct ResolvedRemote: Equatable, Sendable {
    public var docid: String
    public var isDir: Bool
    public var library: Library

    public init(docid: String, isDir: Bool, library: Library) {
        self.docid = docid
        self.isDir = isDir
        self.library = library
    }
}

public enum RemotePathError: Error, LocalizedError, Equatable {
    case empty
    case libraryNotFound(String)
    case ambiguousLibrary(String, [LibraryCategory])
    case notFound(String)

    public var errorDescription: String? {
        switch self {
        case .empty: return L10n.t("路径为空", "Empty path")
        case .libraryNotFound(let name): return L10n.t("未找到文档库: \(name)", "Library not found: \(name)", "Bibliothèque introuvable : \(name)")
        case .ambiguousLibrary(let name, let categories):
            return L10n.t("文档库 \(name) 出现在多个分类中: \(categories.map(\.folderName).joined(separator: ", "))，请带分类名",
                          "Library \(name) exists in several categories: \(categories.map(\.folderName).joined(separator: ", ")) — include the category")
        case .notFound(let path): return L10n.t("未找到: \(path)", "Not found: \(path)", "Introuvable : \(path)")
        }
    }
}

/// Resolves friendly paths like `我的文档库/个人文档库/folder/file.txt` or `folder/file.txt`
/// (bare paths are looked up in the user's personal library) into efast docids.
public struct RemotePathResolver: Sendable {
    public let libraries: [Library]
    private let api: RemoteAPI

    public init(libraries: [Library], api: RemoteAPI) {
        self.libraries = libraries
        self.api = api
    }

    public func resolve(_ rawPath: String) async throws -> ResolvedRemote {
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let components = trimmed.split(separator: "/").map(String.init)
        guard !components.isEmpty else { throw RemotePathError.empty }

        var index = 0
        var library: Library
        if let category = LibraryCategory(folderName: components[0]) {
            guard components.count >= 2 else { throw RemotePathError.libraryNotFound(components[0]) }
            let name = components[1]
            let matches = libraries.filter { $0.category == category && $0.name == name }
            guard let found = matches.first else { throw RemotePathError.libraryNotFound(name) }
            library = found
            index = 2
        } else if let found = matchLibrary(named: components[0]) {
            library = found
            index = 1
        } else {
            // bare path inside the personal library
            guard let personal = libraries.first(where: { $0.category == .personal }) else {
                throw RemotePathError.libraryNotFound(components[0])
            }
            library = personal
            index = 0
        }

        var currentDocid = library.id
        var isDir = true
        var walked = ""
        for component in components[index...] {
            let entries = try await api.listDir(docid: currentDocid)
            guard let entry = entries.first(where: { $0.name == component }) else {
                throw RemotePathError.notFound(walked.isEmpty ? component : walked + "/" + component)
            }
            currentDocid = entry.docid
            isDir = entry.isDir
            walked = walked.isEmpty ? component : walked + "/" + component
        }
        return ResolvedRemote(docid: currentDocid, isDir: isDir, library: library)
    }

    private func matchLibrary(named name: String) -> Library? {
        let matches = libraries.filter { $0.name == name }
        if matches.count == 1 { return matches[0] }
        if matches.count > 1 {
            // Prefer the personal library when a name repeats across categories.
            return matches.first(where: { $0.category == .personal }) ?? matches[0]
        }
        return nil
    }
}
