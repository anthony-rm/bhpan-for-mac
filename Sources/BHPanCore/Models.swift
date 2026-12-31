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
    public var created: Date?
    public var modified: Date?

    public init(id: String, name: String, category: LibraryCategory, rev: String? = nil,
                created: Date? = nil, modified: Date? = nil) {
        self.id = id
        self.name = name
        self.category = category
        self.rev = rev
        self.created = created
        self.modified = modified
    }
}

public struct DirEntry: Equatable, Sendable {
    public var docid: String
    public var name: String
    public var isDir: Bool
    public var size: Int64
    public var rev: String
    public var modified: Date
    public var created: Date

    public init(docid: String, name: String, isDir: Bool, size: Int64, rev: String, modified: Date,
                created: Date = Date(timeIntervalSince1970: 0)) {
        self.docid = docid
        self.name = name
        self.isDir = isDir
        self.size = size
        self.rev = rev
        self.modified = modified
        self.created = created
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

public extension UserSession {
    /// True when the access token is past expiry with no refresh token to renew it.
    func needsSignIn(at date: Date = Date()) -> Bool {
        expiresAt <= date && refreshToken.isEmpty
    }

    /// True when the access token should be refreshed before the next request.
    func accessTokenNeedsRefresh(at date: Date = Date(), window: TimeInterval = 120) -> Bool {
        expiresAt.timeIntervalSince(date) <= window
    }
}

public struct AppConfig: Codable, Equatable, Sendable {
    public static let defaultLocalRoot = "~/北航云盘"
    public static let defaultHotkey = "opt+cmd+b"

    public var localRoot: String
    public var syncIntervalSeconds: Double
    public var mirrorEnabled: Bool
    public var language: String
    /// Global hotkey preset: `off`, `opt+cmd+b`, `opt+cmd+space`, `ctrl+cmd+b`.
    public var hotkey: String
    public var completionSound: Bool
    /// Library chosen as the upload destination; nil means the personal library.
    public var uploadLibraryID: String?
    /// Last onboarding step reached, so the assistant resumes where it stopped.
    public var onboardingStep: Int
    public var lastAccount: String?

    public init(localRoot: String = AppConfig.defaultLocalRoot,
                syncIntervalSeconds: Double = 60, mirrorEnabled: Bool = false, language: String = "system",
                hotkey: String = AppConfig.defaultHotkey, completionSound: Bool = false,
                uploadLibraryID: String? = nil, onboardingStep: Int = 0, lastAccount: String? = nil) {
        self.localRoot = localRoot
        self.syncIntervalSeconds = syncIntervalSeconds
        self.mirrorEnabled = mirrorEnabled
        self.language = language
        self.hotkey = hotkey
        self.completionSound = completionSound
        self.uploadLibraryID = uploadLibraryID
        self.onboardingStep = onboardingStep
        self.lastAccount = lastAccount
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.localRoot = try c.decodeIfPresent(String.self, forKey: .localRoot) ?? AppConfig.defaultLocalRoot
        self.syncIntervalSeconds = try c.decodeIfPresent(Double.self, forKey: .syncIntervalSeconds) ?? 60
        self.mirrorEnabled = try c.decodeIfPresent(Bool.self, forKey: .mirrorEnabled) ?? false
        self.language = try c.decodeIfPresent(String.self, forKey: .language) ?? "system"
        self.hotkey = try c.decodeIfPresent(String.self, forKey: .hotkey) ?? AppConfig.defaultHotkey
        self.completionSound = try c.decodeIfPresent(Bool.self, forKey: .completionSound) ?? false
        self.uploadLibraryID = try c.decodeIfPresent(String.self, forKey: .uploadLibraryID)
        self.onboardingStep = try c.decodeIfPresent(Int.self, forKey: .onboardingStep) ?? 0
        self.lastAccount = try c.decodeIfPresent(String.self, forKey: .lastAccount)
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

    /// Library listings return ISO-8601 strings.
    static func bhDate(iso: String?) -> Date? {
        guard let iso, !iso.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: iso) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: iso)
    }
}
