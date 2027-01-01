import AppKit
import SwiftUI
import UserNotifications
import BHPanCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate, NSPopoverDelegate {
    let model = AppModel()
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var lastPopoverHeight: CGFloat = 220
    private let hotkey = GlobalHotkey()
    private var onboardingWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var searchWindow: NSWindow?
    private var versionsWindow: NSWindow?
    private var shareWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.makeMainMenu()
        UNUserNotificationCenter.current().delegate = self
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "cloud", accessibilityDescription: "bhpan")
        statusItem.button?.image?.isTemplate = true
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked(_:))
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        model.onNeedsLogin = { [weak self] in self?.showOnboarding() }
        model.onLoggedIn = { [weak self] in self?.refreshStatusItem() }
        model.onOnboardingFinished = { [weak self] in self?.closeOnboarding() }
        model.onStatusChange = { [weak self] in self?.refreshStatusItem() }
        model.onVersionsRequested = { [weak self] identifier in self?.showVersions(identifier) }
        model.onShareRequested = { [weak self] identifier in self?.showShare(identifier) }
        model.onHotkeyConfigChanged = { [weak self] in self?.registerHotkey() }
        registerHotkey()
        model.start()
        refreshStatusItem()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) {
        hotkey.unregister()
    }

    /// The app runs as an accessory (menu-bar only), so AppKit installs no main menu —
    /// without an Edit menu the ⌘C/⌘V/⌘X/⌘A/⌘Z key equivalents never reach SwiftUI text fields.
    static func makeMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L10n.t("隐藏 bhpan", "Hide bhpan"),
                        action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: L10n.t("退出 bhpan", "Quit bhpan"),
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: L10n.t("编辑", "Edit"))
        editMenu.addItem(withTitle: L10n.t("撤销", "Undo"), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: L10n.t("重做", "Redo"), action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: L10n.t("剪切", "Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L10n.t("复制", "Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L10n.t("粘贴", "Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L10n.t("全选", "Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        return mainMenu
    }

    // MARK: - Status item, popover and hotkey

    private func registerHotkey() {
        hotkey.register(preset: model.config.hotkey) { [weak self] in
            guard let self else { return }
            if self.popover.isShown {
                self.popover.performClose(nil)
            } else {
                self.showPopover()
            }
        }
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        if popover.contentViewController == nil {
            popover.behavior = .transient
            popover.animates = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            popover.delegate = self
            popover.contentSize = NSSize(width: 320, height: lastPopoverHeight)
            let root = MenuContentView(model: model, handlers: makeHandlers()) { [weak self] height in
                guard let self else { return }
                let clamped = max(160, min(height, 600))
                self.lastPopoverHeight = clamped
                if abs(self.popover.contentSize.height - clamped) > 0.5 {
                    self.popover.contentSize = NSSize(width: 320, height: clamped)
                }
            }
            let controller = NSHostingController(rootView: root)
            controller.sizingOptions = []
            popover.contentViewController = controller
        }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
    }

    func popoverDidClose(_ notification: Notification) {
        popover.contentViewController = nil
    }

    private func makeHandlers() -> MenuHandlers {
        MenuHandlers(
            openFinder: { [weak self] in
                self?.popover.performClose(nil)
                self?.model.openFinderLocation()
            },
            openSearch: { [weak self] in
                self?.popover.performClose(nil)
                self?.showSearch()
            },
            upload: { [weak self] in
                self?.popover.performClose(nil)
                self?.model.chooseAndUpload()
            },
            refreshFinder: { [weak self] in
                self?.model.refreshEverythingNowTask()
            },
            openSettings: { [weak self] in
                self?.popover.performClose(nil)
                self?.showSettings()
            },
            openExtensions: { [weak self] in
                self?.popover.performClose(nil)
                self?.model.openExtensionsSettings()
            },
            showLogin: { [weak self] in
                self?.popover.performClose(nil)
                self?.showLogin()
            },
            quit: { NSApp.terminate(nil) }
        )
    }

    private func refreshStatusItem() {
        let active = model.activity.active
        var symbol: String
        var progress: Double?
        if model.syncing {
            symbol = "arrow.triangle.2.circlepath"
        } else if !active.isEmpty {
            let downloads = active.filter { $0.kind == .download }.count
            let uploads = active.count - downloads
            if uploads == 0 {
                symbol = "arrow.down.circle"
            } else if downloads == 0 {
                symbol = "arrow.up.circle"
            } else {
                symbol = "arrow.up.arrow.down.circle"
            }
            let sized = active.filter { $0.size > 0 && $0.bytesDone != nil }
            if !sized.isEmpty {
                let done = sized.reduce(Int64(0)) { $0 + min($1.bytesDone ?? 0, $1.size) }
                let total = sized.reduce(Int64(0)) { $0 + $1.size }
                if total > 0 { progress = Double(done) / Double(total) }
            }
        } else if let flash = model.flashTransfer {
            symbol = flash.ok == true ? "checkmark.circle" : "exclamationmark.icloud"
        } else if model.session == nil {
            symbol = "cloud"
        } else if model.sessionExpired || !model.domainEnabled || model.lastError != nil {
            symbol = "exclamationmark.icloud"
        } else {
            symbol = "icloud.fill"
        }
        statusItem.button?.image = statusImage(symbol: symbol, progress: progress)
        statusItem.button?.image?.isTemplate = true
        var tooltip = "bhpan — \(model.statusText)"
        if !active.isEmpty {
            tooltip += " · " + L10n.t("\(active.count) 项传输", "\(active.count) transfers", "\(active.count) transferts")
            if let progress { tooltip += " · \(Fmt.percent(progress))" }
        } else if let flash = model.flashTransfer {
            let noun = flash.kind == .download
                ? L10n.t("下载", "Download", "Téléchargement")
                : L10n.t("上传", "Upload", "Envoi")
            let state = flash.ok == true
                ? L10n.t("\(noun)完成", "\(noun) complete", "\(noun) terminé")
                : L10n.t("\(noun)失败", "\(noun) failed", "\(noun) échoué")
            tooltip += " · \(state) \(flash.name)"
        }
        statusItem.button?.toolTip = tooltip
    }

    /// Template-drawn status icon: the SF Symbol, optionally wrapped in a progress ring.
    private func statusImage(symbol: String, progress: Double?) -> NSImage? {
        guard let progress else {
            return NSImage(systemSymbolName: symbol, accessibilityDescription: "bhpan")
        }
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let radius: CGFloat = 7.4
            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = 1.6
            NSColor.black.withAlphaComponent(0.25).setStroke()
            track.stroke()

            let fraction = CGFloat(max(0.03, min(progress, 1)))
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: 90,
                          endAngle: 90 - 360 * fraction, clockwise: true)
            arc.lineWidth = 1.8
            arc.lineCapStyle = .round
            NSColor.black.setStroke()
            arc.stroke()

            if let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
                let config = NSImage.SymbolConfiguration(pointSize: 7, weight: .semibold)
                let small = glyph.withSymbolConfiguration(config) ?? glyph
                let glyphSize = NSSize(width: 10, height: 10)
                small.draw(in: NSRect(x: rect.midX - glyphSize.width / 2,
                                      y: rect.midY - glyphSize.height / 2,
                                      width: glyphSize.width, height: glyphSize.height))
            }
            return true
        }
        return image
    }

    // MARK: - Windows

    @objc private func openFinder() {
        model.openFinderLocation()
    }

    @objc private func refreshFinder() {
        model.signalFinderRefresh()
    }

    @objc private func openExtensionsSettings() {
        model.openExtensionsSettings()
    }

    @objc private func uploadFiles() {
        model.chooseAndUpload()
    }

    /// One chrome for every window: transparent titlebar over the glass backdrop,
    /// full-size content, draggable background, centered on first show.
    private func makeWindow(title: String, size: NSSize, minSize: NSSize? = nil, resizable: Bool = true) -> NSWindow {
        var style: NSWindow.StyleMask = [.titled, .closable, .fullSizeContentView]
        if resizable { style.insert(.resizable) }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: style,
                              backing: .buffered,
                              defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = true
        window.backgroundColor = .windowBackgroundColor
        window.minSize = minSize ?? size
        window.center()
        return window
    }

    private func showSearch() {
        if searchWindow == nil {
            let window = makeWindow(title: L10n.t("搜索", "Search"),
                                    size: NSSize(width: 620, height: 480),
                                    minSize: NSSize(width: 540, height: 380))
            window.contentView = NSHostingView(rootView: SearchView(model: model))
            searchWindow = window
        }
        searchWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showVersions(_ identifier: String) {
        let model = RevisionsModel(identifier: identifier)
        if versionsWindow == nil {
            let window = makeWindow(title: L10n.t("版本历史", "Version History"),
                                    size: NSSize(width: 620, height: 480),
                                    minSize: NSSize(width: 540, height: 380))
            versionsWindow = window
        }
        versionsWindow?.title = L10n.t("版本历史", "Version History")
        versionsWindow?.contentView = NSHostingView(rootView: VersionsView(model: model))
        versionsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showShare(_ identifier: String) {
        let shareModel = ShareModel(identifier: identifier)
        shareModel.onClose = { [weak self] in self?.shareWindow?.close() }
        shareModel.onCreated = { [weak self] _ in
            guard let self else { return }
            Task { await self.model.refreshOwnLinks() }
        }
        if shareWindow == nil {
            let window = makeWindow(title: L10n.t("分享", "Share"),
                                    size: NSSize(width: 500, height: 440),
                                    resizable: false)
            shareWindow = window
        }
        shareWindow?.title = L10n.t("分享", "Share")
        shareWindow?.contentView = NSHostingView(rootView: ShareView(model: shareModel))
        shareWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    @objc private func showLogin() {
        model.setOnboardingStep(1)
        showOnboarding()
    }

    @objc private func showSettings() {
        guard model.session != nil else {
            showLogin()
            return
        }
        if settingsWindow == nil {
            let window = makeWindow(title: "bhpan",
                                    size: NSSize(width: 960, height: 680),
                                    minSize: NSSize(width: 900, height: 620))
            window.contentView = NSHostingView(rootView: SettingsView(model: model))
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showOnboarding() {
        if onboardingWindow == nil {
            let window = makeWindow(title: "bhpan",
                                    size: NSSize(width: 620, height: 560),
                                    resizable: false)
            window.contentView = NSHostingView(rootView: OnboardingView(model: model))
            onboardingWindow = window
        }
        onboardingWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func closeOnboarding() {
        onboardingWindow?.close()
    }
}
