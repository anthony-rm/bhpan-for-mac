import AppKit
import Foundation
import FileProvider
import SwiftUI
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
        if CommandLine.arguments.contains("--probe-ui") {
            _ = NSApplication.shared
            let model = AppModel()
            // Detached hosting views evaluate the SwiftUI bodies without showing a window.
            func probe<V: View>(_ name: String, _ view: V, _ size: CGSize) {
                let host = NSHostingView(rootView: view)
                host.frame = NSRect(origin: .zero, size: size)
                host.layoutSubtreeIfNeeded()
                print("\(name): \(Int(host.fittingSize.width))x\(Int(host.fittingSize.height)) subviews=\(host.subviews.count)")
            }
            model.quota = QuotaInfo(allocated: 200_000_000_000, used: 9_990_000_000)
            model.libraries = [
                Library(id: "lib-personal", name: "安泰_73246201", category: .personal),
                Library(id: "lib-course", name: "Course materials", category: .custom),
            ]
            model.cacheStats = CacheStats(records: 128, files: 244, downloadedFiles: 12,
                                          downloadedBytes: 412_000_000, metadataBytes: 1_200_000)
            model.diskFree = 123_000_000_000
            model.diskTotal = 500_000_000_000
            model.ownedLinks = [OwnedShareLink(id: "a", title: "Course", url: "https://example.invalid/link/a",
                                               isDir: true, path: "我的文档库/Course",
                                               allow: ["display", "preview", "download"], password: "ABCD",
                                               accessedTimes: 3)]
            model.shareLinks = [ShareLink(id: "b", url: "https://example.invalid/link/b",
                                          title: "Shared folder", password: "1234")]
            model.favorites = [FavoriteItem(id: "f", name: "资料", isDir: true)]
            model.pins = [PinRecord(id: "p", name: "离线课程", docid: "gns://probe/course", isDir: true)]
            model.offlineFiles = 24
            model.offlineBytes = 300_000_000
            model.sidebarCloudStorageVisible = false
            model.conflictCopies = [FinderItemRecord(id: "gns:C", parentId: "gns:L", docid: "gns://LIB/C",
                                                     name: "notes (conflict 2026-12-23 14.05.11).docx", isDir: false,
                                                     size: 2_000, rev: "r", modified: Date().timeIntervalSince1970, kind: .file)]
            model.activity = ActivityState(
                active: [
                    TransferRecord(kind: .download, name: "lecture.mp4", size: 120_000_000, bytesDone: 54_000_000),
                    TransferRecord(kind: .upload, name: "IMG_8479.MOV", size: 4_453_454_206, bytesDone: 1_500_000_000),
                ],
                recent: [
                    TransferRecord(kind: .upload, name: "notes.pdf", size: 2_000_000,
                                   endedAt: Date().timeIntervalSince1970, ok: true,
                                   docid: "gns://9192/N/notes.pdf", isDirectory: false),
                    TransferRecord(kind: .download, name: "slides.pptx", size: 8_000_000,
                                   endedAt: Date().timeIntervalSince1970, ok: false, itemIdentifier: "probe",
                                   error: "HTTP 503", docid: "gns://9192/N/slides.pptx", isDirectory: false),
                ]
            )
            var queueUploading = UploadQueueItem(url: URL(fileURLWithPath: "/tmp/lecture.pdf"),
                                                 name: "lecture.pdf", isDirectory: false, size: 12_000_000)
            queueUploading.state = .uploading
            queueUploading.bytesDone = 5_000_000
            var queueFailed = UploadQueueItem(url: URL(fileURLWithPath: "/tmp/lab.zip"),
                                              name: "lab.zip", isDirectory: false, size: 88_000_000)
            queueFailed.state = .failed("Part upload failed (HTTP 503)")
            var queueDone = UploadQueueItem(url: URL(fileURLWithPath: "/tmp/notes.pdf"),
                                            name: "notes.pdf", isDirectory: false, size: 2_000_000)
            queueDone.state = .done
            model.uploadQueue = [
                queueUploading,
                UploadQueueItem(url: URL(fileURLWithPath: "/tmp/slides.pptx"),
                                name: "slides.pptx", isDirectory: false, size: 8_000_000),
                queueFailed,
                queueDone,
            ]
            model.lastRefreshMessage = "已检查 · 12:00"
            model.diagnostics = [
                DiagnosticResult(title: "连接", ok: true, detail: "182 ms · 9.99 GB / 200 GB"),
                DiagnosticResult(title: "Finder 扩展", ok: false, detail: "探测: 不可用 · 挂载: 不可访问"),
            ]
            for section in SettingsSection.allCases {
                model.settingsSection = section
                probe("settings-\(section.rawValue)", SettingsView(model: model), CGSize(width: 960, height: 680))
            }
            for step in 0...3 {
                model.onboardingStep = step
                if step == 3 { model.uploadTestResult = DiagnosticResult(title: "Envoi de 1 Mo", ok: true, detail: "0.4 s · 1 MB") }
                probe("onboarding-\(step)", OnboardingView(model: model), CGSize(width: 620, height: 560))
            }
            model.domainEnabled = true
            model.sidebarCloudStorageVisible = false
            model.onboardingStep = 2
            probe("onboarding-finder-enabled", OnboardingView(model: model), CGSize(width: 620, height: 560))
            model.domainEnabled = false
            model.sidebarCloudStorageVisible = true
            model.onboardingStep = 1
            model.showPasswordLogin = true
            probe("onboarding-password", OnboardingView(model: model), CGSize(width: 620, height: 560))
            model.setLanguage("fr")
            model.showPasswordLogin = false
            model.onboardingStep = 0
            probe("onboarding-0-fr", OnboardingView(model: model), CGSize(width: 620, height: 560))
            model.onboardingStep = 2
            probe("onboarding-2-fr", OnboardingView(model: model), CGSize(width: 620, height: 560))
            model.settingsSection = .overview
            probe("settings-overview-fr", SettingsView(model: model), CGSize(width: 960, height: 680))
            model.setLanguage("en")
            model.searchQuery = "lecture"
            model.searchResults = [SearchResult(docid: "s1", name: "lecture-01.mp4", isDir: false,
                                                size: 120_000_000, modified: Date(), parentPath: "gns://lib/Course")]
            model.searchHasMore = true
            probe("search-results", SearchView(model: model), CGSize(width: 620, height: 480))
            model.searchResults = []
            probe("search-empty", SearchView(model: model), CGSize(width: 620, height: 480))
            let share = ShareModel(identifier: "probe")
            share.loading = false
            share.name = "Course materials"
            share.isDir = true
            probe("share-form", ShareView(model: share), CGSize(width: 500, height: 440))
            share.expiryChoice = .custom
            share.limitVisits = true
            share.message = "访问次数应为正整数"
            share.messageIsError = true
            probe("share-form-full", ShareView(model: share), CGSize(width: 500, height: 440))
            share.createdLink = OwnedShareLink(id: "a", title: "Course materials", url: "https://example.invalid/link/a",
                                               isDir: true, password: "ABCD", limitedTimes: 10)
            probe("share-result", ShareView(model: share), CGSize(width: 500, height: 440))
            let revisions = RevisionsModel(identifier: "probe")
            revisions.loading = false
            revisions.name = "lecture.pdf"
            probe("versions-empty", VersionsView(model: revisions), CGSize(width: 620, height: 480))
            revisions.revisions = [FileRevision(rev: "abcdef1234567890", name: "lecture.pdf", size: 2_400_000,
                                                modified: Date(), editor: "user")]
            probe("versions-list", VersionsView(model: revisions), CGSize(width: 620, height: 480))
            let handlers = MenuHandlers(openFinder: {}, openSearch: {}, upload: {}, refreshFinder: {},
                                        openSettings: {}, openExtensions: {}, showLogin: {}, quit: {})
            probe("menu-popover", MenuContentView(model: model, handlers: handlers), CGSize(width: 320, height: 480))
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
