import Foundation
import AppKit
import Combine
import UserNotifications
import FileProvider
import BHPanCore

@MainActor
final class AppModel: ObservableObject {
    @Published var session: UserSession?
    @Published var config: AppConfig
    @Published var localRootText: String
    @Published var libraries: [Library] = []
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
    @Published var finderCheckRunning = false
    @Published var finderCheckMessage: String?
    @Published var finderBannerDismissed = false
    @Published var uploadTestResult: DiagnosticResult?
    @Published var shareLinks: [ShareLink] = []
    @Published var linkInput = ""
    @Published var linkPasswordInput = ""
    @Published var linkBusy = false
    @Published var linkMessage: String?
    @Published var linkMessageIsError = false
    @Published var copiedOwnLinkID: String?
    @Published var importBusyLinkID: String?
    @Published var ownedLinks: [OwnedShareLink] = []
    @Published var ownLinkPath = ""
    @Published var ownLinkTitle = ""
    @Published var ownLinkPassword = ""
    @Published var ownLinkExpires = ""
    @Published var ownLinkBusy = false
    @Published var ownLinkMessage: String?
    @Published var ownLinkMessageIsError = false
    @Published var revokingOwnLinkID: String?
    @Published var pendingRevokeOwnLink: OwnedShareLink?
    @Published var editingOwnLinkID: String?
    @Published var editOwnLinkTitle = ""
    @Published var editOwnLinkExpires = ""
    @Published var editOwnLinkPassword = ""
    @Published var editOwnLinkAllowPreview = true
    @Published var editOwnLinkAllowDownload = true
    @Published var editOwnLinkAllowUpload = false
    @Published var favorites: [FavoriteItem] = []
    @Published var pins: [PinRecord] = []
    @Published var offlineFiles: Int = 0
    @Published var offlineBytes: Int64 = 0
    @Published var searchQuery = ""
    @Published var searchResults: [SearchResult] = []
    @Published var searchBusy = false
    @Published var searchMessage: String?
    @Published var searchMessageIsError = false
    @Published var settingsSection: SettingsSection = .overview
    @Published var cacheClearMessage: String?
    @Published var cancellingTransferIDs: Set<String> = []
    @Published var sessionExpired = false
    @Published var sidebarCloudStorageVisible: Bool?
    @Published var conflictCopies: [FinderItemRecord] = []
    @Published var diagnosticsMessage: String?
    @Published var searchHasMore = false
    @Published var lastCheckedAt = Date()
    @Published var flashTransfer: TransferRecord?
    @Published var uploadQueue: [UploadQueueItem] = []
    @Published var uploadQueuePaused = false
    @Published var uploadDropTargeted = false
    @Published var transferHistoryFilter: TransferHistoryFilter = .all
    @Published var pendingConflictAction: PendingConflictAction?
    @Published var conflictBusyID: String?
    @Published var conflictMessage: String?
    @Published var diagnostics: [DiagnosticResult] = []
    @Published var runningDiagnostic: String?
    @Published var lastRefreshMessage: String?
    @Published var pendingClearQueue = false

    let paths: BHPanPaths
    private let sessionStore: SessionStore
    private let configStore: ConfigStore
    private let stateStore: SyncStateStore
    private let activityStore: ActivityStore
    private let shareLinkStore: ShareLinkStore
    private let ownedLinkStore: OwnedLinkStore
    private let favoriteStore: FavoriteStore
    private let pinStore: PinStore
    private let actionQueueStore: ActionQueueStore
    private let metadataIndex: MetadataIndex
    private let shareLinkClient = ShareLinkClient()
    private var notifiedTransfers: Set<String> = []
    private var stateFile: SyncStateFile
    private var syncTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var cacheScanRunning = false
    private var enabledProbeRunning = false
    private var probedEnabled: Bool?
    private var client: BHPanClient?
    private var expiryNotifiedFor: Int?
    private var sessionRefreshFailed = false
    private var flashTask: Task<Void, Never>?
    private var uploadQueueTask: Task<Void, Never>?
    private var loginTask: Task<Void, Never>?
    private var pauseFlags: [UUID: UploadPauseFlag] = [:]
    private var pausedQueueIDs: Set<UUID> = []
    private var cancelledQueueIDs: Set<UUID> = []
    private var pendingNotificationRecords: [TransferRecord] = []
    private var notificationFlushTask: Task<Void, Never>?
    private static let searchPageSize = 50

    var onStatusChange: (() -> Void)?
    var onNeedsLogin: (() -> Void)?
    var onLoggedIn: (() -> Void)?
    var onOnboardingFinished: (() -> Void)?
    var onVersionsRequested: ((String) -> Void)?
    var onShareRequested: ((String) -> Void)?
    var onHotkeyConfigChanged: (() -> Void)?
    var onQuickAction: (() -> Void)?

    init() {
        let paths = BHPanPaths.standard()
        let sessionStore = SessionStore(paths: paths)
        let configStore = ConfigStore(paths: paths)
        let stateStore = SyncStateStore(paths: paths)
        let shareLinkStore = ShareLinkStore(paths: paths)
        let config = configStore.load()
        let session = sessionStore.load()

        self.paths = paths
        self.sessionStore = sessionStore
        self.configStore = configStore
        self.stateStore = stateStore
        self.activityStore = ActivityStore(paths: paths)
        self.shareLinkStore = shareLinkStore
        self.ownedLinkStore = OwnedLinkStore(paths: paths)
        self.favoriteStore = FavoriteStore(paths: paths)
        self.pinStore = PinStore(paths: paths)
        self.actionQueueStore = ActionQueueStore(paths: paths)
        self.metadataIndex = MetadataIndex(fileURL: paths.metadataFile)
        self.config = config
        self.localRootText = config.localRoot
        self.session = session
        self.stateFile = stateStore.load()
        self.shareLinks = shareLinkStore.load()
        self.ownedLinks = ownedLinkStore.load()
        self.favorites = favoriteStore.load()
        self.pins = pinStore.load()
        self.notifiedTransfers = Set(ActivityStore(paths: paths).snapshot().recent.map(\.id))
        L10n.apply(config.language)
        let domainReady = FinderLocation.isEnabled()
        self.domainEnabled = domainReady
        self.sidebarCloudStorageVisible = FinderLocation.cloudStorageSidebarEnabled()
        self.sessionExpired = session?.needsSignIn() ?? false
        self.loginAccount = config.lastAccount ?? ""
        let storedStep = config.onboardingStep
        if session == nil {
            self.onboardingStep = storedStep == 1 ? 1 : 0
        } else if storedStep == 2 {
            self.onboardingStep = domainReady ? 3 : 2
        } else if storedStep == 1 {
            self.onboardingStep = 2
        } else {
            self.onboardingStep = storedStep
        }
        self.statusText = session == nil ? L10n.t("未登录", "Signed out") : L10n.t("准备就绪", "Ready")
    }

    func start() {
        startMonitoring()
        if session != nil {
            Task { await bootstrapLoggedIn() }
            if config.onboardingStep == 2 {
                onNeedsLogin?()
            }
        } else {
            onboardingStep = config.onboardingStep == 1 ? 1 : 0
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
            syncSessionFromStore()
        } else if probedEnabled == nil {
            // The plist can be stale; once the behavioural probe is conclusive it wins.
            applyEnabledState(FinderLocation.isEnabled())
        }
        let snapshot = activityStore.snapshot()
        if snapshot != activity {
            activity = snapshot
            notifyNewTransfers(snapshot.recent)
            onStatusChange?()
        }
        let activeIds = Set(snapshot.active.map(\.id))
        if !cancellingTransferIDs.isSubset(of: activeIds) {
            cancellingTransferIDs.formIntersection(activeIds)
        }
        drainPendingActions()
        if tick % 2 == 0 {
            refreshExtensionState()
        }
        if tick % 15 == 0 { await refreshQuota() }
        if tick % 30 == 5 { await refreshCacheStats() }
        if tick % 30 == 10 { refreshDiskSpace() }
        if tick % 5 == 0 {
            let visible = FinderLocation.cloudStorageSidebarEnabled()
            if visible != sidebarCloudStorageVisible { sidebarCloudStorageVisible = visible }
        }
        checkSessionExpiry()
    }

