import Foundation
import AppKit
import FileProvider
import BHPanCore

enum FinderLocation {
    static var domain: NSFileProviderDomain {
        NSFileProviderDomain(identifier: NSFileProviderDomainIdentifier(BHPanShared.domainIdentifier),
                             displayName: BHPanShared.domainDisplayName)
    }

    static var manager: NSFileProviderManager? {
        NSFileProviderManager(for: domain)
    }

    /// Adds the domain if absent. Returns true when it was newly created.
    static func addIfNeeded() async throws -> Bool {
        let existing = try await domains()
        if existing.contains(where: { $0.identifier.rawValue == BHPanShared.domainIdentifier }) {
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

    static func signalChange() {
        guard let manager else { return }
        manager.signalEnumerator(for: .rootContainer) { _ in }
        manager.signalEnumerator(for: .workingSet) { _ in }
    }

    static func isEnabled() -> Bool {
        BHPanShared.domainEnabled()
    }

    /// Behavioural check: asks FileProvider to enumerate the domain root from the visible
    /// location. Returns true when enumeration works, false on `domainDisabled` (-2011),
    /// nil when the state cannot be determined (no domain, auth error, other failures).
    /// This is the authoritative enablement signal; the plist read is only a fallback.
    static func probeEnabled() async -> Bool? {
        guard let url = await rootURL() else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool?, Never>) in
            DispatchQueue.global(qos: .utility).async {
                var result: Bool?
                var coordError: NSError?
                let coordinator = NSFileCoordinator()
                coordinator.coordinate(readingItemAt: url, options: [], error: &coordError) { readURL in
                    do {
                        _ = try FileManager.default.contentsOfDirectory(atPath: readURL.path)
                        result = true
                    } catch {
                        let ns = error as NSError
                        if ns.domain == NSFileProviderErrorDomain && ns.code == -2011 { result = false }
                    }
                }
                if result == nil, let coordError {
                    let ns = coordError as NSError
                    if ns.domain == NSFileProviderErrorDomain && ns.code == -2011 { result = false }
                }
                continuation.resume(returning: result)
            }
        }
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
