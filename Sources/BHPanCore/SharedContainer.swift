import Foundation

public enum BHPanShared {
    public static let appGroupID = "group.com.anthonyrm.bhpan"
    public static let domainIdentifier = "bhpan"
    public static let domainDisplayName = "北航云盘"
    public static let extensionBundleID = "com.anthonyrm.bhpan.fileprovider"

    /// Shared container URL when the process is entitled to the app group.
    public static func groupContainer() -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    /// True when the Finder FileProvider domain is switched on.
    /// The system stores the user toggle in `~/Library/Application Support/FileProvider/<ext-id>/Domains.plist`;
    /// disabled domains exist but return no items.
    public static func domainEnabled(domainIdentifier: String = domainIdentifier) -> Bool {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support", isDirectory: true)
        let plist = support.appendingPathComponent("FileProvider/\(extensionBundleID)/Domains.plist")
        return domainEnabled(domainIdentifier: domainIdentifier, plistURL: plist)
    }

    /// Parses a persisted FileProvider `Domains.plist` document (testable without the system file).
    public static func domainEnabled(domainIdentifier: String, plistURL: URL) -> Bool {
        guard let data = try? Data(contentsOf: plistURL),
              let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let record = root[domainIdentifier] as? [String: Any] else { return false }
        return (record["Enabled"] as? Bool) ?? false
    }

    /// Resolves the location state from the behavioural probe (authoritative when
    /// conclusive) and the persisted plist flag (only a fallback: it can lag or
    /// disagree with the live System Settings switch).
    public static func resolvedEnabled(probe: Bool?, plist: Bool) -> Bool {
        probe ?? plist
    }
}

/// Refreshes the OAuth session while serialising across processes (app + Finder extension).
/// Both processes share `session.json`; whoever refreshes first rotates the refresh token
/// and writes it back, the other re-reads the fresh token instead of replaying the old one.
public enum SessionRefreshCoordinator {
    private static let queue = DispatchQueue(label: "bhpan.session.refresh")

    public static func refreshIfNeeded(store: SessionStore, current: UserSession) async throws -> UserSession {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    continuation.resume(returning: try refreshLocked(store: store, current: current))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func refreshLocked(store: SessionStore, current: UserSession) throws -> UserSession {
        let lockURL = store.paths.root.appendingPathComponent("session.lock")
        try? FileManager.default.createDirectory(at: store.paths.root, withIntermediateDirectories: true)
        let fd = open(lockURL.path, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else {
            return try refreshBlocking(store: store, session: current)
        }
        defer {
            flock(fd, LOCK_UN)
            close(fd)
        }
        _ = flock(fd, LOCK_EX)
        let latest = store.load() ?? current
        if latest.expiresAt.timeIntervalSinceNow > 120 {
            return latest
        }
        return try refreshBlocking(store: store, session: latest)
    }

    private static func refreshBlocking(store: SessionStore, session: UserSession) throws -> UserSession {
        let oauth = OAuthClient(server: session.server)
        let semaphore = DispatchSemaphore(value: 0)
        var result: Result<UserSession, Error> = .failure(OAuthError("refresh failed"))
        Task {
            do {
                let fresh = try await oauth.refresh(session: session)
                result = .success(fresh)
            } catch {
                result = .failure(error)
            }
            semaphore.signal()
        }
        semaphore.wait()
        switch result {
        case .success(let fresh):
            try? store.save(fresh)
            return fresh
        case .failure(let error):
            throw error
        }
    }
}
