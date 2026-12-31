import AppKit
import SwiftUI
import UserNotifications
import BHPanCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    let model = AppModel()
    private var statusItem: NSStatusItem!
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
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        model.onNeedsLogin = { [weak self] in self?.showOnboarding() }
        model.onLoggedIn = { [weak self] in self?.refreshStatusItem() }
        model.onOnboardingFinished = { [weak self] in self?.closeOnboarding() }
        model.onStatusChange = { [weak self] in self?.refreshStatusItem() }
        model.onVersionsRequested = { [weak self] identifier in self?.showVersions(identifier) }
        model.onShareRequested = { [weak self] identifier in self?.showShare(identifier) }
        model.start()
        refreshStatusItem()

    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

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

    private func refreshStatusItem() {
        let symbol: String
        if model.syncing {
            symbol = "arrow.triangle.2.circlepath"
        } else if !model.activity.active.isEmpty {
            let downloads = model.activity.active.filter { $0.kind == .download }.count
            let uploads = model.activity.active.count - downloads
            if uploads == 0 {
                symbol = "arrow.down.circle"
            } else if downloads == 0 {
                symbol = "arrow.up.circle"
            } else {
                symbol = "arrow.up.arrow.down.circle"
            }
        } else if let flash = model.flashTransfer {
            symbol = flash.ok == true ? "checkmark.circle" : "exclamationmark.icloud"
        } else if model.session == nil {
            symbol = "cloud"
        } else if model.sessionExpired {
            symbol = "exclamationmark.icloud"
        } else if !model.domainEnabled {
            symbol = "exclamationmark.icloud"
        } else if model.lastError != nil {
            symbol = "exclamationmark.icloud"
        } else {
            symbol = "icloud.fill"
        }
        statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "bhpan")
        statusItem.button?.image?.isTemplate = true
        var tooltip = "bhpan — \(model.statusText)"
        if !model.activity.active.isEmpty {
            tooltip += " · " + L10n.t("\(model.activity.active.count) 项传输", "\(model.activity.active.count) transfers")
        } else if let flash = model.flashTransfer {
            let noun = flash.kind == .download ? L10n.t("下载", "Download") : L10n.t("上传", "Upload")
            let state = flash.ok == true
                ? L10n.t("\(noun)完成", "\(noun) complete")
                : L10n.t("\(noun)失败", "\(noun) failed")
            tooltip += " · \(state) \(flash.name)"
        }
        statusItem.button?.toolTip = tooltip
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status = NSMenuItem(title: model.statusText, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        if let quota = model.quota, quota.allocated > 0 {
            let used = Fmt.bytes(quota.used)
            let total = Fmt.bytes(quota.allocated)
            let text = L10n.t("云盘已用 \(used) / \(total)（\(Fmt.percent(quota.fraction))）",
                              "Drive: \(used) of \(total) used (\(Fmt.percent(quota.fraction)))")
            let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        if !model.activity.active.isEmpty {
            let downloads = model.activity.active.filter { $0.kind == .download }.count
            let uploads = model.activity.active.count - downloads
            let text = L10n.t("正在传输：\(downloads) 下载 · \(uploads) 上传",
                              "Transferring: \(downloads) down · \(uploads) up")
            let item = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
            for record in model.activity.active.prefix(4) {
                let detail: String
                if let done = record.bytesDone, record.size > 0 {
                    detail = Fmt.percent(min(1, Double(done) / Double(record.size)))
                } else if record.size > 0 {
                    detail = Fmt.bytes(record.size)
                } else {
                    detail = ""
                }
                let title = detail.isEmpty ? "  \(record.name)" : "  \(record.name) — \(detail)"
                let entry = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                entry.isEnabled = false
                entry.image = NSImage(systemSymbolName: record.kind == .download ? "arrow.down.circle" : "arrow.up.circle",
                                      accessibilityDescription: nil)
                menu.addItem(entry)
            }
            if model.activity.active.count > 4 {
                let more = NSMenuItem(title: L10n.t("  …以及其他 \(model.activity.active.count - 4) 项",
                                                    "  …and \(model.activity.active.count - 4) more"),
                                      action: nil, keyEquivalent: "")
                more.isEnabled = false
                menu.addItem(more)
            }
        } else if let recent = model.activity.recent.first {
            let cancelled = recent.cancelled == true
            let ok = recent.ok == true
            let noun = recent.kind == .download ? L10n.t("下载", "Download") : L10n.t("上传", "Upload")
            let state = cancelled
                ? L10n.t("已取消", "Cancelled")
                : (ok ? L10n.t("\(noun)完成", "\(noun) complete") : L10n.t("\(noun)失败", "\(noun) failed"))
            let stamp = Fmt.clock(recent.endedDate ?? recent.startedDate)
            let entry = NSMenuItem(title: "\(state)：\(recent.name) · \(stamp)", action: nil, keyEquivalent: "")
            entry.isEnabled = false
            let symbol = cancelled ? "slash.circle" : (ok ? "checkmark.circle" : "xmark.circle")
            entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(entry)
        } else if model.session != nil && !model.sessionExpired && model.domainEnabled {
            let entry = NSMenuItem(title: L10n.t("已是最新 · 检查于 \(Fmt.clock(model.lastCheckedAt))",
                                                 "Up to date · checked \(Fmt.clock(model.lastCheckedAt))"),
                                   action: nil, keyEquivalent: "")
            entry.isEnabled = false
            entry.image = NSImage(systemSymbolName: "checkmark.circle", accessibilityDescription: nil)
            menu.addItem(entry)
        }
        if !model.favorites.isEmpty {
            menu.addItem(.separator())
            for (index, favorite) in model.favorites.enumerated() {
                let entry = item(favorite.name, #selector(favoriteClicked(_:)))
                entry.tag = index
                entry.image = NSImage(systemSymbolName: favorite.isDir ? "folder" : "doc", accessibilityDescription: nil)
                menu.addItem(entry)
            }
        }
        if !model.pins.isEmpty {
            menu.addItem(.separator())
            let header = NSMenuItem(title: L10n.t("离线", "Offline"), action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for (index, pin) in model.pins.enumerated() {
                let entry = item(pin.name, #selector(pinClicked(_:)))
                entry.tag = index
                entry.image = NSImage(systemSymbolName: pin.isDir ? "folder.fill" : "doc.fill", accessibilityDescription: nil)
                menu.addItem(entry)
            }
        }
        menu.addItem(.separator())
        if model.session == nil || model.sessionExpired {
            let title = model.sessionExpired ? L10n.t("重新登录…", "Sign In Again…") : L10n.t("登录…", "Sign in…")
            menu.addItem(item(title, #selector(showLogin), symbol: "person.crop.circle"))
            menu.addItem(.separator())
        }
        if model.session != nil {
            menu.addItem(item(L10n.t("在 Finder 中打开", "Open in Finder"), #selector(openFinder), symbol: "folder"))
            menu.addItem(item(L10n.t("搜索…", "Search…"), #selector(showSearch), symbol: "magnifyingglass"))
            menu.addItem(item(L10n.t("上传文件或文件夹…", "Upload Files or Folder…"), #selector(uploadFiles), symbol: "arrow.up.circle"))
            menu.addItem(item(L10n.t("刷新 Finder", "Refresh Finder"), #selector(refreshFinder), symbol: "arrow.clockwise"))
            if !model.domainEnabled {
                menu.addItem(item(L10n.t("在系统设置中启用…", "Enable in System Settings…"),
                                  #selector(openExtensionsSettings), symbol: "gearshape"))
            }
            menu.addItem(.separator())
            let settings = item(L10n.t("设置…", "Settings…"), #selector(showSettings), symbol: "gearshape")
            settings.keyEquivalent = ","
            menu.addItem(settings)
            menu.addItem(.separator())
        }
        let quit = item(L10n.t("退出 bhpan", "Quit bhpan"), #selector(quitApp), symbol: "power")
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func item(_ title: String, _ action: Selector, symbol: String? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        if let symbol {
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        return item
    }

    @objc private func openFinder() {
        model.openFinderLocation()
    }

    @objc private func refreshFinder() {
        model.signalFinderRefresh()
    }

    @objc private func openExtensionsSettings() {
        model.openExtensionsSettings()
    }

    @objc private func favoriteClicked(_ sender: NSMenuItem) {
        guard sender.tag >= 0, sender.tag < model.favorites.count else { return }
        model.revealFavorite(model.favorites[sender.tag])
    }

    @objc private func pinClicked(_ sender: NSMenuItem) {
        guard sender.tag >= 0, sender.tag < model.pins.count else { return }
        model.revealPin(model.pins[sender.tag])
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

    @objc private func showSearch() {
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
        model.onboardingStep = 1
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
                                    size: NSSize(width: 620, height: 540),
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
