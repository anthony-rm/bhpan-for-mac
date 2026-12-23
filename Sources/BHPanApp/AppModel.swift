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
    private let shareLinkClient = ShareLinkClient()
    private var notifiedTransfers: Set<String> = []
    private var stateFile: SyncStateFile
    private var syncTask: Task<Void, Never>?
    private var monitorTask: Task<Void, Never>?
    private var cacheScanRunning = false
    private var enabledProbeRunning = false
    private var probedEnabled: Bool?
    private var client: BHPanClient?

    var onStatusChange: (() -> Void)?
    var onNeedsLogin: (() -> Void)?
    var onLoggedIn: (() -> Void)?
    var onOnboardingFinished: (() -> Void)?
    var onVersionsRequested: ((String) -> Void)?
    var onShareRequested: ((String) -> Void)?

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
        for record in recent where !notifiedTransfers.contains(record.id) {
            notifiedTransfers.insert(record.id)
            guard record.endedAt != nil, record.cancelled != true else { continue }
            let duration = (record.endedAt ?? record.startedAt) - record.startedAt
            let long = duration >= 3 || record.size >= 4 * 1024 * 1024
            if record.ok != true || long {
                Self.postTransferNotification(record)
            }
        }
    }

    private static func postTransferNotification(_ record: TransferRecord) {
        let center = UNUserNotificationCenter.current()
        let deliver: @Sendable () -> Void = {
            let content = UNMutableNotificationContent()
            let ok = record.ok == true
            let noun = record.kind == .download ? L10n.t("下载", "Download") : L10n.t("上传", "Upload")
            content.title = ok ? L10n.t("\(noun)完成", "\(noun) complete") : L10n.t("\(noun)失败", "\(noun) failed")
            content.body = record.name
            let request = UNNotificationRequest(identifier: record.id, content: content, trigger: nil)
            center.add(request)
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
        await refreshOfflineStats()
    }

    func refreshOfflineStats() async {
        let pinsNow = pinStore.load()
        let index = MetadataIndex(fileURL: paths.metadataFile)
        let records = await index.allRecords()
        var files = 0
        var bytes: Int64 = 0
        for record in records where record.kind == .file && !record.readOnly
            && OfflinePolicy.covers(docid: record.docid, pins: pinsNow) {
            files += 1
            bytes += max(record.size, 0)
        }
        offlineFiles = files
        offlineBytes = bytes
    }

    private func pinnedContainerIds() async -> [String] {
        let index = MetadataIndex(fileURL: paths.metadataFile)
        var ids: [String] = []
        for pin in pinStore.load() {
            ids.append(pin.id)
            if let record = await index.record(pin.id), !record.parentId.isEmpty {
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
        quota = nil
        cacheStats = nil
        offlineFiles = 0
        offlineBytes = 0
        activity = ActivityState()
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
        } catch {
            lastError = error.localizedDescription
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
        var extras = libraries.map(\.id)
        extras += LibraryCategory.allCases.map { FinderIdentifiers.category($0) }
        extras.append(FinderIdentifiers.links)
        FinderLocation.signalChange(extra: extras)
        updateStatus(L10n.t("已刷新", "Refreshed"))
    }

    func finishOnboarding() {
        refreshDomainStatus()
        onboardingStep = 0
        onOnboardingFinished?()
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
            linkMessage = L10n.t("已保存到「\(personal.name)」", "Saved to \(personal.name)")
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
        } catch {
            ownLinkMessage = error.localizedDescription
            ownLinkMessageIsError = true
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
            let index = MetadataIndex(fileURL: paths.metadataFile)
            if let record = await index.record(pin.id), !record.parentId.isEmpty {
                FinderLocation.signalChange(extra: [record.parentId, pin.id])
            } else {
                FinderLocation.signalChange(extra: [pin.id])
            }
            await refreshOfflineStats()
        }
    }

    func retryTransfer(_ record: TransferRecord) {
        guard record.kind == .download, let identifier = record.itemIdentifier, let manager = FinderLocation.manager else { return }
        manager.requestDownloadForItem(withIdentifier: NSFileProviderItemIdentifier(identifier), requestedRange: nil) { _ in }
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
        let index = MetadataIndex(fileURL: paths.metadataFile)
        let currentPins = pinStore.load()
        func isPinned(_ record: FinderItemRecord) -> Bool {
            currentPins.contains { pin in
                pin.docid == record.docid || (pin.isDir && record.docid.hasPrefix(pin.docid + "/"))
            }
        }
        let records = await index.allRecords()
        var evicted = 0
        for record in records where record.kind == .file && !record.readOnly && !isPinned(record) {
            let removed: Bool = await withCheckedContinuation { continuation in
                manager.evictItem(identifier: NSFileProviderItemIdentifier(record.id)) { error in
                    continuation.resume(returning: error == nil)
                }
            }
            if removed { evicted += 1 }
        }
        cacheClearMessage = L10n.t("已清理 \(evicted) 个本地副本", "Removed \(evicted) local copies")
        await refreshCacheStats()
    }

    func runSearch() async {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, let session, !searchBusy else {
            if query.isEmpty { searchResults = []; searchMessage = nil; searchMessageIsError = false }
            return
        }
        searchBusy = true
        searchMessage = nil
        searchMessageIsError = false
        defer { searchBusy = false }
        let api = client ?? BHPanClient(session: session, store: sessionStore)
        client = api
        do {
            searchResults = try await api.search(query, rows: 50)
            if searchResults.isEmpty { searchMessage = L10n.t("没有结果", "No results") }
        } catch {
            searchResults = []
            searchMessage = error.localizedDescription
            searchMessageIsError = true
        }
    }

    func openSearchResult(_ result: SearchResult) {
        let server = session?.server ?? AuthFlow.defaultServer
        if let url = WebURL.item(docid: result.docid, isDir: result.isDir, server: server) {
            NSWorkspace.shared.open(url)
        }
    }

    func chooseAndUploadFolder() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            uploadFolder(url)
        }
    }

    private func uploadFolder(_ url: URL) {
        guard let session else { return }
        updateStatus(L10n.t("上传中…", "Uploading…"))
        Task {
            do {
                let api = client ?? BHPanClient(session: session, store: sessionStore)
                client = api
                let libraries = try await api.allLibraries()
                guard let personal = libraries.first(where: { $0.category == .personal }) ?? libraries.first else { return }
                _ = try await api.uploadDirectory(at: url, parentDocid: personal.id)
                FinderLocation.signalChange(extra: [personal.id, FinderIdentifiers.stableIdentifier(forDocid: personal.id)])
                updateStatus(statusLine())
            } catch {
                lastError = error.localizedDescription
                updateStatus(error.localizedDescription)
            }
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
            updateStatus(L10n.t("已同步 \(formatter.string(from: Date()))", "Synced \(formatter.string(from: Date()))"))
        } else {
            lastError = cycleErrors.first
            updateStatus(L10n.t("同步出错: \(cycleErrors.count)", "Sync errors: \(cycleErrors.count)"))
        }
    }
}
