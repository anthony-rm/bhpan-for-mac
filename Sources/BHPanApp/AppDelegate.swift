import AppKit
import SwiftUI
import BHPanCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model = AppModel()
    private var statusItem: NSStatusItem!
    private var onboardingWindow: NSWindow?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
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
        model.start()
        refreshStatusItem()
        // Dev hook for screenshots: BHPAN_OPEN_SETTINGS=1 jumps straight to settings (logged in) or step 3.
        if ProcessInfo.processInfo.environment["BHPAN_OPEN_SETTINGS"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                guard let self else { return }
                if self.model.session != nil {
                    self.showSettings()
                } else {
                    self.model.onboardingStep = 3
                    self.showOnboarding()
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func refreshStatusItem() {
        let symbol: String
        if model.syncing {
            symbol = "arrow.triangle.2.circlepath"
        } else if model.session == nil {
            symbol = "cloud"
        } else if !model.domainEnabled {
            symbol = "exclamationmark.icloud"
        } else if model.lastError != nil {
            symbol = "exclamationmark.icloud"
        } else {
            symbol = "icloud.fill"
        }
        statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "bhpan")
        statusItem.button?.image?.isTemplate = true
        statusItem.button?.toolTip = "bhpan — \(model.statusText)"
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
        }
        menu.addItem(.separator())
        if model.session == nil {
            menu.addItem(item(L10n.t("登录…", "Sign in…"), #selector(showLogin)))
            menu.addItem(.separator())
        } else {
            menu.addItem(item(L10n.t("在 Finder 中打开", "Open in Finder"), #selector(openFinder)))
            menu.addItem(item(L10n.t("刷新 Finder", "Refresh Finder"), #selector(refreshFinder)))
            if !model.domainEnabled {
                menu.addItem(item(L10n.t("在系统设置中启用…", "Enable in System Settings…"), #selector(openExtensionsSettings)))
            }
            menu.addItem(.separator())
            menu.addItem(item(L10n.t("设置…", "Settings…"), #selector(showSettings)))
            menu.addItem(.separator())
        }
        let quit = item(L10n.t("退出 bhpan", "Quit bhpan"), #selector(quitApp))
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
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
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 580),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = "bhpan"
            window.isReleasedWhenClosed = false
            window.minSize = NSSize(width: 640, height: 500)
            window.center()
            window.contentView = NSHostingView(rootView: SettingsView(model: model))
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func showOnboarding() {
        if onboardingWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 480),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "bhpan"
            window.isReleasedWhenClosed = false
            window.center()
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
