import Foundation
import AppKit
import Combine
import BHPanCore

@MainActor
final class AppModel: ObservableObject {
    @Published var session: UserSession?
    @Published var config: AppConfig
    @Published var localRootText: String
    @Published var libraries: [Library] = []
    @Published var enabledIds: Set<String> = []
    @Published var syncing = false
    @Published var paused = false
    @Published var statusText: String
    @Published var lastError: String?
    @Published var lastSync: Date?
    // Login form state lives on the model: this CLT ships no SwiftUI State macro plugin.
    @Published var loginAccount = ""
    @Published var loginPassword = ""
    @Published var loginBusy = false
    @Published var loginMessage: String?

    let paths: BHPanPaths
    private let sessionStore: SessionStore
    private let configStore: ConfigStore
    private let stateStore: SyncStateStore
    private var stateFile: SyncStateFile
    private var syncTask: Task<Void, Never>?
    private var client: BHPanClient?

    var onStatusChange: (() -> Void)?
    var onNeedsLogin: (() -> Void)?
    var onLoggedIn: (() -> Void)?

    init() {
        let paths = BHPanPaths.standard()
        let sessionStore = SessionStore(paths: paths)
        let configStore = ConfigStore(paths: paths)
        let stateStore = SyncStateStore(paths: paths)
        let config = configStore.load()
        let session = sessionStore.load()

        self.paths = paths
        self.sessionStore = sessionStore
        self.configStore = configStore
        self.stateStore = stateStore
        self.config = config
        self.localRootText = config.localRoot
        self.session = session
        self.stateFile = stateStore.load()
        self.enabledIds = Set(config.enabledLibraryIds)
        self.statusText = session == nil ? "未登录" : "准备同步"
    }

    func start() {
        if session != nil {
            Task { await bootstrapLoggedIn() }
        } else {
            onNeedsLogin?()
        }
    }

    private func updateStatus(_ text: String) {
        statusText = text
        onStatusChange?()
    }

    // MARK: - Auth

    func passwordLogin(account: String, password: String) async throws {
        let session = try await AuthFlow.passwordLogin(server: AuthFlow.defaultServer, account: account, password: password)
        try await adoptSession(session)
    }

    func submitPasswordLogin() async {
        let account = loginAccount.trimmingCharacters(in: .whitespaces)
        guard !account.isEmpty, !loginPassword.isEmpty, !loginBusy else { return }
        loginBusy = true
        loginMessage = nil
        defer { loginBusy = false }
        do {
            try await passwordLogin(account: account, password: loginPassword)
            loginPassword = ""
        } catch {
            loginMessage = error.localizedDescription
        }
    }

    func submitBrowserLogin() async {
        guard !loginBusy else { return }
        loginBusy = true
        loginMessage = nil
        defer { loginBusy = false }
        do {
            try await browserLogin()
        } catch {
            loginMessage = error.localizedDescription
        }
    }

    func browserLogin() async throws {
        let session = try await AuthFlow.browserLogin(server: AuthFlow.defaultServer) { url in
            NSWorkspace.shared.open(url)
        }
        try await adoptSession(session)
    }

    private func adoptSession(_ session: UserSession) async throws {
        var final = session
        if final.account.isEmpty {
            let probe = BHPanClient(session: final)
            if let library = try? await probe.libraries(.personal).first {
                final.account = library.name
            }
        }
        try sessionStore.save(final)
        self.session = final
        await bootstrapLoggedIn()
    }

    func logout() {
        syncTask?.cancel()
        syncTask = nil
        sessionStore.clear()
        session = nil
        client = nil
        libraries = []
        enabledIds = []
        config.enabledLibraryIds = []
        try? configStore.save(config)
        updateStatus("未登录")
        onNeedsLogin?()
    }