    /// AppModel's session snapshot is only a view of the shared file: the app's
    /// client, the Finder extension and the CLI all refresh the 1-hour access
    /// token and rotate the refresh token on disk.
    private func syncSessionFromStore() {
        guard let stored = sessionStore.load() else { return }
        guard stored.accessToken != session?.accessToken || stored.expiresAt != session?.expiresAt else { return }
        session = stored
        if stored.expiresAt > Date() {
            sessionRefreshFailed = false
            expiryNotifiedFor = nil
        }
        refreshSessionExpiryState()
    }

    private func refreshSessionExpiryState() {
        let expired = session.map { $0.needsSignIn() || sessionRefreshFailed } ?? false
        guard expired != sessionExpired else { return }
        sessionExpired = expired
        updateStatus(statusLine())
        onStatusChange?()
    }

    private func recordAPIError(_ error: Error) {
        if let api = error as? APIError, api.status == 401 {
            sessionRefreshFailed = true
            refreshSessionExpiryState()
        }
    }

    private func checkSessionExpiry() {
        guard let session else {
            expiryNotifiedFor = nil
            return
        }
        guard sessionExpired else {
            expiryNotifiedFor = nil
            return
        }
        let stamp = Int(session.expiresAt.timeIntervalSince1970)
        guard expiryNotifiedFor != stamp else { return }
        expiryNotifiedFor = stamp
        Self.postLocalNotification(
            id: "bhpan-session-expiry-\(stamp)",
            title: L10n.t("登录已过期", "Session expired"),
            body: L10n.t("打开 bhpan 重新登录以继续使用 Finder 位置。",
                         "Open bhpan and sign in again to keep the Finder location working."))
    }

    func refreshExtensionState() {
        let freshFavorites = favoriteStore.load()
        if freshFavorites != favorites { favorites = freshFavorites }
        let freshPins = pinStore.load()
        if freshPins != pins {
            pins = freshPins
            Task {
                await refreshOfflineStats()
                FinderLocation.signalChange(extra: await pinnedContainerIds())
            }
        }
        let freshLinks = ownedLinkStore.load()
        if freshLinks != ownedLinks { ownedLinks = freshLinks }
    }

    private func drainPendingActions() {
        let requests = actionQueueStore.drain()
        for request in requests {
            switch request.kind {
            case .open:
                if let url = URL(string: request.payload) { NSWorkspace.shared.open(url) }
            case .copy:
                copyText(request.payload)
            case .versions:
                onVersionsRequested?(request.payload)
            case .share:
                onShareRequested?(request.payload)
            }
        }
    }

    private func notifyNewTransfers(_ recent: [TransferRecord]) {
        var added = false
        for record in recent where !notifiedTransfers.contains(record.id) {
            notifiedTransfers.insert(record.id)
            guard record.endedAt != nil, record.cancelled != true else { continue }
            pendingNotificationRecords.append(record)
            added = true
        }
        guard added else { return }
        if let latest = pendingNotificationRecords.last {
            flash(latest)
        }
        scheduleNotificationFlush()
    }

