import AppKit
import SwiftUI
import BHPanCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model = AppModel()
    private var statusItem: NSStatusItem!
    private var loginWindow: NSWindow?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "cloud", accessibilityDescription: "bhpan")
        statusItem.button?.image?.isTemplate = true
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        model.onNeedsLogin = { [weak self] in self?.showLogin() }
        model.onLoggedIn = { [weak self] in self?.closeLogin() }
        model.onStatusChange = { [weak self] in self?.refreshStatusItem() }
        model.start()
        refreshStatusItem()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func refreshStatusItem() {
        let symbol: String
        if model.syncing {
            symbol = "arrow.triangle.2.circlepath"
        } else if model.lastError != nil {
            symbol = "exclamationmark.icloud"
        } else if model.session == nil {
            symbol = "icloud.slash"
        } else {
            symbol = "cloud"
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
        menu.addItem(.separator())
        menu.addItem(item("打开同步文件夹", #selector(openFolder)))
        menu.addItem(item("立即同步", #selector(syncNow)))
        menu.addItem(item(model.paused ? "继续同步" : "暂停同步", #selector(togglePause)))
        menu.addItem(.separator())
        if model.session == nil {
            menu.addItem(item("登录…", #selector(showSettingsOrLogin)))
        } else {
            menu.addItem(item("设置…", #selector(showSettings)))
        }
        menu.addItem(.separator())
        let quit = item("退出 bhpan", #selector(NSApplication.terminate(_:)))
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openFolder() {
        model.openSyncFolder()
    }

    @objc private func syncNow() {
        guard model.session != nil else {
            showLogin()
            return
        }
        if model.paused { model.togglePause() }
        model.triggerSync()
    }

    @objc private func togglePause() {
        guard model.session != nil else { return }
        model.togglePause()
        refreshStatusItem()
    }

    @objc private func showSettingsOrLogin() {
        if model.session == nil { showLogin() } else { showSettings() }
    }

    @objc private func showLogin() {
        if loginWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 240),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "登录 bhpan"
            window.isReleasedWhenClosed = false
            window.center()
            window.contentView = NSHostingView(rootView: LoginView(model: model))
            loginWindow = window
        }
        loginWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func closeLogin() {
        loginWindow?.close()
    }

    @objc private func showSettings() {
        guard model.session != nil else {
            showLogin()
            return
        }
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 520),
                                  styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.title = "bhpan 设置"
            window.isReleasedWhenClosed = false
            window.center()
            window.contentView = NSHostingView(rootView: SettingsView(model: model))
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