    func bootstrapLoggedIn() async {
        guard let session else {
            onNeedsLogin?()
            return
        }
        client = BHPanClient(session: session, store: sessionStore)
        await refreshLibraries()
        if config.enabledLibraryIds.isEmpty {
            let personal = libraries.filter { $0.category == .personal }.map(\.id)
            let initial = personal.isEmpty ? Array(libraries.prefix(1)).map(\.id) : personal
            config.enabledLibraryIds = initial
            enabledIds = Set(initial)
            try? configStore.save(config)
        }
        onLoggedIn?()
        updateStatus("准备同步")
        startSyncLoop()
    }

    func refreshLibraries() async {
        guard let client else { return }
        do {
            libraries = try await client.allLibraries()
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Config

    func setLibrary(_ library: Library, enabled: Bool) {
        if enabled {
            enabledIds.insert(library.id)
        } else {
            enabledIds.remove(library.id)
        }
        config.enabledLibraryIds = Array(enabledIds).sorted()
        try? configStore.save(config)
        triggerSync()
    }

    func setLocalRoot(_ path: String) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        config.localRoot = trimmed.isEmpty ? AppConfig.defaultLocalRoot : trimmed
        localRootText = config.localRoot
        try? configStore.save(config)
        triggerSync()
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL(fileURLWithPath: config.expandedLocalRoot)
        if panel.runModal() == .OK, let url = panel.url {
            config.localRoot = url.path
            localRootText = url.path
            try? configStore.save(config)
            triggerSync()
        }
    }

    func openSyncFolder() {
        let url = URL(fileURLWithPath: config.expandedLocalRoot)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        NSWorkspace.shared.open(url)
    }

    // MARK: - Sync

    func startSyncLoop() {
        syncTask?.cancel()
        paused = false
        syncTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.runSyncCycle()
                let interval = max(self.config.syncIntervalSeconds, 10)
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            }
        }
    }

    func triggerSync() {
        Task { [weak self] in
            await self?.runSyncCycle()
        }
    }

    func togglePause() {
        paused.toggle()
        if paused {
            syncTask?.cancel()
            syncTask = nil
            updateStatus("已暂停")
        } else {
            startSyncLoop()
        }
    }

    func runSyncCycle() async {
        guard let client, !syncing, !paused else { return }
        let targets = libraries.filter { enabledIds.contains($0.id) }
        guard !targets.isEmpty else {
            updateStatus("未选择文档库")
            return
        }
        syncing = true
        updateStatus("同步中…")
        defer {
            syncing = false
            onStatusChange?()
        }
        let engine = SyncEngine()
        var cycleErrors: [String] = []
        for library in targets {
            let localDir = URL(fileURLWithPath: config.expandedLocalRoot)
                .appendingPathComponent(library.category.folderName, isDirectory: true)
                .appendingPathComponent(PathRules.sanitizeComponent(library.name), isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: localDir, withIntermediateDirectories: true)
                var libraryState = stateFile.libraries[library.id] ?? LibrarySyncState(libraryId: library.id)
                libraryState.localPath = localDir.path
                let fs = RealFileSystem(root: localDir, tempDirectory: paths.tempDir)
                let report = await engine.sync(rootDocid: library.id, localDir: localDir, state: &libraryState, api: client, fs: fs) { [weak self] progress in
                    guard progress.phase == .transferring else { return }
                    let text = "同步中 \(progress.done)/\(progress.total)"
                    Task { @MainActor [weak self] in
                        self?.updateStatus(text)
                    }
                }
                stateFile.libraries[library.id] = libraryState
                try stateStore.save(stateFile)
                cycleErrors += report.errors
            } catch {
                cycleErrors.append("\(library.name): \(error.localizedDescription)")
            }
        }
        lastSync = Date()
        if cycleErrors.isEmpty {
            lastError = nil
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            updateStatus("已同步 \(formatter.string(from: Date()))")
        } else {
            lastError = cycleErrors.first
            updateStatus("同步出错: \(cycleErrors.count)")
        }
    }
}