    private func scheduleNotificationFlush() {
        guard notificationFlushTask == nil else { return }
        notificationFlushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled, let self else { return }
            self.notificationFlushTask = nil
            self.flushTransferNotifications()
        }
    }

    private func flushTransferNotifications() {
        let ended = pendingNotificationRecords
        pendingNotificationRecords.removeAll()
        guard !ended.isEmpty else { return }
        if config.completionSound {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }
        if ended.count >= 2 {
            postBatchNotification(ended)
            return
        }
        let record = ended[0]
        let duration = (record.endedAt ?? record.startedAt) - record.startedAt
        let long = duration >= 3 || record.size >= 4 * 1024 * 1024
        if record.ok != true || long {
            Self.postTransferNotification(record)
        }
    }

    private func flash(_ record: TransferRecord) {
        flashTransfer = record
        onStatusChange?()
        flashTask?.cancel()
        let token = record.id
        flashTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled, let self else { return }
            if self.flashTransfer?.id == token {
                self.flashTransfer = nil
                self.onStatusChange?()
            }
        }
    }

    private func postBatchNotification(_ ended: [TransferRecord]) {
        let failures = ended.filter { $0.ok != true }
        let totalBytes = ended.reduce(Int64(0)) { $0 + max($1.size, 0) }
        let longest = ended.map { ($0.endedAt ?? $0.startedAt) - $0.startedAt }.max() ?? 0
        guard !failures.isEmpty || totalBytes >= 4 * 1024 * 1024 || longest >= 3 else { return }
        let okCount = ended.count - failures.count
        let isDownload = ended.first?.kind == .download
        let title: String
        if failures.isEmpty {
            title = isDownload
                ? L10n.t("下载完成 \(ended.count) 项", "\(ended.count) downloads complete",
                         "\(ended.count) téléchargements terminés")
                : L10n.t("上传完成 \(ended.count) 项", "\(ended.count) uploads complete",
                         "\(ended.count) envois terminés")
        } else if isDownload {
            title = L10n.t("下载完成 \(okCount) 项，失败 \(failures.count) 项",
                           "\(okCount) downloads complete, \(failures.count) failed",
                           "\(okCount) téléchargements terminés, \(failures.count) échoués")
        } else {
            title = L10n.t("上传完成 \(okCount) 项，失败 \(failures.count) 项",
                           "\(okCount) uploads complete, \(failures.count) failed",
                           "\(okCount) envois terminés, \(failures.count) échoués")
        }
        var body = totalBytes > 0 ? Fmt.bytes(totalBytes) : ""
        if let first = failures.first {
            let detail = first.error ?? first.name
            body = body.isEmpty ? detail : body + " — " + detail
        }
        Self.postLocalNotification(id: "batch-\(ended.first?.id ?? UUID().uuidString)", title: title, body: body)
    }
    private static func postTransferNotification(_ record: TransferRecord) {
        let ok = record.ok == true
        let noun = record.kind == .download
            ? L10n.t("下载", "Download", "Téléchargement")
            : L10n.t("上传", "Upload", "Envoi")
        let title = ok
            ? L10n.t("\(noun)完成", "\(noun) complete", "\(noun) terminé")
            : L10n.t("\(noun)失败", "\(noun) failed", "\(noun) échoué")
        var body = record.name
        if ok {
            if record.size > 0 { body += " · \(Fmt.bytes(record.size))" }
        } else if let error = record.error, !error.isEmpty {
            body += " — \(error)"
        }
        postLocalNotification(id: record.id, title: title, body: body)
    }

    private static func postLocalNotification(id: String, title: String, body: String) {
        let center = UNUserNotificationCenter.current()
        let deliver: @Sendable () -> Void = {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        }
        center.getNotificationSettings { settings in
            switch settings.authorizationStatus {
            case .notDetermined:
                center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
                    if granted { deliver() }
                }
            case .authorized, .provisional:
                deliver()
            default:
                break
            }
        }
    }

    func refreshQuota() async {
        guard let session else {
            quota = nil
            return
        }
        if client == nil {
            client = BHPanClient(session: session, store: sessionStore)
        }
        do {
            if let fresh = try await client?.quota() {
                quota = fresh
                lastCheckedAt = Date()
            }
            syncSessionFromStore()
        } catch {
            recordAPIError(error)
        }
    }

    func refreshCacheStats() async {
        guard !cacheScanRunning else { return }
        cacheScanRunning = true
        defer { cacheScanRunning = false }
        let root = await FinderLocation.rootURL()
        await metadataIndex.reloadIfChanged()
        let stats = await CacheAnalyzer.analyze(index: metadataIndex, locationRoot: root, metadataFile: paths.metadataFile)
        cacheStats = stats
        await refreshOfflineStats()
    }

    func refreshOfflineStats() async {
        let pinsNow = pinStore.load()
        await metadataIndex.reloadIfChanged()
        let records = await metadataIndex.allRecords()
        var files = 0
        var bytes: Int64 = 0
        var conflicts: [FinderItemRecord] = []
        for record in records where record.kind == .file && !record.readOnly {
            if OfflinePolicy.covers(docid: record.docid, pins: pinsNow) {
                files += 1
                bytes += max(record.size, 0)
            }
            if record.name.contains("(conflict ") {
                conflicts.append(record)
            }
        }
        offlineFiles = files
        offlineBytes = bytes
        conflictCopies = conflicts.sorted { $0.modified > $1.modified }
    }

    private func pinnedContainerIds() async -> [String] {
        await metadataIndex.reloadIfChanged()
        var ids: [String] = []
        for pin in pinStore.load() {
            ids.append(pin.id)
            if let record = await metadataIndex.record(pin.id), !record.parentId.isEmpty {
                ids.append(record.parentId)
            }
        }
        return ids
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
        defer {
            loginBusy = false
            loginTask = nil
        }
        do {
            try await passwordLogin(account: account, password: loginPassword)
            loginPassword = ""
            config.lastAccount = account
            try? configStore.save(config)
        } catch is CancellationError {
            loginMessage = nil
        } catch {
            loginMessage = friendlyLoginError(error)
        }
    }

    func submitBrowserLogin() async {
        guard !loginBusy else { return }
        loginBusy = true
        loginMessage = nil
        defer {
            loginBusy = false
            loginTask = nil
        }
        do {
            try await browserLogin()
        } catch is CancellationError {
            loginMessage = nil
        } catch {
            loginMessage = friendlyLoginError(error)
        }
    }

    func startBrowserLogin() {
        guard !loginBusy else { return }
        loginTask?.cancel()
        loginTask = Task { [weak self] in await self?.submitBrowserLogin() }
    }

    func startPasswordLogin() {
        guard !loginBusy else { return }
        loginTask?.cancel()
        loginTask = Task { [weak self] in await self?.submitPasswordLogin() }
    }

    func cancelLogin() {
        loginTask?.cancel()
        loginTask = nil
        loginBusy = false
        loginMessage = nil
    }

    private func friendlyLoginError(_ error: Error) -> String {
        if let urlError = error as? URLError, urlError.code != .cancelled {
            return L10n.t("无法连接网络，请检查网络后重试。",
                          "Could not reach the network — check your connection and try again.",
                          "Impossible de joindre le réseau — vérifiez votre connexion et réessayez.")
        }
        return error.localizedDescription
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
        sessionRefreshFailed = false
        expiryNotifiedFor = nil
        refreshSessionExpiryState()
        await bootstrapLoggedIn()
        setOnboardingStep(domainEnabled ? 3 : 2)
    }

    func setOnboardingStep(_ step: Int) {
        onboardingStep = step
        config.onboardingStep = step
        try? configStore.save(config)
    }

    func logout() {
        syncTask?.cancel()
        syncTask = nil
        uploadQueueTask?.cancel()
        uploadQueueTask = nil
        for item in uploadQueue where item.state == .uploading {
            if let transfer = item.transferID { CancelRequestStore(paths: paths).request(transfer) }
        }
        uploadQueue.removeAll()
        uploadQueuePaused = false
        pausedQueueIDs.removeAll()
        cancelledQueueIDs.removeAll()
        pauseFlags.removeAll()
        let oldSession = session
        sessionStore.clear()
        session = nil
        sessionRefreshFailed = false
        expiryNotifiedFor = nil
        sessionExpired = false
        client = nil
        libraries = []
        quota = nil
        cacheStats = nil
        offlineFiles = 0
        offlineBytes = 0
        activity = ActivityState()
        if oldSession != nil {
            Task { await FinderLocation.remove(); await MainActor.run { self.refreshDomainStatus() } }
        }
        updateStatus(L10n.t("未登录", "Signed out"))
        setOnboardingStep(0)
        onNeedsLogin?()
    }

    func bootstrapLoggedIn() async {
        guard let session else {
            onNeedsLogin?()
            return
        }
        client = BHPanClient(session: session, store: sessionStore)
        await refreshLibraries()
        syncSessionFromStore()
        let pinExtras = await pinnedContainerIds()
        FinderLocation.signalChange(extra: LibraryCategory.allCases.map { FinderIdentifiers.category($0) } + libraries.map(\.id) + pinExtras)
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
            await refreshOwnLinks()
            refreshDiskSpace()
        }
        if config.mirrorEnabled { startSyncLoop() }
    }

    func refreshLibraries() async {
        guard let client else { return }
        do {
            libraries = try await client.allLibraries()
            syncSessionFromStore()
        } catch {
            lastError = error.localizedDescription
            recordAPIError(error)
        }
    }

    // MARK: - Finder location

    func refreshDomainStatus() {
        applyEnabledState(BHPanShared.resolvedEnabled(probe: probedEnabled, plist: FinderLocation.isEnabled()))
        Task { await refreshEnabledState() }
    }

    /// Authoritative check via FileProvider (the plist can lag or disagree with the live
    /// System Settings switch). Falls back to the plist when the probe is inconclusive.
    private func refreshEnabledState() async {
        guard !enabledProbeRunning else { return }
        enabledProbeRunning = true
        defer { enabledProbeRunning = false }
        let probed = await FinderLocation.probeEnabled()
        probedEnabled = probed
        applyEnabledState(BHPanShared.resolvedEnabled(probe: probed, plist: FinderLocation.isEnabled()))
    }

    private func applyEnabledState(_ enabled: Bool) {
        guard enabled != domainEnabled else { return }
        domainEnabled = enabled
        updateStatus(statusLine())
        onStatusChange?()
    }

    private func statusLine() -> String {
        if session == nil { return L10n.t("未登录", "Signed out") }
        if sessionExpired { return L10n.t("登录已过期", "Session expired") }
        if !domainEnabled { return L10n.t("在系统设置中启用", "Enable in System Settings") }
        return L10n.t("Finder 中可用", "Available in Finder")
    }

    func enableFinderSidebarDisplay() {
        FinderLocation.enableCloudStorageSidebar()
        sidebarCloudStorageVisible = FinderLocation.cloudStorageSidebarEnabled()
        signalFinderRefresh()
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
        var extras = libraries.map(\.id)
        extras += LibraryCategory.allCases.map { FinderIdentifiers.category($0) }
        extras.append(FinderIdentifiers.links)
        FinderLocation.signalChange(extra: extras)
        updateStatus(L10n.t("已刷新", "Refreshed"))
    }

    func finishOnboarding() {
        refreshDomainStatus()
        onboardingStep = 0
        config.onboardingStep = 3
        try? configStore.save(config)
        onOnboardingFinished?()
    }

    /// Skips the Finder step without blocking the app; a banner in Overview keeps
    /// offering the assistant until the extension is enabled.
    func deferFinderSetup() {
        onboardingStep = 0
        config.onboardingStep = 3
        try? configStore.save(config)
        finderBannerDismissed = false
        onOnboardingFinished?()
        onStatusChange?()
    }

    func relaunchOnboarding() {
        let step: Int
        if session == nil {
            step = 0
        } else if !domainEnabled {
            step = 2
        } else {
            step = 3
        }
        setOnboardingStep(step)
        onNeedsLogin?()
    }

    func relaunchFinderSetup() {
        finderBannerDismissed = false
        setOnboardingStep(2)
        onNeedsLogin?()
    }

    func verifyFinderEnabled() {
        guard !finderCheckRunning else { return }
        finderCheckRunning = true
        finderCheckMessage = nil
        Task {
            defer { finderCheckRunning = false }
            await refreshEnabledState()
            if !domainEnabled {
                finderCheckMessage = L10n.t("仍显示为未启用。请确认已打开 bhpan 的开关，再试一次。",
                                             "Still off. Make sure the bhpan switch is on, then try again.",
                                             "Toujours désactivé. Vérifiez que l’interrupteur bhpan est activé, puis réessayez.")
            }
        }
    }

    // MARK: - Shared links

    func refreshShareLinks() {
        shareLinks = shareLinkStore.load()
    }

    func addShareLink() async {
        let raw = linkInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, !linkBusy else { return }
        linkMessage = nil
        linkMessageIsError = false
        guard let linkID = ShareLinkClient.linkID(from: raw) else {
            linkMessage = L10n.t("链接格式不正确", "That is not a share link")
            linkMessageIsError = true
            return
        }
        linkBusy = true
        defer { linkBusy = false }
        do {
            let info = try await shareLinkClient.info(linkID: linkID)
            if info.isExpired() {
                linkMessage = L10n.t("链接已过期", "This link has expired")
                linkMessageIsError = true
                return
            }
            if info.verifyMobile {
                linkMessage = L10n.t("该链接需要手机验证，暂不支持", "This link needs phone verification")
                linkMessageIsError = true
                return
            }
            let password = linkPasswordInput.isEmpty ? nil : linkPasswordInput
            if info.passwordRequired && password == nil {
                linkMessage = L10n.t("该链接需要提取码", "This link needs an extraction code")
                linkMessageIsError = true
                return
            }
            let title = info.title?.isEmpty == false ? info.title! : linkID
            let link = ShareLink(id: linkID, url: AuthFlow.defaultServer + "/link/" + linkID, title: title, password: password)
            _ = try await shareLinkClient.entries(for: link)
            shareLinks = try shareLinkStore.add(link)
            linkInput = ""
            linkPasswordInput = ""
            FinderLocation.signalChange()
        } catch let error as ShareLinkError {
            linkMessageIsError = true
            switch error {
            case .passwordRequired: linkMessage = L10n.t("该链接需要提取码", "This link needs an extraction code")
            case .wrongPassword: linkMessage = L10n.t("提取码不正确", "Wrong extraction code")
            case .notFound: linkMessage = L10n.t("链接不存在或已失效", "Link not found or revoked")
            case .expired: linkMessage = L10n.t("链接已过期", "This link has expired")
            case .mobileVerification: linkMessage = L10n.t("该链接需要手机验证，暂不支持", "This link needs phone verification")
            default: linkMessage = error.localizedDescription
            }
        } catch {
            linkMessage = error.localizedDescription
            linkMessageIsError = true
        }
    }

    func removeShareLink(_ linkID: String) {
        do {
            linkMessage = nil
            linkMessageIsError = false
            shareLinks = try shareLinkStore.remove(id: linkID)
            FinderLocation.signalChange()
        } catch {
            linkMessage = error.localizedDescription
            linkMessageIsError = true
        }
    }

    func importShareLink(_ link: ShareLink) async {
        guard importBusyLinkID == nil, let session else { return }
        importBusyLinkID = link.id
        linkMessage = nil
        linkMessageIsError = false
        defer { importBusyLinkID = nil }
        do {
            let api = client ?? BHPanClient(session: session, store: sessionStore)
            client = api
            let libraries = try await api.allLibraries()
            guard let personal = libraries.first(where: { $0.category == .personal }) ?? libraries.first else {
                linkMessage = L10n.t("未找到文档库", "No library found")
                linkMessageIsError = true
                return
            }
            _ = try await ShareLinkImporter.importLink(link, linkClient: shareLinkClient, api: api,
                                                       intoParent: personal.id, name: link.title)
            linkMessage = L10n.t("已保存到「\(personal.name)」", "Saved to \(personal.name)", "Enregistré dans « \(personal.name) »")
            FinderLocation.signalChange(extra: [personal.id, FinderIdentifiers.stableIdentifier(forDocid: personal.id)])
        } catch {
            linkMessage = error.localizedDescription
            linkMessageIsError = true
        }
    }

    // MARK: - Own share links

    func createOwnLink() async {
        let path = ownLinkPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, !ownLinkBusy, let session else { return }
        ownLinkBusy = true
        ownLinkMessage = nil
        ownLinkMessageIsError = false
        defer { ownLinkBusy = false }
        do {
            let api = client ?? BHPanClient(session: session, store: sessionStore)
            client = api
            let libraries = try await api.allLibraries()
            let resolver = RemotePathResolver(libraries: libraries, api: api)
            let resolved = try await resolver.resolve(path)
            let rawTitle = ownLinkTitle.trimmingCharacters(in: .whitespaces)
            let title = rawTitle.isEmpty ? String(path.split(separator: "/").last ?? "分享") : rawTitle
            var expiry: Date?
            let expiryText = ownLinkExpires.trimmingCharacters(in: .whitespaces)
            if !expiryText.isEmpty {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: "en_US_POSIX")
                formatter.dateFormat = "yyyy-MM-dd"
                guard let day = formatter.date(from: expiryText) else {
                    ownLinkMessage = L10n.t("到期日期格式应为 YYYY-MM-DD", "Expiry should be YYYY-MM-DD")
                    ownLinkMessageIsError = true
                    return
                }
                expiry = day.addingTimeInterval(86399)
            }
            let code = ownLinkPassword.isEmpty ? nil : ownLinkPassword
            let link = try await api.createShareLink(docid: resolved.docid, isDir: resolved.isDir, title: title,
                                                     expiresAt: expiry, password: code)
            ownedLinks = (try? ownedLinkStore.add(link)) ?? [link] + ownedLinks
            ownLinkPath = ""
            ownLinkTitle = ""
            ownLinkPassword = ""
            ownLinkExpires = ""
            ownLinkMessage = L10n.t("已创建分享链接", "Share link created")
        } catch {
            ownLinkMessage = error.localizedDescription
            ownLinkMessageIsError = true
        }
    }

    private func removeOwnedLinkLocally(_ id: String) {
        ownedLinks = (try? ownedLinkStore.remove(id: id)) ?? ownedLinks.filter { $0.id != id }
        if editingOwnLinkID == id { editingOwnLinkID = nil }
    }

    func revokeOwnLink(_ id: String) async {
        guard let session, revokingOwnLinkID == nil else { return }
        ownLinkMessage = nil
        ownLinkMessageIsError = false
        revokingOwnLinkID = id
        defer { revokingOwnLinkID = nil }
        let api = client ?? BHPanClient(session: session, store: sessionStore)
        client = api
        do {
            try await api.revokeShareLink(id: id)
            removeOwnedLinkLocally(id)
            ownLinkMessage = L10n.t("已取消分享", "Share link revoked")
        } catch let error as APIError where error.status == 404 {
            removeOwnedLinkLocally(id)
            ownLinkMessage = L10n.t("已取消分享", "Share link revoked")
        } catch {
            ownLinkMessage = error.localizedDescription
            ownLinkMessageIsError = true
        }
    }

    func refreshOwnLinks() async {
        guard let session else { return }
        let api = client ?? BHPanClient(session: session, store: sessionStore)
        client = api
        do {
            let remote = try await api.listOwnShareLinks()
            if remote != ownedLinks {
                ownedLinks = remote
                try? ownedLinkStore.save(remote)
            }
            ownLinkMessage = nil
            ownLinkMessageIsError = false
            syncSessionFromStore()
        } catch {
            ownLinkMessage = error.localizedDescription
            ownLinkMessageIsError = true
            recordAPIError(error)
        }
    }

    func beginOwnLinkEdit(_ link: OwnedShareLink) {
        editingOwnLinkID = link.id
        editOwnLinkTitle = link.title
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        editOwnLinkExpires = link.expiresDate.map { formatter.string(from: $0) } ?? ""
        editOwnLinkPassword = link.password ?? ""
        editOwnLinkAllowPreview = link.allowsPreview
        editOwnLinkAllowDownload = link.allowsDownload
        editOwnLinkAllowUpload = link.allowsUpload
    }

    func cancelOwnLinkEdit() {
        editingOwnLinkID = nil
    }

    func saveOwnLinkEdit() async {
        guard let id = editingOwnLinkID, let session else { return }
        ownLinkMessage = nil
        ownLinkMessageIsError = false
        let title = editOwnLinkTitle.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty else {
            ownLinkMessage = L10n.t("标题不能为空", "Title cannot be empty")
            ownLinkMessageIsError = true
            return
        }
        var expiry: Date?
        let expiryText = editOwnLinkExpires.trimmingCharacters(in: .whitespaces)
        if !expiryText.isEmpty {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            guard let day = formatter.date(from: expiryText) else {
                ownLinkMessage = L10n.t("到期日期格式应为 YYYY-MM-DD", "Expiry should be YYYY-MM-DD")
                return
            }
            expiry = day.addingTimeInterval(86399)
        }
        let password = editOwnLinkPassword.isEmpty ? nil : editOwnLinkPassword
        let editingLink = ownedLinks.first { $0.id == id }
        let allowUpload = (editingLink?.isDir ?? false) && editOwnLinkAllowUpload
        guard editOwnLinkAllowPreview || editOwnLinkAllowDownload || allowUpload else {
            ownLinkMessage = L10n.t("至少选择一项权限", "Select at least one access option")
            ownLinkMessageIsError = true
            return
        }
        var allow = ["display"]
        if editOwnLinkAllowPreview { allow.append("preview") }
        if editOwnLinkAllowDownload { allow.append("download") }
        if allowUpload { allow.append(contentsOf: ["create", "modify"]) }
        do {
            let api = client ?? BHPanClient(session: session, store: sessionStore)
            client = api
            try await api.updateShareLink(id: id, title: title, expiresAt: expiry, password: password, allow: allow)
            let utc = DateFormatter()
            utc.locale = Locale(identifier: "en_US_POSIX")
            utc.timeZone = TimeZone(identifier: "UTC")
            utc.dateFormat = "yyyy-MM-dd'T'HH:mm:ss'Z'"
            var updated = ownedLinks
            if let index = updated.firstIndex(where: { $0.id == id }) {
                updated[index].title = title
                updated[index].expiresAt = expiry.map { utc.string(from: $0) } ?? "1970-01-01T08:00:00+08:00"
                updated[index].password = password
                updated[index].allow = allow
                ownedLinks = updated
                try? ownedLinkStore.save(updated)
            }
            editingOwnLinkID = nil
            ownLinkMessage = L10n.t("已更新分享链接", "Share link updated")
        } catch {
            ownLinkMessage = error.localizedDescription
            ownLinkMessageIsError = true
        }
    }

    // MARK: - Favourites, pins, cache, search

    func copyText(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func copyOwnLink(_ link: OwnedShareLink) {
        copyText(link.url)
        copiedOwnLinkID = link.id
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if self?.copiedOwnLinkID == link.id {
                self?.copiedOwnLinkID = nil
            }
        }
    }

    func removeFavorite(_ item: FavoriteItem) {
        favorites = (try? favoriteStore.remove(id: item.id)) ?? favorites.filter { $0.id != item.id }
    }

    func revealFavorite(_ item: FavoriteItem) {
        Task {
            if let url = await FinderLocation.visibleURL(for: item.id) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
                return
            }
            if let docid = item.docid,
               let url = WebURL.item(docid: docid, isDir: item.isDir, server: session?.server ?? AuthFlow.defaultServer) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func revealPin(_ pin: PinRecord) {
        Task {
            if let url = await FinderLocation.visibleURL(for: pin.id) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
                return
            }
            if let url = WebURL.item(docid: pin.docid, isDir: pin.isDir, server: session?.server ?? AuthFlow.defaultServer) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func removePin(_ pin: PinRecord) {
        pins = (try? pinStore.remove(id: pin.id)) ?? pins.filter { $0.id != pin.id }
        Task {
            await metadataIndex.reloadIfChanged()
            if let record = await metadataIndex.record(pin.id), !record.parentId.isEmpty {
                FinderLocation.signalChange(extra: [record.parentId, pin.id])
            } else {
                FinderLocation.signalChange(extra: [pin.id])
            }
            await refreshOfflineStats()
        }
    }

    func retryTransfer(_ record: TransferRecord) {
        if record.kind == .download {
            guard let identifier = record.itemIdentifier, let manager = FinderLocation.manager else { return }
            manager.requestDownloadForItem(withIdentifier: NSFileProviderItemIdentifier(identifier), requestedRange: nil) { _ in }
            return
        }
        guard let source = record.sourcePath, FileManager.default.fileExists(atPath: source) else { return }
        enqueueUploads([URL(fileURLWithPath: source)], targetDocid: record.targetParentDocid,
                       preferredName: record.targetName ?? record.name)
    }

    func cancelTransfer(_ record: TransferRecord) {
        guard activity.active.contains(where: { $0.id == record.id }) else { return }
        cancellingTransferIDs.insert(record.id)
        CancelRequestStore(paths: paths).request(record.id)
    }

    func clearDownloadedCache() async {
        guard let manager = FinderLocation.manager else {
            cacheClearMessage = L10n.t("Finder 位置不可用", "Finder location unavailable")
            return
        }
        cacheClearMessage = nil
        await metadataIndex.reloadIfChanged()
        let currentPins = pinStore.load()
        func isPinned(_ record: FinderItemRecord) -> Bool {
            currentPins.contains { pin in
                pin.docid == record.docid || (pin.isDir && record.docid.hasPrefix(pin.docid + "/"))
            }
        }
        let records = await metadataIndex.allRecords()
        var evicted = 0
        for record in records where record.kind == .file && !record.readOnly && !isPinned(record) {
            let removed: Bool = await withCheckedContinuation { continuation in
                manager.evictItem(identifier: NSFileProviderItemIdentifier(record.id)) { error in
                    continuation.resume(returning: error == nil)
                }
            }
            if removed { evicted += 1 }
        }
        cacheClearMessage = L10n.t("已清理 \(evicted) 个本地副本", "Removed \(evicted) local copies", "\(evicted) copies locales supprimées")
        await refreshCacheStats()
    }

    func runSearch() async {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, let session, !searchBusy else {
            if query.isEmpty { searchResults = []; searchMessage = nil; searchMessageIsError = false; searchHasMore = false }
            return
        }
        searchBusy = true
        searchMessage = nil
        searchMessageIsError = false
        defer { searchBusy = false }
        let api = client ?? BHPanClient(session: session, store: sessionStore)
        client = api
        do {
            let results = try await api.search(query, rows: Self.searchPageSize, start: 0)
            searchResults = results
            searchHasMore = results.count >= Self.searchPageSize
            if results.isEmpty { searchMessage = L10n.t("没有结果", "No results") }
        } catch {
            searchResults = []
            searchHasMore = false
            searchMessage = error.localizedDescription
            searchMessageIsError = true
        }
    }

    func loadMoreSearchResults() async {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, !searchBusy, searchHasMore, let session else { return }
        searchBusy = true
        searchMessage = nil
        searchMessageIsError = false
        defer { searchBusy = false }
        let api = client ?? BHPanClient(session: session, store: sessionStore)
        client = api
        do {
            let more = try await api.search(query, rows: Self.searchPageSize, start: searchResults.count)
            searchResults += more
            searchHasMore = more.count >= Self.searchPageSize
        } catch {
            searchMessage = error.localizedDescription
            searchMessageIsError = true
        }
    }

    func clearSearch() {
        searchQuery = ""
        searchResults = []
        searchMessage = nil
        searchMessageIsError = false
        searchHasMore = false
    }

    func openSearchResult(_ result: SearchResult) {
        let server = session?.server ?? AuthFlow.defaultServer
        if let url = WebURL.item(docid: result.docid, isDir: result.isDir, server: server) {
            NSWorkspace.shared.open(url)
        }
    }

    /// Reveals a search hit in the Finder location when it is already cached; otherwise
    /// falls back to the web client.
    func revealSearchResult(_ result: SearchResult) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.metadataIndex.reloadIfChanged()
            if let local = await self.localURL(forDocid: result.docid) {
                NSWorkspace.shared.activateFileViewerSelecting([local])
            } else {
                self.openSearchResult(result)
            }
        }
    }

    private func localURL(forDocid docid: String) async -> URL? {
        guard let root = await FinderLocation.rootURL() else { return nil }
        let leaf = FinderIdentifiers.docidLeaf(docid)
        guard !leaf.isEmpty, var cursor = await metadataIndex.record(withDocidLeaf: leaf) else { return nil }
        var parts: [String] = []
        var seen = Set<String>()
        while seen.insert(cursor.id).inserted {
            parts.insert(cursor.name, at: 0)
            if cursor.parentId == FinderIdentifiers.root || cursor.parentId.isEmpty { break }
            guard let parent = await metadataIndex.record(cursor.parentId) else { break }
            cursor = parent
        }
        guard !parts.isEmpty else { return nil }
        return parts.reduce(root) { $0.appendingPathComponent($1) }
    }

    func chooseAndUpload() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            enqueueUploads(panel.urls)
        }
    }

    func chooseAndUploadFolder() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            enqueueUploads([url])
        }
    }

    private func uploadPaths(_ urls: [URL]) {
        enqueueUploads(urls)
    }

    var uploadDestination: Library? {
        if let id = config.uploadLibraryID, let match = libraries.first(where: { $0.id == id }) { return match }
        return libraries.first(where: { $0.category == .personal }) ?? libraries.first
    }

    var pendingUploadCount: Int {
        uploadQueue.filter { $0.state == .waiting }.count
    }

    var activeUploadQueueCount: Int {
        uploadQueue.filter { $0.state == .uploading || $0.state == .waiting }.count
    }

    func setUploadDestination(_ libraryID: String?) {
        config.uploadLibraryID = libraryID
        try? configStore.save(config)
        objectWillChange.send()
    }

    func enqueueUploads(_ urls: [URL], targetDocid: String? = nil, preferredName: String? = nil) {
        guard session != nil, !urls.isEmpty else { return }
        for url in urls {
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
            let size = isDir ? 0 : ((try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0)
            uploadQueue.append(UploadQueueItem(url: url, name: url.lastPathComponent, isDirectory: isDir,
                                               size: size, targetDocid: targetDocid, preferredName: preferredName))
        }
        updateStatus(L10n.t("上传中…", "Uploading…"))
        onStatusChange?()
        startUploadQueue()
    }

    func startUploadQueue() {
        guard uploadQueueTask == nil else { return }
        uploadQueueTask = Task { [weak self] in
            await self?.runUploadQueue()
        }
    }

    private func runUploadQueue() async {
        defer { uploadQueueTask = nil }
        while !Task.isCancelled {
            if uploadQueuePaused {
                try? await Task.sleep(nanoseconds: 300_000_000)
                continue
            }
            guard let id = uploadQueue.first(where: { $0.state == .waiting })?.id else { break }
            await processUploadQueueItem(id: id)
        }
        updateStatus(lastError ?? statusLine())
        onStatusChange?()
    }

    private func updateQueueItem(_ id: UUID, _ body: (inout UploadQueueItem) -> Void) {
        guard let index = uploadQueue.firstIndex(where: { $0.id == id }) else { return }
        body(&uploadQueue[index])
    }

    private func processUploadQueueItem(id: UUID) async {
        guard let index = uploadQueue.firstIndex(where: { $0.id == id }), let session else { return }
        let item = uploadQueue[index]
        guard FileManager.default.fileExists(atPath: item.url.path) else {
            updateQueueItem(id) { $0.state = .failed(L10n.t("源文件不存在", "Source file no longer exists")) }
            return
        }
        let api = client ?? BHPanClient(session: session, store: sessionStore)
        client = api
        do {
            var parentDocid = item.targetDocid
            if parentDocid == nil {
                if libraries.isEmpty { libraries = try await api.allLibraries() }
                guard let destination = uploadDestination else {
                    updateQueueItem(id) { $0.state = .failed(L10n.t("未找到文档库", "No library available")) }
                    return
                }
                parentDocid = destination.id
            }
            guard let parent = parentDocid else { return }
            updateQueueItem(id) { $0.state = .uploading; $0.bytesDone = 0; $0.docid = nil }
            let transfer = activityStore.begin(kind: .upload, name: item.name, size: item.size,
                                               sourcePath: item.url.path, targetParentDocid: parent,
                                               targetName: item.preferredName ?? item.name,
                                               isDirectory: item.isDirectory)
            updateQueueItem(id) { $0.transferID = transfer }
            let queueID = id
            let store = activityStore
            let cancelStore = CancelRequestStore(paths: paths)
            let pauseFlag = UploadPauseFlag()
            pauseFlags[queueID] = pauseFlag
            defer { pauseFlags[queueID] = nil }
            let progress: @Sendable (Int64, Int64) -> Void = { done, total in
                store.progress(transfer, done: done, total: total)
                Task { @MainActor [weak self] in
                    self?.updateQueueItem(queueID) { $0.bytesDone = done }
                }
            }
            let isCancelled: @Sendable () async -> Bool = {
                cancelStore.isRequested(transfer) || Task.isCancelled
            }
            let preserveCheckpoint: @Sendable () async -> Bool = {
                pauseFlag.isPaused
            }
            do {
                var uploadedDocid = ""
                if item.isDirectory {
                    uploadedDocid = try await api.uploadDirectory(at: item.url, parentDocid: parent,
                                                                  progress: progress, isCancelled: isCancelled,
                                                                  preserveCheckpointOnCancel: preserveCheckpoint)
                } else {
                    let base = item.preferredName ?? item.name
                    let unique = try await ShareLinkImporter.uniqueName(base: base, in: parent, api: api)
                    let uploaded = try await api.uploadCancellable(parent: parent, name: unique, existingDocId: nil,
                                                                   fileURL: item.url, length: item.size,
                                                                   isCancelled: isCancelled, progress: progress,
                                                                   preserveCheckpointOnCancel: preserveCheckpoint)
                    uploadedDocid = uploaded.docid
                }
                cancelStore.clear(transfer)
                pausedQueueIDs.remove(id)
                store.end(transfer, ok: true, docid: uploadedDocid)
                updateQueueItem(id) {
                    $0.state = .done
                    $0.docid = uploadedDocid
                    $0.transferID = nil
                    if !item.isDirectory, item.size > 0 { $0.bytesDone = item.size }
                }
                FinderLocation.signalChange(extra: [parent, FinderIdentifiers.stableIdentifier(forDocid: parent)])
            } catch is CancellationError {
                cancelStore.clear(transfer)
                if cancelledQueueIDs.remove(id) != nil {
                    store.end(transfer, ok: false, cancelled: true)
                    updateQueueItem(id) { $0.state = .cancelled; $0.transferID = nil }
                } else if pausedQueueIDs.remove(id) != nil {
                    store.discard(transfer)
                    updateQueueItem(id) { $0.state = .waiting; $0.transferID = nil }
                } else {
                    store.end(transfer, ok: false, cancelled: true)
                    updateQueueItem(id) { $0.state = .cancelled; $0.transferID = nil }
                }
            } catch {
                cancelStore.clear(transfer)
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                store.end(transfer, ok: false, error: message)
                updateQueueItem(id) { $0.state = .failed(message); $0.transferID = nil }
                lastError = message
                recordAPIError(error)
            }
            await refreshQuota()
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            updateQueueItem(id) { $0.state = .failed(message) }
            lastError = message
            recordAPIError(error)
        }
    }

    func cancelQueueItem(_ id: UUID) {
        guard let item = uploadQueue.first(where: { $0.id == id }) else { return }
        switch item.state {
        case .uploading:
            pausedQueueIDs.remove(id)
            cancelledQueueIDs.insert(id)
            if let transfer = item.transferID { CancelRequestStore(paths: paths).request(transfer) }
        case .waiting:
            updateQueueItem(id) { $0.state = .cancelled }
        default:
            break
        }
    }

    func retryQueueItem(_ id: UUID) {
        updateQueueItem(id) {
            if $0.state.isFinished {
                $0.state = .waiting
                $0.bytesDone = 0
                $0.transferID = nil
                $0.docid = nil
            }
        }
        startUploadQueue()
    }

    func removeQueueItem(_ id: UUID) {
        if let item = uploadQueue.first(where: { $0.id == id }), item.state == .uploading {
            cancelledQueueIDs.insert(id)
            pausedQueueIDs.remove(id)
            if let transfer = item.transferID { CancelRequestStore(paths: paths).request(transfer) }
        }
        uploadQueue.removeAll { $0.id == id }
    }

    func moveQueueItem(_ id: UUID, up: Bool) {
        guard let index = uploadQueue.firstIndex(where: { $0.id == id }) else { return }
        let target = up ? index - 1 : index + 1
        guard uploadQueue.indices.contains(target),
              uploadQueue[index].state == .waiting, uploadQueue[target].state == .waiting else { return }
        uploadQueue.swapAt(index, target)
    }

    func clearFinishedQueueItems() {
        uploadQueue.removeAll { $0.state.isFinished }
    }

    /// Pause cancels the in-flight transfer but keeps its checkpoint and requeues the
    /// item as waiting; resuming continues from the uploaded parts.
    func toggleUploadQueuePause() {
        uploadQueuePaused.toggle()
        if uploadQueuePaused {
            for item in uploadQueue where item.state == .uploading {
                guard let transfer = item.transferID else { continue }
                pausedQueueIDs.insert(item.id)
                pauseFlags[item.id]?.pause()
                CancelRequestStore(paths: paths).request(transfer)
            }
        } else {
            for flag in pauseFlags.values { flag.resume() }
            startUploadQueue()
        }
        onStatusChange?()
    }

    func requestClearUploadQueue() {
        pendingClearQueue = true
    }

    /// Cancels the in-flight upload (dropping its checkpoint) and removes every queued item.
    func clearUploadQueue() {
        pendingClearQueue = false
        uploadQueuePaused = false
        pausedQueueIDs.removeAll()
        for item in uploadQueue where item.state == .uploading {
            cancelledQueueIDs.insert(item.id)
            if let transfer = item.transferID { CancelRequestStore(paths: paths).request(transfer) }
        }
        uploadQueue.removeAll()
        updateStatus(statusLine())
        onStatusChange?()
    }

    func revealTransfer(_ record: TransferRecord) {
        Task {
            if let identifier = record.itemIdentifier, let url = await FinderLocation.visibleURL(for: identifier) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
                return
            }
            if let docid = record.docid, let url = await localURL(forDocid: docid) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
                return
            }
            openTransferWeb(record)
        }
    }

    func openTransferWeb(_ record: TransferRecord) {
        guard let docid = record.docid else { return }
        let server = session?.server ?? AuthFlow.defaultServer
        if let url = WebURL.item(docid: docid, isDir: record.isDirectory ?? false, server: server) {
            NSWorkspace.shared.open(url)
        }
    }

    func canRetryTransfer(_ record: TransferRecord) -> Bool {
        if record.kind == .download { return record.itemIdentifier != nil }
        guard let source = record.sourcePath else { return false }
        return FileManager.default.fileExists(atPath: source)
    }

    func clearTransferHistory() {
        activityStore.clearRecent()
        activity = activityStore.snapshot()
        onStatusChange?()
    }

    // MARK: - Conflict copies

    func requestConflictAction(_ record: FinderItemRecord, kind: ConflictActionKind) {
        pendingConflictAction = PendingConflictAction(record: record, kind: kind)
    }

    func performConflictAction(_ action: PendingConflictAction) async {
        switch action.kind {
        case .deleteCopy: await deleteConflictCopy(action.record)
        case .replaceOriginal: await replaceOriginalWithConflictCopy(action.record)
        }
    }

    private func deleteConflictCopy(_ record: FinderItemRecord) async {
        guard let session else { return }
        conflictBusyID = record.id
        conflictMessage = nil
        defer { conflictBusyID = nil }
        let api = client ?? BHPanClient(session: session, store: sessionStore)
        client = api
        do {
            try await api.deleteFile(docid: record.docid)
            await metadataIndex.reloadIfChanged()
            await metadataIndex.removeSubtree(record.id)
            await metadataIndex.save()
            if !record.parentId.isEmpty { FinderLocation.signalChange(extra: [record.parentId]) }
            await refreshOfflineStats()
            conflictMessage = L10n.t("已删除副本 \(record.name)", "Deleted copy \(record.name)", "Copie \(record.name) supprimée")
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            conflictMessage = message
            lastError = message
            recordAPIError(error)
        }
    }

    private func replaceOriginalWithConflictCopy(_ record: FinderItemRecord) async {
        guard let session, let originalName = PathRules.originalName(fromConflict: record.name) else { return }
        conflictBusyID = record.id
        conflictMessage = nil
        defer { conflictBusyID = nil }
        let api = client ?? BHPanClient(session: session, store: sessionStore)
        client = api
        await metadataIndex.reloadIfChanged()
        let siblings = await metadataIndex.children(of: record.parentId)
        guard let original = siblings.first(where: { $0.name == originalName && !$0.isDir }) else {
            conflictMessage = L10n.t("未找到原文件 \(originalName)", "Original file \(originalName) not found", "Fichier original introuvable : \(originalName)")
            return
        }
        let fm = FileManager.default
        try? fm.createDirectory(at: paths.tempDir, withIntermediateDirectories: true)
        let tmp = paths.tempDir.appendingPathComponent("conflict-replace-\(UUID().uuidString)-\(originalName)")
        defer { try? fm.removeItem(at: tmp) }
        let store = activityStore
        let download = store.begin(kind: .download, name: originalName, size: original.size)
        let downloaded: Int64
        do {
            downloaded = try await api.downloadCancellable(docid: record.docid, to: tmp, isCancelled: nil,
                                                           progress: { done, total in
                store.progress(download, done: done, total: total)
            })
            store.end(download, ok: true, docid: record.docid)
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            store.end(download, ok: false, error: message)
            conflictMessage = message
            lastError = message
            recordAPIError(error)
            return
        }
        let upload = store.begin(kind: .upload, name: originalName, size: downloaded, sourcePath: tmp.path)
        do {
            let uploaded = try await api.uploadCancellable(parent: record.parentId, name: originalName,
                                                           existingDocId: original.docid, fileURL: tmp,
                                                           length: downloaded, isCancelled: nil,
                                                           progress: { done, total in
                store.progress(upload, done: done, total: total)
            })
            store.end(upload, ok: true, docid: uploaded.docid)
            try await api.deleteFile(docid: record.docid)
            var updated = original
            updated.rev = uploaded.rev
            updated.size = uploaded.size
            updated.modified = Date().timeIntervalSince1970
            await metadataIndex.removeSubtree(record.id)
            await metadataIndex.set([updated])
            await metadataIndex.save()
            if !record.parentId.isEmpty { FinderLocation.signalChange(extra: [record.parentId]) }
            await refreshOfflineStats()
            conflictMessage = L10n.t("已用副本替换 \(originalName)", "Replaced \(originalName) with the copy", "\(originalName) remplacé par la copie")
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            store.end(upload, ok: false, error: message)
            conflictMessage = message
            lastError = message
            recordAPIError(error)
        }
    }

    func revealConflictPair(_ record: FinderItemRecord) {
        Task {
            var urls: [URL] = []
            if let copyURL = await FinderLocation.visibleURL(for: record.id) { urls.append(copyURL) }
            if let originalName = PathRules.originalName(fromConflict: record.name) {
                await metadataIndex.reloadIfChanged()
                let siblings = await metadataIndex.children(of: record.parentId)
                if let original = siblings.first(where: { $0.name == originalName }),
                   let url = await FinderLocation.visibleURL(for: original.id) {
                    urls.append(url)
                }
            }
            if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
        }
    }

    // MARK: - Diagnostics & sync

    private func appendDiagnostic(title: String, ok: Bool, detail: String) {
        diagnostics.insert(DiagnosticResult(title: title, ok: ok, detail: detail), at: 0)
        if diagnostics.count > 8 { diagnostics = Array(diagnostics.prefix(8)) }
    }

    func runConnectionTest() {
        guard let session else { return }
        runningDiagnostic = L10n.t("连接测试", "Connection test")
        Task {
            defer { runningDiagnostic = nil }
            let started = Date()
            let api = BHPanClient(session: session, store: sessionStore)
            do {
                let quota = try await api.quota()
                let ms = Int(Date().timeIntervalSince(started) * 1000)
                appendDiagnostic(title: L10n.t("连接", "Connection"), ok: true,
                                 detail: "\(ms) ms · \(Fmt.bytes(quota.used)) / \(Fmt.bytes(quota.allocated))")
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                appendDiagnostic(title: L10n.t("连接", "Connection"), ok: false, detail: message)
                recordAPIError(error)
            }
        }
    }

    func runUploadDiagnostic() {
        guard let session else { return }
        runningDiagnostic = L10n.t("上传测试", "Upload test")
        Task {
            defer { runningDiagnostic = nil }
            let api = client ?? BHPanClient(session: session, store: sessionStore)
            client = api
            let fm = FileManager.default
            let tmp = paths.tempDir.appendingPathComponent("bhpan-diagnostic-\(UUID().uuidString).bin")
            do {
                try fm.createDirectory(at: paths.tempDir, withIntermediateDirectories: true)
                let payload = Data(repeating: 0x5A, count: 1024 * 1024)
                try payload.write(to: tmp)
                if libraries.isEmpty { libraries = try await api.allLibraries() }
                guard let destination = uploadDestination else {
                    throw APIError(status: 0, code: nil, message: L10n.t("未找到文档库", "No library available"))
                }
                let name = "bhpan-diagnostic-\(UUID().uuidString.prefix(8)).bin"
                let started = Date()
                let uploaded = try await api.uploadCancellable(parent: destination.id, name: name,
                                                               existingDocId: nil, fileURL: tmp,
                                                               length: Int64(payload.count), isCancelled: nil)
                let elapsed = Date().timeIntervalSince(started)
                var cleanup = ""
                do {
                    try await api.deleteFile(docid: uploaded.docid)
                } catch {
                    cleanup = " · " + L10n.t("清理失败", "cleanup failed")
                }
                try? fm.removeItem(at: tmp)
                let result = DiagnosticResult(title: L10n.t("上传 1 MB", "1 MB upload", "Envoi de 1 Mo"), ok: true,
                                              detail: String(format: "%.1f s", elapsed) + " · " + Fmt.bytes(Int64(payload.count)) + cleanup)
                uploadTestResult = result
                appendDiagnostic(title: result.title, ok: true, detail: result.detail)
            } catch {
                try? fm.removeItem(at: tmp)
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                let result = DiagnosticResult(title: L10n.t("上传 1 MB", "1 MB upload", "Envoi de 1 Mo"), ok: false,
                                              detail: message)
                uploadTestResult = result
                appendDiagnostic(title: result.title, ok: false, detail: result.detail)
                recordAPIError(error)
            }
        }
    }

    func runExtensionDiagnostic() {
        runningDiagnostic = L10n.t("Finder 扩展", "Finder extension")
        Task {
            defer { runningDiagnostic = nil }
            let probed = await FinderLocation.probeEnabled()
            let root = await FinderLocation.rootURL()
            var parts: [String] = []
            parts.append(L10n.t("偏好: \(FinderLocation.isEnabled() ? "开" : "关")",
                                "plist: \(FinderLocation.isEnabled() ? "on" : "off")"))
            parts.append(L10n.t("探测: \(probed.map { $0 ? "可用" : "不可用" } ?? "未知")",
                                "probe: \(probed.map { $0 ? "ok" : "disabled" } ?? "unknown")"))
            parts.append(root != nil ? L10n.t("挂载: 可访问", "mount: reachable") : L10n.t("挂载: 不可访问", "mount: unreachable"))
            if let sidebar = sidebarCloudStorageVisible {
                parts.append(L10n.t("侧边栏: \(sidebar ? "开" : "关")", "Cloud Storage sidebar: \(sidebar ? "on" : "off")"))
            }
            appendDiagnostic(title: L10n.t("Finder 扩展", "Finder extension"),
                             ok: probed == true && root != nil,
                             detail: parts.joined(separator: " · "))
        }
    }

    func downloadSearchResult(_ result: SearchResult) {
        guard !result.isDir, let session else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = result.name
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        Task {
            let api = client ?? BHPanClient(session: session, store: sessionStore)
            client = api
            let store = activityStore
            let transfer = store.begin(kind: .download, name: result.name, size: result.size)
            do {
                _ = try await api.downloadCancellable(docid: result.docid, to: destination, isCancelled: nil,
                                                      progress: { done, total in
                    store.progress(transfer, done: done, total: total)
                })
                store.end(transfer, ok: true, docid: result.docid)
                updateStatus(L10n.t("已下载 \(result.name)", "Downloaded \(result.name)", "\(result.name) téléchargé"))
            } catch {
                let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                store.end(transfer, ok: false, error: message)
                lastError = message
                updateStatus(message)
                recordAPIError(error)
            }
        }
    }

    func refreshEverythingNow() async {
        refreshDomainStatus()
        refreshExtensionState()
        signalFinderRefresh()
        await refreshQuota()
        await refreshCacheStats()
        await refreshOwnLinks()
        refreshDiskSpace()
        await metadataIndex.reloadIfChanged()
        await refreshOfflineStats()
        lastCheckedAt = Date()
        lastRefreshMessage = L10n.t("已检查 · \(Fmt.clock(lastCheckedAt))", "Checked · \(Fmt.clock(lastCheckedAt))", "Vérifié · \(Fmt.clock(lastCheckedAt))")
    }

    func refreshEverythingNowTask() {
        Task { [weak self] in await self?.refreshEverythingNow() }
    }

    func setHotkey(_ value: String) {
        config.hotkey = value
        try? configStore.save(config)
        onHotkeyConfigChanged?()
        objectWillChange.send()
    }

    func setCompletionSound(_ enabled: Bool) {
        config.completionSound = enabled
        try? configStore.save(config)
        objectWillChange.send()
    }

    // MARK: - Diagnostics & conflict copies

    func revealConflictCopy(_ record: FinderItemRecord) {
        Task {
            if let url = await FinderLocation.visibleURL(for: record.id) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } else if let url = WebURL.item(docid: record.docid, isDir: false,
                                            server: session?.server ?? AuthFlow.defaultServer) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func exportDiagnostics() {
        Task { await writeDiagnostics() }
    }

    private func writeDiagnostics() async {
        await metadataIndex.reloadIfChanged()
        let iso = ISO8601DateFormatter()
        var lines: [String] = []
        lines.append("bhpan-for-mac diagnostics")
        lines.append("version: \(appVersion)")
        lines.append("generated: \(iso.string(from: Date()))")
        lines.append("language: \(L10n.resolved) (\(config.language))")
        lines.append("domainEnabled: \(domainEnabled) plistEnabled: \(FinderLocation.isEnabled())")
        lines.append("finderSidebarCloudStorage: \(sidebarCloudStorageVisible.map(String.init) ?? "unknown")")
        if let session {
            lines.append("session: server=\(session.server) account=\(session.account) expiresAt=\(iso.string(from: session.expiresAt)) expired=\(sessionExpired)")
        } else {
            lines.append("session: none")
        }
        lines.append("config: mirrorEnabled=\(config.mirrorEnabled) syncInterval=\(config.syncIntervalSeconds)")
        lines.append("config: hotkey=\(config.hotkey) completionSound=\(config.completionSound) uploadLibrary=\(config.uploadLibraryID ?? "personal")")
        lines.append("uploadQueue: waiting=\(pendingUploadCount) total=\(uploadQueue.count) paused=\(uploadQueuePaused)")
        for result in diagnostics.prefix(5) {
            lines.append("diagnostic: \(result.ok ? "ok" : "fail") \(result.title): \(result.detail)")
        }
        if let quota { lines.append("quota: used=\(quota.used) allocated=\(quota.allocated)") }
        if let stats = cacheStats {
            lines.append("cache: records=\(stats.records) files=\(stats.files) downloadedFiles=\(stats.downloadedFiles) downloadedBytes=\(stats.downloadedBytes) metadataBytes=\(stats.metadataBytes)")
        }
        lines.append("pins: \(pins.count) offlineFiles=\(offlineFiles) offlineBytes=\(offlineBytes)")
        lines.append("favorites: \(favorites.count) shareLinks=\(shareLinks.count) ownedLinks=\(ownedLinks.count)")
        let recordCount = await metadataIndex.allRecords().count
        lines.append("metadataRecords: \(recordCount) conflictCopies: \(conflictCopies.count)")
        lines.append("transfers: active=\(activity.active.count) recent=\(activity.recent.count)")
        for record in activity.recent.prefix(10) {
            lines.append("  recent: kind=\(record.kind.rawValue) name=\(record.name) size=\(record.size) ok=\(record.ok.map(String.init) ?? "nil") cancelled=\(record.cancelled.map(String.init) ?? "false")")
        }
        lines.append("--- fp-debug.log tail ---")
        let logURL = paths.root.appendingPathComponent("fp-debug.log")
        if let data = try? Data(contentsOf: logURL), let text = String(data: data, encoding: .utf8) {
            let tail = text.split(separator: "\n", omittingEmptySubsequences: true).suffix(80)
            lines.append(contentsOf: tail.map(String.init))
        } else {
            lines.append("(no log)")
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let dir = paths.root.appendingPathComponent("diagnostics", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("diagnostics-\(formatter.string(from: Date())).txt")
        do {
            try lines.joined(separator: "\n").appending("\n").write(to: url, atomically: true, encoding: .utf8)
            diagnosticsMessage = L10n.t("已保存", "Saved")
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            diagnosticsMessage = L10n.t("导出失败: \(error.localizedDescription)", "Export failed: \(error.localizedDescription)", "Échec de l’export : \(error.localizedDescription)")
        }
    }

    // MARK: - Config

    func setLanguage(_ value: String) {
        config.language = value
        L10n.apply(value)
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
        let targets = libraries.filter { $0.category == .personal }
        guard !targets.isEmpty else {
            updateStatus(L10n.t("未找到个人文档库", "No personal library"))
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
            updateStatus(L10n.t("已同步 \(formatter.string(from: Date()))", "Synced \(formatter.string(from: Date()))", "Synchronisé \(formatter.string(from: Date()))"))
        } else {
            lastError = cycleErrors.first
            updateStatus(L10n.t("同步出错: \(cycleErrors.count)", "Sync errors: \(cycleErrors.count)", "Erreurs de synchronisation : \(cycleErrors.count)"))
        }
    }
}
