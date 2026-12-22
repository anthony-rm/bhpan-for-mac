import AppKit
import Foundation
import FileProvider
import BHPanCore

@main
enum BHPanAppMain {
    @MainActor
    static func main() {
        // Maintenance hook used by scripts/uninstall code paths: drop the Finder domain.
        if CommandLine.arguments.contains("--remove-domain") {
            let semaphore = DispatchSemaphore(value: 0)
            NSFileProviderManager.remove(FinderLocation.domain) { _ in semaphore.signal() }
            _ = semaphore.wait(timeout: .now() + 15)
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        Self.delegate = delegate
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    @MainActor private static var delegate: AppDelegate?
}
