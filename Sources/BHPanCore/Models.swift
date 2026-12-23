import Foundation

public enum LibraryCategory: String, Codable, CaseIterable, Sendable {
    case personal = "user_doc_lib"
    case shared = "shared_user_doc_lib"
    case department = "department_doc_lib"
    case custom = "custom_doc_lib"

    public var folderName: String {
        switch self {
        case .personal: return "我的文档库"
        case .shared: return "共享文档库"
        case .department: return "部门文档库"
        case .custom: return "自定义文档库"
        }
    }

    public init?(folderName: String) {
        guard let match = LibraryCategory.allCases.first(where: { $0.folderName == folderName }) else { return nil }
        self = match
    }
}

public struct Library: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var category: LibraryCategory
    public var rev: String?

    public init(id: String, name: String, category: LibraryCategory, rev: String? = nil) {
        self.id = id
        self.name = name
        self.category = category
        self.rev = rev
    }
}

public struct DirEntry: Equatable, Sendable {
    public var docid: String
    public var name: String
    public var isDir: Bool
    public var size: Int64
    public var rev: String
    public var modified: Date

    public init(docid: String, name: String, isDir: Bool, size: Int64, rev: String, modified: Date) {
        self.docid = docid
        self.name = name
        self.isDir = isDir
        self.size = size
        self.rev = rev
        self.modified = modified
    }
}

public struct RemoteNode: Equatable, Sendable {
    public var docid: String
    public var path: String
    public var isDir: Bool
    public var size: Int64
    public var rev: String
    public var modified: Date

    public init(docid: String, path: String, isDir: Bool, size: Int64, rev: String, modified: Date) {
        self.docid = docid
        self.path = path
        self.isDir = isDir
        self.size = size
        self.rev = rev
        self.modified = modified
    }
}

public struct LocalNode: Equatable, Sendable {
    public var path: String
    public var isDir: Bool
    public var size: Int64
    public var mtime: Double

    public init(path: String, isDir: Bool, size: Int64, mtime: Double) {
        self.path = path
        self.isDir = isDir
        self.size = size
        self.mtime = mtime
    }
}

public struct UserSession: Codable, Equatable, Sendable {
    public var server: String
    public var account: String
    public var clientId: String
    public var clientSecret: String
    public var redirectURI: String
    public var accessToken: String
    public var refreshToken: String
    public var expiresAt: Date
    public var publicKeyPEM: String?

    public init(server: String, account: String, clientId: String, clientSecret: String, redirectURI: String,
                accessToken: String, refreshToken: String, expiresAt: Date, publicKeyPEM: String? = nil) {
        self.server = server
        self.account = account
        self.clientId = clientId
        self.clientSecret = clientSecret
        self.redirectURI = redirectURI
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.expiresAt = expiresAt
        self.publicKeyPEM = publicKeyPEM
    }
}

public struct AppConfig: Codable, Equatable, Sendable {
    public static let defaultLocalRoot = "~/北航云盘"

    public var localRoot: String
    public var enabledLibraryIds: [String]
    public var syncIntervalSeconds: Double
    public var mirrorEnabled: Bool
    public var language: String
    /// False = show every library in Finder (default); true = filter by `enabledLibraryIds`.
    public var libraryFilterExplicit: Bool

    public init(localRoot: String = AppConfig.defaultLocalRoot, enabledLibraryIds: [String] = [],
                syncIntervalSeconds: Double = 60, mirrorEnabled: Bool = false, language: String = "system",
                libraryFilterExplicit: Bool = false) {
        self.localRoot = localRoot
        self.enabledLibraryIds = enabledLibraryIds
        self.syncIntervalSeconds = syncIntervalSeconds
        self.mirrorEnabled = mirrorEnabled
        self.language = language
        self.libraryFilterExplicit = libraryFilterExplicit
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.localRoot = try c.decodeIfPresent(String.self, forKey: .localRoot) ?? AppConfig.defaultLocalRoot
        self.enabledLibraryIds = try c.decodeIfPresent([String].self, forKey: .enabledLibraryIds) ?? []
        self.syncIntervalSeconds = try c.decodeIfPresent(Double.self, forKey: .syncIntervalSeconds) ?? 60
        self.mirrorEnabled = try c.decodeIfPresent(Bool.self, forKey: .mirrorEnabled) ?? false
        self.language = try c.decodeIfPresent(String.self, forKey: .language) ?? "system"
        self.libraryFilterExplicit = try c.decodeIfPresent(Bool.self, forKey: .libraryFilterExplicit) ?? false
    }

    public var expandedLocalRoot: String {
        (localRoot as NSString).expandingTildeInPath
    }
}

public struct UploadedFile: Equatable, Sendable {
    public var docid: String
    public var rev: String
    public var size: Int64
    public var name: String

    public init(docid: String, rev: String, size: Int64, name: String) {
        self.docid = docid
        self.rev = rev
        self.size = size
        self.name = name
    }
}

public struct SyncEntryState: Codable, Equatable, Sendable {
    public var docid: String
    public var isDir: Bool
    public var rev: String
    public var size: Int64
    public var localMtime: Double
    public var remoteModified: Double

    public init(docid: String, isDir: Bool, rev: String, size: Int64, localMtime: Double, remoteModified: Double) {
        self.docid = docid
        self.isDir = isDir
        self.rev = rev
        self.size = size
        self.localMtime = localMtime
        self.remoteModified = remoteModified
    }
}

public struct LibrarySyncState: Codable, Equatable, Sendable {
    public var libraryId: String
    public var localPath: String
    public var entries: [String: SyncEntryState]

    public init(libraryId: String, localPath: String = "", entries: [String: SyncEntryState] = [:]) {
        self.libraryId = libraryId
        self.localPath = localPath
        self.entries = entries
    }
}

public struct SyncStateFile: Codable, Equatable, Sendable {
    public var version: Int
    public var libraries: [String: LibrarySyncState]

    public init(version: Int = 1, libraries: [String: LibrarySyncState] = [:]) {
        self.version = version
        self.libraries = libraries
    }
}

public extension Date {
    /// efast returns microsecond timestamps since 1970.
    static func bhDate(micros: Int64?) -> Date {
        Date(timeIntervalSince1970: Double(micros ?? 0) / 1_000_000)
    }
}
