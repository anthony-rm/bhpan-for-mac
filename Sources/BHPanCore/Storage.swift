import Foundation

public func realHome() -> String {
    if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir {
        return String(cString: dir)
    }
    return NSHomeDirectory()
}

public struct BHPanPaths: Sendable {
    public var root: URL

    public init(root: URL) {
        self.root = root
    }

    public static func standard() -> BHPanPaths {
        let env = ProcessInfo.processInfo.environment
        if let dir = env["BHPAN_HOME"], !dir.isEmpty {
            return BHPanPaths(root: URL(fileURLWithPath: (dir as NSString).expandingTildeInPath, isDirectory: true))
        }
        // Use the real home directory: inside the sandboxed Finder extension, FileManager
        // reports the container as home, but the shared data lives in ~/Library/Application Support.
        let home = realHome()
        let support = URL(fileURLWithPath: home, isDirectory: true).appendingPathComponent("Library/Application Support", isDirectory: true)
        return BHPanPaths(root: support.appendingPathComponent("BHPan", isDirectory: true))
    }

    public var sessionFile: URL { root.appendingPathComponent("session.json") }
    public var configFile: URL { root.appendingPathComponent("config.json") }
    public var stateFile: URL { root.appendingPathComponent("sync-state.json") }
    public var metadataFile: URL { root.appendingPathComponent("metadata.json") }
    public var linksFile: URL { root.appendingPathComponent("links.json") }
    public var ownedLinksFile: URL { root.appendingPathComponent("owned-links.json") }
    public var favoritesFile: URL { root.appendingPathComponent("favorites.json") }
    public var pinsFile: URL { root.appendingPathComponent("pins.json") }
    public var actionsFile: URL { root.appendingPathComponent("action-queue.json") }
    public var cancelRequestsFile: URL { root.appendingPathComponent("cancel-requests.json") }
    public var tempDir: URL { root.appendingPathComponent("tmp", isDirectory: true) }

    public func ensureRoot() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    public func ensureTempDir() throws {
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }
}

public enum JSONFile {
    public static func load<T: Decodable>(_ type: T.Type, from url: URL) throws -> T? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(type, from: data)
    }

    public static func save<T: Encodable>(_ value: T, to url: URL, secure: Bool = false) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(value)
        try data.write(to: url, options: .atomic)
        if secure {
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
    }
}

public final class SessionStore: @unchecked Sendable {
    public let paths: BHPanPaths

    public init(paths: BHPanPaths = .standard()) {
        self.paths = paths
    }

    public func load() -> UserSession? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let data = try? Data(contentsOf: paths.sessionFile) else { return nil }
        return try? decoder.decode(UserSession.self, from: data)
    }

    public func save(_ session: UserSession) throws {
        try paths.ensureRoot()
        try JSONFile.save(session, to: paths.sessionFile, secure: true)
    }

    public func clear() {
        try? FileManager.default.removeItem(at: paths.sessionFile)
    }
}

public final class ConfigStore: @unchecked Sendable {
    public let paths: BHPanPaths

    public init(paths: BHPanPaths = .standard()) {
        self.paths = paths
    }

    public func load() -> AppConfig {
        (try? JSONFile.load(AppConfig.self, from: paths.configFile)) ?? AppConfig()
    }

    public func save(_ config: AppConfig) throws {
        try paths.ensureRoot()
        try JSONFile.save(config, to: paths.configFile)
    }
}

public final class SyncStateStore: @unchecked Sendable {
    public let paths: BHPanPaths

    public init(paths: BHPanPaths = .standard()) {
        self.paths = paths
    }

    public func load() -> SyncStateFile {
        (try? JSONFile.load(SyncStateFile.self, from: paths.stateFile)) ?? SyncStateFile()
    }

    public func save(_ state: SyncStateFile) throws {
        try paths.ensureRoot()
        try JSONFile.save(state, to: paths.stateFile, secure: true)
    }
}
