import Foundation
import AppKit
import FileProvider
import BHPanCore

enum FinderLocation {
    static var domain: NSFileProviderDomain {
        let domain = NSFileProviderDomain(identifier: NSFileProviderDomainIdentifier(BHPanShared.domainIdentifier),
                                          displayName: BHPanShared.domainDisplayName)
        if #available(macOS 26.0, *) {
            domain.supportsStringSearchRequest = true
        }
        return domain
    }

    static var manager: NSFileProviderManager? {
        NSFileProviderManager(for: domain)
    }

    static func addIfNeeded() async throws -> Bool {
        let existing = try await domains()
        if let current = existing.first(where: { $0.identifier.rawValue == BHPanShared.domainIdentifier }) {
            if #available(macOS 26.0, *), !current.supportsStringSearchRequest {
                current.supportsStringSearchRequest = true
                do {
                    try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                        NSFileProviderManager.add(current) { error in
                            if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                        }
                    }
                } catch {
                    let ns = error as NSError
                    if ns.domain != NSCocoaErrorDomain || ns.code != NSFileWriteFileExistsError {
                        throw error
                    }
                }
            }
            return false
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            NSFileProviderManager.add(domain) { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
        return true
    }

    static func domains() async throws -> [NSFileProviderDomain] {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[NSFileProviderDomain], Error>) in
            NSFileProviderManager.getDomainsWithCompletionHandler { domains, error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume(returning: domains) }
            }
        }
    }

    static func remove() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            NSFileProviderManager.remove(domain) { _ in continuation.resume() }
        }
    }

    static func rootURL() async -> URL? {
        guard let manager else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<URL?, Never>) in
            manager.getUserVisibleURL(for: .rootContainer) { url, _ in
                continuation.resume(returning: url)
            }
        }
    }

    static func signalChange(extra: [String] = []) {
        guard let manager else { return }
        manager.signalEnumerator(for: .rootContainer) { _ in }
        manager.signalEnumerator(for: .workingSet) { _ in }
        for id in Set(extra) where !id.isEmpty && id != FinderIdentifiers.root && id != FinderIdentifiers.workingSet {
            manager.signalEnumerator(for: NSFileProviderItemIdentifier(id)) { _ in }
        }
    }

    static func visibleURL(for identifier: String) async -> URL? {
        guard let manager else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<URL?, Never>) in
            manager.getUserVisibleURL(for: NSFileProviderItemIdentifier(identifier)) { url, _ in
                continuation.resume(returning: url)
            }
        }
    }

    static func isEnabled() -> Bool {
        BHPanShared.domainEnabled()
    }

    /// Behavioural check: asks FileProvider to enumerate the domain root from the visible
    /// location. Returns true when enumeration works, false on `domainDisabled` (-2011),
    /// nil when the state cannot be determined (no domain, auth error, other failures).
    /// This is the authoritative enablement signal; the plist read is only a fallback.
    static func probeEnabled() async -> Bool? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool?, Never>) in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: probeEnabledBlocking())
            }
        }
    }

    /// Blocking form of `probeEnabled()`: resolves the visible root and enumerates it
    /// under file coordination. Also used by the headless `--probe-domain` hook.
    static func probeEnabledBlocking() -> Bool? {
        guard let manager else { return nil }
        let semaphore = DispatchSemaphore(value: 0)
        var root: URL?
        var urlError: NSError?
        manager.getUserVisibleURL(for: .rootContainer) { url, error in
            root = url
            urlError = error as NSError?
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 10)
        if let urlError, isDomainDisabled(urlError) { return false }
        guard let url = root else { return nil }

        var result: Bool?
        var coordError: NSError?
        let coordinator = NSFileCoordinator()
        coordinator.coordinate(readingItemAt: url, options: [], error: &coordError) { readURL in
            do {
                _ = try FileManager.default.contentsOfDirectory(atPath: readURL.path)
                result = true
            } catch {
                let ns = error as NSError
                if isDomainDisabled(ns) { result = false }
            }
        }
        if result == nil, let coordError, isDomainDisabled(coordError) {
            result = false
        }
        return result
    }

    private static func isDomainDisabled(_ error: NSError) -> Bool {
        error.domain == NSFileProviderErrorDomain && error.code == NSFileProviderError.Code.domainDisabled.rawValue
    }

    /// Finder hides every FileProvider location under Locations when its own
    /// "Cloud Storage" sidebar switch is off (`com.apple.finder showcloudservices`).
    static func cloudStorageSidebarEnabled() -> Bool? {
        guard let prefs = UserDefaults(suiteName: "com.apple.finder") else { return nil }
        return prefs.object(forKey: "showcloudservices") as? Bool
    }

    static func enableCloudStorageSidebar() {
        run("/usr/bin/defaults", ["write", "com.apple.finder", "showcloudservices", "-bool", "true"])
        run("/usr/bin/killall", ["Finder"])
    }

    private static func run(_ path: String, _ args: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }

    /// Opens System Settings → General → Login Items & Extensions (File Providers live there).
    static func openExtensionsSettings() {
        for candidate in [
            "x-apple.systempreferences:com.apple.LoginItems-Settings.extension",
            "x-apple.systempreferences:com.apple.ExtensionsPreferences",
        ] {
            if let url = URL(string: candidate), NSWorkspace.shared.open(url) { return }
        }
    }
}
