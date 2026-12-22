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
    @Published var domainEnabled = false
    @Published var quota: QuotaInfo?
    @Published var activity = ActivityState()
    @Published var cacheStats: CacheStats?
    @Published var diskFree: Int64?
    @Published var diskTotal: Int64?
    @Published var onboardingStep = 0
    @Published var showPasswordLogin = false
    // Login form state lives on the model: this CLT ships no SwiftUI State macro plugin.
    @Published var loginAccount = ""
    @Published var loginPassword = ""
    @Published var loginBusy = false
    @Published var loginMessage: String?

    let paths: BHPanPaths
    private let sessionStore: SessionStore
    private let configStore: ConfigStore
    private let stateStore: SyncStateStore
    private let activityStore: ActivityStore
    private var stateFile: SyncStateFile
    private var syncTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var cacheScanRunning = false
    private var enabledProbeRunning = false
    private var client: BHPanClient?

    var onStatusChange: (() -> Void)?
    var onNeedsLogin: (() -> Void)?
    var onLoggedIn: (() -> Void)?
    var onOnboardingFinished: (() -> Void)?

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
        self.activityStore = ActivityStore(paths: paths)
        self.config = config
        self.localRootText = config.localRoot
        self.session = session
        self.stateFile = stateStore.load()
        self.enabledIds = Set(config.enabledLibraryIds)
        L10n.apply(config.language)
        self.domainEnabled = FinderLocation.isEnabled()
        self.statusText = session == nil ? L10n.t("未登录", "Signed out") : L10n.t("准备就绪", "Ready")
    }

    func start() {
        startMonitoring()
        if session != nil {
            Task { await bootstrapLoggedIn() }
        } else {
            onboardingStep = 0
            onNeedsLogin?()
        }
    }

    private func updateStatus(_ text: String) {
        statusText = text
        onStatusChange?()
    }

    // MARK: - Live monitoring (location toggle, transfers, quota, cache)

    func startMonitoring() {
        monitorTask?.cancel()
        monitorTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                guard let self else { return }
                await self.monitorTick(tick: tick)
                tick += 1
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }

    private func monitorTick(tick: Int) async {
        if tick % 3 == 0 {
            await refreshEnabledState()
        } else {
            let plistEnabled = FinderLocation.isEnabled()
            if plistEnabled != domainEnabled {
                domainEnabled = plistEnabled
                updateStatus(statusLine())
                onStatusChange?()
            }
        }
        let snapshot = activityStore.snapshot()
        if snapshot != activity {
            activity = snapshot
        }
        if tick % 15 == 0 { await refreshQuota() }
        if tick % 30 == 5 { await refreshCacheStats() }
        if tick % 30 == 10 { refreshDiskSpace() }
    }

    func refreshQuota() async {
        guard let session else {
            quota = nil
            return
        }
        if client == nil {
            client = BHPanClient(session: session, store: sessionStore)
        }
        if let fresh = try? await client?.quota() {
            quota = fresh
        }
    }

    func refreshCacheStats() async {
        guard !cacheScanRunning else { return }
        cacheScanRunning = true
        defer { cacheScanRunning = false }
        let root = await FinderLocation.rootURL()
        let index = MetadataIndex(fileURL: paths.metadataFile)
        let stats = await CacheAnalyzer.analyze(index: index, locationRoot: root, metadataFile: paths.metadataFile)
        cacheStats = stats
    }

    func refreshDiskSpace() {
        guard let values = try? URL(fileURLWithPath: realHome()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]) else { return }
        diskFree = values.volumeAvailableCapacityForImportantUsage
        diskTotal = Int64(values.volumeTotalCapacity ?? 0)
    }

    var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev"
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
        if onboardingStep == 1 { onboardingStep = 2 }
    }

    func logout() {
        syncTask?.cancel()
        syncTask = nil
        let oldSession = session
        sessionStore.clear()
        session = nil
        client = nil
        libraries = []
        enabledIds = []
        quota = nil
        cacheStats = nil
        activity = ActivityState()
        config.enabledLibraryIds = []
        try? configStore.save(config)
        if oldSession != nil {
            Task { await FinderLocation.remove(); await MainActor.run { self.refreshDomainStatus() } }
        }
        updateStatus(L10n.t("未登录", "Signed out"))
        onboardingStep = 0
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
        do {
            _ = try await FinderLocation.addIfNeeded()
        } catch {
            lastError = error.localizedDescription
        }
        FinderLocation.signalChange()
        refreshDomainStatus()
        onLoggedIn?()
        updateStatus(statusLine())
        Task {
            await refreshQuota()
            await refreshCacheStats()
            refreshDiskSpace()
        }
        if config.mirrorEnabled { startSyncLoop() }
    }

    func refreshLibraries() async {
        guard let client else { return }
        do {
            libraries = try await client.allLibraries()
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Finder location

    func refreshDomainStatus() {
        let plistEnabled = FinderLocation.isEnabled()
        if plistEnabled != domainEnabled {
            domainEnabled = plistEnabled
            updateStatus(statusLine())
            onStatusChange?()
        }
        Task { await refreshEnabledState() }
    }

    /// Authoritative check via FileProvider (the plist can lag or disagree with the live
    /// System Settings switch). Falls back to the plist when the probe is inconclusive.
    private func refreshEnabledState() async {
        guard !enabledProbeRunning else { return }
        enabledProbeRunning = true
        defer { enabledProbeRunning = false }
        let probed = await FinderLocation.probeEnabled()
        let enabled = probed ?? FinderLocation.isEnabled()
        if enabled != domainEnabled {
            domainEnabled = enabled
            updateStatus(statusLine())
            onStatusChange?()
        }
    }

    private func statusLine() -> String {
        if session == nil { return L10n.t("未登录", "Signed out") }
        if !domainEnabled { return L10n.t("在系统设置中启用", "Enable in System Settings") }
        return L10n.t("Finder 中可用", "Available in Finder")
    }

    func openFinderLocation() {
        Task {
            if let url = await FinderLocation.rootURL() {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func openExtensionsSettings() {
        FinderLocation.openExtensionsSettings()
    }

    func signalFinderRefresh() {
        FinderLocation.signalChange()
        updateStatus(L10n.t("已刷新", "Refreshed"))
    }

    func finishLibrariesStep() {
        onboardingStep = 3
        FinderLocation.signalChange()
        refreshDomainStatus()
        Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            refreshDomainStatus()
        }
    }

    func finishOnboarding() {
        refreshDomainStatus()
        onboardingStep = 0
        onOnboardingFinished?()
    }

    // MARK: - Config

    func isEnabled(_ library: Library) -> Bool {
        enabledIds.contains(library.id)
    }

    func setLibrary(_ library: Library, enabled: Bool) {
        if enabled {
            enabledIds.insert(library.id)
        } else {
            enabledIds.remove(library.id)
        }
        config.enabledLibraryIds = Array(enabledIds).sorted()
        try? configStore.save(config)
        FinderLocation.signalChange()
    }

    func setLanguage(_ raw: String) {
        config.language = raw
        L10n.apply(raw)
        try? configStore.save(config)
        objectWillChange.send()
        updateStatus(statusLine())
        onStatusChange?()
    }

    func setMirrorEnabled(_ enabled: Bool) {
        config.mirrorEnabled = enabled
        try? configStore.save(config)
        if enabled {
            startSyncLoop()
        } else {
            syncTask?.cancel()
            syncTask = nil
            syncing = false
            updateStatus(statusLine())
        }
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

    // MARK: - Mirror sync (optional, off by default)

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
        guard config.mirrorEnabled else { return }
        Task { [weak self] in
            await self?.runSyncCycle()
        }
    }

    func togglePause() {
        paused.toggle()
        if paused {
            syncTask?.cancel()
            syncTask = nil
            updateStatus(L10n.t("已暂停", "Paused"))
        } else {
            startSyncLoop()
        }
    }

    func runSyncCycle() async {
        guard config.mirrorEnabled, let client, !syncing, !paused else { return }
        let targets = libraries.filter { enabledIds.contains($0.id) }
        guard !targets.isEmpty else {
            updateStatus(L10n.t("未选择文档库", "No libraries selected"))
            return
        }
        syncing = true
        updateStatus(L10n.t("同步中…", "Syncing…"))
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
                    let text = "\(L10n.t("同步中", "Syncing")) \(progress.done)/\(progress.total)"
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
            updateStatus(L10n.t("已同步 \(formatter.string(from: Date()))", "Synced \(formatter.string(from: Date()))"))
        } else {
            lastError = cycleErrors.first
            updateStatus(L10n.t("同步出错: \(cycleErrors.count)", "Sync errors: \(cycleErrors.count)"))
        }
    }
}
