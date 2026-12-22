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
