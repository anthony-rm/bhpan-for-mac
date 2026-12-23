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
        // Diagnostics hook: report enablement signals without creating any UI.
        if CommandLine.arguments.contains("--probe-domain") {
            let plist = FinderLocation.isEnabled()
            let probed = FinderLocation.probeEnabledBlocking()
            print("plist=\(plist) probe=\(probed.map(String.init) ?? "nil")")
            return
        }
        if CommandLine.arguments.contains("--probe-menu") {
            _ = NSApplication.shared
            let menu = AppDelegate.makeMainMenu()
            for item in menu.items {
                let entries = (item.submenu?.items ?? []).filter { !$0.isSeparatorItem }
                print(item.submenu?.title ?? "app", entries.map { "\($0.title)[\($0.keyEquivalent)]" }.joined(separator: " "))
            }
            return
        }
        if CommandLine.arguments.contains("--probe-list") {
            _ = NSApplication.shared
            let raw = CommandLine.arguments.drop(while: { $0 != "--probe-list" }).dropFirst().first ?? ""
            let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
            var coordError: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { readURL in
                do {
                    let names = try FileManager.default.contentsOfDirectory(atPath: readURL.path)
                    print("entries(\(names.count)):", names.sorted())
                } catch {
                    do {
                        let data = try Data(contentsOf: readURL)
                        print("file bytes(\(data.count)) prefix:", String(decoding: data.prefix(32), as: UTF8.self))
                    } catch {
                        print("list/read error:", error)
                    }
                }
            }
            if let coordError { print("coord error:", coordError.localizedDescription) }
            return
        }
        if CommandLine.arguments.contains("--probe-write") {
            _ = NSApplication.shared
            let rest = Array(CommandLine.arguments.drop(while: { $0 != "--probe-write" }).dropFirst())
            let raw = rest.first ?? ""
            let text = rest.dropFirst().first ?? ""
            let url = URL(fileURLWithPath: (raw as NSString).expandingTildeInPath)
            var coordError: NSError?
            var writeError: Error?
            NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordError) { writeURL in
                do {
                    try Data(text.utf8).write(to: writeURL, options: .atomic)
                } catch {
                    writeError = error
                }
            }
            print("probe write path=\(raw) coord=\(coordError?.localizedDescription ?? "ok") write=\(writeError?.localizedDescription ?? "ok")")
            return
        }
        if CommandLine.arguments.contains("--probe-signal") {
            _ = NSApplication.shared
            let manager = FinderLocation.manager
            let extra = CommandLine.arguments.drop(while: { $0 != "--probe-signal" }).dropFirst().first ?? ""
            let sem1 = DispatchSemaphore(value: 0)
            manager?.signalEnumerator(for: .rootContainer) { error in
                print("signal root:", error?.localizedDescription ?? "ok")
                sem1.signal()
            }
            _ = sem1.wait(timeout: .now() + 10)
            let sem2 = DispatchSemaphore(value: 0)
            manager?.signalEnumerator(for: .workingSet) { error in
                print("signal workingSet:", error?.localizedDescription ?? "ok")
                sem2.signal()
            }
            _ = sem2.wait(timeout: .now() + 10)
            if !extra.isEmpty {
                let sem3 = DispatchSemaphore(value: 0)
                manager?.signalEnumerator(for: NSFileProviderItemIdentifier(extra)) { error in
                    print("signal \(extra):", error?.localizedDescription ?? "ok")
                    sem3.signal()
                }
                _ = sem3.wait(timeout: .now() + 10)
            }
            Thread.sleep(forTimeInterval: 3)
            return
        }
        if CommandLine.arguments.contains("--probe-search") {
            _ = NSApplication.shared
            let semaphore = DispatchSemaphore(value: 0)
            Task.detached {
                if #available(macOS 26.0, *) {
                    do {
                        let added = try await FinderLocation.addIfNeeded()
                        print("addIfNeeded added=\(added)")
                    } catch {
                        print("addIfNeeded error: \(error.localizedDescription)")
                    }
                    if let domains = try? await FinderLocation.domains(),
                       let ours = domains.first(where: { $0.identifier.rawValue == BHPanShared.domainIdentifier }) {
                        print("domain supportsStringSearchRequest=\(ours.supportsStringSearchRequest)")
                    } else {
                        print("domain not found")
                    }
                } else {
                    print("search API unavailable")
                }
                semaphore.signal()
            }
            _ = semaphore.wait(timeout: .now() + 15)
            return
        }
        if CommandLine.arguments.contains("--probe-root") {
            _ = NSApplication.shared
            let manager = FinderLocation.manager
            let sem1 = DispatchSemaphore(value: 0)
            manager?.signalEnumerator(for: .rootContainer) { error in
                print("signal:", error?.localizedDescription ?? "ok")
                sem1.signal()
            }
            _ = sem1.wait(timeout: .now() + 10)
            Thread.sleep(forTimeInterval: 2)
            let sem2 = DispatchSemaphore(value: 0)
            manager?.getUserVisibleURL(for: .rootContainer) { url, error in
                print("visible:", url?.path ?? "nil", error?.localizedDescription ?? "")
                if let url {
                    var coordError: NSError?
                    NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordError) { readURL in
                        let names = (try? FileManager.default.contentsOfDirectory(atPath: readURL.path)) ?? []
                        print("entries:", names.sorted())
                    }
                    if let coordError { print("coord error:", coordError.localizedDescription) }
                }
                sem2.signal()
            }
            _ = sem2.wait(timeout: .now() + 15)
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
