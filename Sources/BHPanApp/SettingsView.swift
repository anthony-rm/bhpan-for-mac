import SwiftUI
import BHPanCore

enum SettingsSection: String, CaseIterable, Identifiable {
    case overview, transfers, sharing, offline, advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return L10n.t("总览", "Overview")
        case .transfers: return L10n.t("传输", "Transfers")
        case .sharing: return L10n.t("分享", "Sharing")
        case .offline: return L10n.t("离线与收藏", "Offline & Favorites")
        case .advanced: return L10n.t("高级", "Advanced")
        }
    }

    var systemName: String {
        switch self {
        case .overview: return "square.grid.2x2"
        case .transfers: return "arrow.up.arrow.down"
        case .sharing: return "link"
        case .offline: return "arrow.down.circle"
        case .advanced: return "gearshape"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            AppBackdrop()
            HStack(spacing: DesignSpacing.large) {
                sidebar
                detail
            }
            .padding(.top, DesignSpacing.chromeTop)
            .padding(.horizontal, DesignSpacing.xl)
            .padding(.bottom, DesignSpacing.xl)
            if model.uploadDropTargeted {
                RoundedRectangle(cornerRadius: DesignRadius.card, style: .continuous)
                    .strokeBorder(AppTheme.brand, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .background(AppTheme.brand.opacity(0.06),
                                in: RoundedRectangle(cornerRadius: DesignRadius.card, style: .continuous))
                    .overlay(alignment: .center) {
                        VStack(spacing: DesignSpacing.small) {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.system(size: 30))
                                .foregroundStyle(AppTheme.brand)
                            Text(L10n.t("松开以上传到 \(model.uploadDestination?.name ?? "个人文档库")",
                                        "Drop to upload to \(model.uploadDestination?.name ?? "Personal")"))
                                .font(.headline)
                        }
                    }
                    .padding(DesignSpacing.xl)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .frame(minWidth: 900, minHeight: 620)
        .tint(AppTheme.brand)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.uploadDropTargeted)
        .dropDestination(for: URL.self) { urls, _ in
            guard model.session != nil, !urls.isEmpty else { return false }
            model.enqueueUploads(urls)
            return true
        } isTargeted: { targeted in
            model.uploadDropTargeted = targeted
        }
        .onAppear {
            model.refreshShareLinks()
            Task { await model.refreshEverythingNow() }
        }
        .alert(L10n.t("取消分享链接？", "Revoke share link?"),
               isPresented: Binding(get: { model.pendingRevokeOwnLink != nil }, set: { if !$0 { model.pendingRevokeOwnLink = nil } }),
               presenting: model.pendingRevokeOwnLink) { link in
            Button(L10n.t("取消分享", "Revoke"), role: .destructive) {
                model.pendingRevokeOwnLink = nil
                Task { await model.revokeOwnLink(link.id) }
            }
            Button(L10n.t("保留", "Keep"), role: .cancel) { model.pendingRevokeOwnLink = nil }
        } message: { link in
            Text(ownLinkTitle(link))
        }
        .alert(conflictAlertTitle, isPresented: Binding(get: { model.pendingConflictAction != nil },
                                                         set: { if !$0 { model.pendingConflictAction = nil } }),
               presenting: model.pendingConflictAction) { action in
            Button(conflictConfirmLabel(action),
                   role: action.kind == .replaceOriginal ? nil : .destructive) {
                model.pendingConflictAction = nil
                Task { await model.performConflictAction(action) }
            }
            Button(L10n.t("取消", "Cancel"), role: .cancel) {
                model.pendingConflictAction = nil
            }
        } message: { action in
            Text(conflictAlertMessage(action))
        }
        .alert(L10n.t("清空发送队列？", "Clear the upload queue?"),
               isPresented: $model.pendingClearQueue) {
            Button(L10n.t("清空", "Clear"), role: .destructive) {
                model.clearUploadQueue()
            }
            Button(L10n.t("保留", "Keep"), role: .cancel) {
                model.pendingClearQueue = false
            }
        } message: {
            Text(L10n.t("等待和进行中的上传都会被取消，未完成的分片进度会丢弃。",
                        "Waiting and in-progress uploads will be cancelled and partial upload progress discarded."))
        }
    }

    private var conflictAlertTitle: String {
        guard let action = model.pendingConflictAction else { return "" }
        return action.kind == .replaceOriginal
            ? L10n.t("替换原文件？", "Replace the original?")
            : L10n.t("删除冲突副本？", "Delete the conflict copy?")
    }

    private func conflictConfirmLabel(_ action: PendingConflictAction) -> String {
        action.kind == .replaceOriginal
            ? L10n.t("替换原文件", "Replace Original")
            : L10n.t("删除副本", "Delete Copy")
    }

    private func conflictAlertMessage(_ action: PendingConflictAction) -> String {
        let original = PathRules.originalName(fromConflict: action.record.name) ?? action.record.name
        if action.kind == .replaceOriginal {
            return L10n.t("副本 \(action.record.name) 的内容将覆盖云端的 \(original)，随后副本会被删除。",
                          "The copy \(action.record.name) will overwrite \(original) on the drive, then the copy will be deleted.",
                          "La copie \(action.record.name) va écraser \(original) sur le cloud, puis la copie sera supprimée.")
        }
        return L10n.t("云端副本 \(action.record.name) 将被删除，原文件 \(original) 保持不变。",
                      "The drive copy \(action.record.name) will be deleted; \(original) stays unchanged.",
                      "La copie cloud \(action.record.name) sera supprimée ; \(original) reste inchangé.")
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.tight) {
            HStack(spacing: DesignSpacing.medium) {
                AppIconMark(size: DesignSize.headerTile)
                VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                    Text("bhpan")
                        .font(.headline)
                    Text(accountName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .padding(.horizontal, DesignSpacing.tight)
            .padding(.top, DesignSpacing.tight)
            .padding(.bottom, DesignSpacing.medium)

            ForEach(SettingsSection.allCases) { section in
                sidebarButton(section)
            }

            Spacer(minLength: DesignSpacing.medium)

            Text("v\(model.appVersion)")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.tertiary)
                .padding(.horizontal, DesignSpacing.small)
        }
        .padding(DesignSpacing.medium)
        .frame(width: 190)
        .frame(maxHeight: .infinity, alignment: .top)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    private func sidebarButton(_ section: SettingsSection) -> some View {
        let selected = model.settingsSection == section
        let badge: Int? = section == .transfers && !model.activity.active.isEmpty ? model.activity.active.count : nil
        return Button {
            model.settingsSection = section
        } label: {
            HStack(spacing: DesignSpacing.small) {
                Image(systemName: section.systemName)
                    .font(.system(size: DesignSize.glyphSmall, weight: .medium))
                    .frame(width: DesignSize.sidebarGlyph)
                    .foregroundStyle(selected ? AppTheme.brand : Color.secondary)
                Text(section.title)
                    .font(.callout.weight(selected ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: DesignSpacing.tight)
                if let badge {
                    Text("\(badge)")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(selected ? AppTheme.brand : Color.secondary)
                        .padding(.horizontal, DesignSpacing.tight)
                        .padding(.vertical, DesignSpacing.hair)
                        .background(selected ? DesignPalette.brandTint : DesignPalette.chip, in: Capsule())
                }
            }
            .padding(.horizontal, DesignSpacing.small)
            .padding(.vertical, DesignSpacing.tight)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .foregroundStyle(selected ? AppTheme.brand : Color.primary)
            .nativeHoverHighlight(cornerRadius: DesignRadius.small)
            .background(selected ? DesignPalette.brandTint : Color.clear,
                        in: RoundedRectangle(cornerRadius: DesignRadius.small, style: .continuous))
            .animation(reduceMotion ? nil : DesignMotion.quick, value: selected)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Detail

    private var detail: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.large) {
            PageHeader(title: model.settingsSection.title) {
                headerTrailing
            }
            ScrollView {
                sectionContent
                    .id(model.settingsSection)
                    .transition(sectionTransition)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, DesignSpacing.tight)
            }
            .animation(reduceMotion ? nil : DesignMotion.standard, value: model.settingsSection)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var sectionTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .opacity.combined(with: .scale(scale: 0.985, anchor: .topLeading)),
                removal: .opacity
            )
    }

    @ViewBuilder private var headerTrailing: some View {
        switch model.settingsSection {
        case .overview:
            HStack(spacing: DesignSpacing.small) {
                if let message = model.lastRefreshMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button {
                    Task { await model.refreshEverythingNow() }
                } label: {
                    Label(L10n.t("立即同步", "Sync Now"), systemImage: "arrow.clockwise")
                }
                .nativeButton()
                .controlSize(.small)
            }
        case .transfers:
            if !model.activity.active.isEmpty {
                StatusPill(text: L10n.t("正在传输 \(model.activity.active.count) 项",
                                        "\(model.activity.active.count) transferring",
                                        "\(model.activity.active.count) en cours"),
                           color: AppTheme.brand)
            } else if model.session != nil {
                StatusPill(text: L10n.t("已是最新", "Up to date"), color: AppTheme.good)
            }
        case .sharing:
            Button {
                Task { await model.refreshOwnLinks() }
                model.refreshShareLinks()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .nativeIconButton()
            .controlSize(.small)
            .help(L10n.t("刷新", "Refresh"))
        case .offline, .advanced:
            EmptyView()
        }
    }

    @ViewBuilder private var sectionContent: some View {
        switch model.settingsSection {
        case .overview:
            overviewContent
        case .transfers:
            transfersContent
        case .sharing:
            SharingSettingsContent(model: model)
        case .offline:
            offlineContent
        case .advanced:
            advancedContent
        }
    }

    private var accountName: String {
        if let account = model.session?.account, !account.isEmpty { return account }
        return L10n.t("已登录", "Signed in")
    }

    // MARK: - Overview

    private var overviewContent: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.large) {
            if model.session != nil && !model.domainEnabled && !model.finderBannerDismissed {
                finderSetupBanner
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
            accountCard
            finderCard
            storageCard
        }
        .animation(reduceMotion ? nil : DesignMotion.standard, value: model.domainEnabled)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.finderBannerDismissed)
    }

    private var finderSetupBanner: some View {
        HStack(spacing: DesignSpacing.small) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.warn)
            Text(L10n.t("访达中尚未显示北航云盘。",
                        "bhpan is not showing in Finder yet.",
                        "bhpan n’apparaît pas encore dans le Finder."))
                .font(.callout)
            Spacer(minLength: DesignSpacing.small)
            Button(L10n.t("配置", "Set Up", "Configurer")) {
                model.relaunchFinderSetup()
            }
            .nativeButton()
            .controlSize(.small)
            Button(L10n.t("稍后", "Later", "Plus tard")) {
                model.finderBannerDismissed = true
            }
            .nativeButton()
            .controlSize(.small)
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    private var accountCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "person.fill", tint: AppTheme.brand, size: DesignSize.headerTile)
                VStack(alignment: .leading, spacing: DesignSpacing.tight) {
                    Text(accountName)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    accountStatusPill
                }
                Spacer(minLength: DesignSpacing.small)
                Button(L10n.t("退出登录", "Sign out")) {
                    model.logout()
                }
                .nativeButton()
            }
            if let quota = model.quota, quota.allocated > 0 {
                VStack(alignment: .leading, spacing: DesignSpacing.small) {
                    HStack(alignment: .firstTextBaseline, spacing: DesignSpacing.tight) {
                        Text(Fmt.bytes(quota.used))
                            .font(.title2.weight(.semibold))
                            .monospacedDigit()
                            .nativeNumericTextTransition()
                        Text("/ \(Fmt.bytes(quota.allocated))")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Spacer(minLength: DesignSpacing.small)
                        Text(Fmt.percent(quota.fraction))
                            .font(.callout.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.brand)
                            .nativeNumericTextTransition()
                    }
                    QuotaBar(fraction: quota.fraction)
                }
                .animation(reduceMotion ? nil : DesignMotion.tint, value: quota.used)
            }
            if model.activity.active.isEmpty, let recent = model.activity.recent.first {
                latestTransferLine(recent)
            }
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
        .animation(reduceMotion ? nil : DesignMotion.settle, value: model.activity.recent.first?.id)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.activity.active.count)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.pendingUploadCount)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.sessionExpired)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.lastError != nil)
    }

    @ViewBuilder private var accountStatusPill: some View {
        if model.session != nil {
            if !model.activity.active.isEmpty {
                StatusPill(text: L10n.t("正在传输 \(model.activity.active.count) 项",
                                        "\(model.activity.active.count) transferring",
                                        "\(model.activity.active.count) en cours"),
                           color: AppTheme.brand)
            } else if model.pendingUploadCount > 0 {
                StatusPill(text: L10n.t("\(model.pendingUploadCount) 项等待发送",
                                        "\(model.pendingUploadCount) waiting",
                                        "\(model.pendingUploadCount) en attente"),
                           color: AppTheme.warn)
            } else if model.sessionExpired {
                StatusPill(text: L10n.t("登录已过期", "Session expired"), color: AppTheme.warn)
            } else if model.lastError != nil {
                StatusPill(text: L10n.t("上次操作失败", "Last action failed"), color: DesignPalette.danger)
            } else {
                StatusPill(text: L10n.t("已是最新 · \(Fmt.clock(model.lastCheckedAt))",
                                        "Up to date · \(Fmt.clock(model.lastCheckedAt))",
                                        "À jour · \(Fmt.clock(model.lastCheckedAt))"),
                           color: AppTheme.good)
            }
        }
    }

    private func latestTransferLine(_ record: TransferRecord) -> some View {
        let cancelled = record.cancelled == true
        let ok = record.ok == true
        let color: Color = cancelled ? AppTheme.warn : (ok ? AppTheme.good : DesignPalette.danger)
        return HStack(spacing: DesignSpacing.tight) {
            Image(systemName: cancelled ? "slash.circle.fill" : (ok ? "checkmark.circle.fill" : "xmark.circle.fill"))
                .foregroundStyle(color)
            Text("\(transferStateText(record)) · \(record.name)")
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: DesignSpacing.tight)
            if record.itemIdentifier != nil || record.docid != nil {
                Button {
                    model.revealTransfer(record)
                } label: {
                    Image(systemName: "folder")
                }
                .nativeIconButton()
                .controlSize(.small)
                .help(L10n.t("在 Finder 中显示", "Reveal in Finder"))
            }
            if record.docid != nil {
                Button {
                    model.openTransferWeb(record)
                } label: {
                    Image(systemName: "globe")
                }
                .nativeIconButton()
                .controlSize(.small)
                .help(L10n.t("在网页中打开", "Open in Web"))
            }
            if !ok && !cancelled && model.canRetryTransfer(record) {
                Button {
                    model.retryTransfer(record)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .nativeIconButton()
                .controlSize(.small)
                .help(L10n.t("重试", "Retry"))
            }
            Text(Fmt.relative(record.endedDate ?? record.startedDate))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .font(.callout)
        .help(ok ? record.name : (record.error ?? record.name))
    }

    private func transferNoun(_ record: TransferRecord) -> String {
        record.kind == .download
            ? L10n.t("下载", "Download", "Téléchargement")
            : L10n.t("上传", "Upload", "Envoi")
    }

    private func transferStateText(_ record: TransferRecord) -> String {
        if record.cancelled == true { return L10n.t("已取消", "Cancelled", "Annulé") }
        let noun = transferNoun(record)
        return record.ok == true
            ? L10n.t("\(noun)完成", "\(noun) complete", "\(noun) terminé")
            : L10n.t("\(noun)失败", "\(noun) failed", "\(noun) échoué")
    }

    private var finderCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: model.domainEnabled ? "folder.fill" : "folder",
                         tint: model.domainEnabled ? AppTheme.good : AppTheme.warn,
                         size: DesignSize.headerTile)
                VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                    Text(L10n.t("Finder 位置", "Finder location"))
                        .font(.headline)
                    HStack(spacing: DesignSpacing.tight) {
                        Circle()
                            .fill(model.domainEnabled ? AppTheme.good : AppTheme.warn)
                            .frame(width: DesignSize.statusDot, height: DesignSize.statusDot)
                        Text(model.domainEnabled
                             ? L10n.t("已显示在位置中", "Available under Locations")
                             : L10n.t("未启用", "Not enabled"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: DesignSpacing.small)
                if !model.domainEnabled {
                    Button(L10n.t("打开系统设置", "Open System Settings")) {
                        model.openExtensionsSettings()
                    }
                    .nativeProminentButton(tint: AppTheme.brand)
                }
                Button(L10n.t("在 Finder 中打开", "Open in Finder")) {
                    model.openFinderLocation()
                }
                .nativeButton()
                .disabled(!model.domainEnabled)
            }
            if !model.domainEnabled {
                Text(L10n.t("在「系统设置 → 通用 → 登录项与扩展」中打开 bhpan 的开关，状态会自动更新。",
                            "Turn on bhpan in System Settings → General → Login Items & Extensions; the status updates automatically."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.domainEnabled && model.sidebarCloudStorageVisible == false {
                HStack(spacing: DesignSpacing.small) {
                    Image(systemName: "sidebar.left")
                        .foregroundStyle(AppTheme.warn)
                    Text(L10n.t("访达侧边栏的「云存储」分组未开启，位置不会出现在侧边栏。",
                                "Finder’s “Cloud Storage” sidebar section is off, so this location stays hidden from the sidebar."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: DesignSpacing.small)
                    Button(L10n.t("在访达侧边栏中显示", "Show in Finder Sidebar")) {
                        model.enableFinderSidebarDisplay()
                    }
                    .nativeButton()
                    .controlSize(.small)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
        .animation(reduceMotion ? nil : DesignMotion.standard, value: model.domainEnabled)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.sidebarCloudStorageVisible)
    }

    private var storageCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "internaldrive.fill", tint: AppTheme.brand, size: DesignSize.headerTile)
                Text(L10n.t("存储", "Storage"))
                    .font(.headline)
                Spacer(minLength: DesignSpacing.small)
                if let message = model.cacheClearMessage {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Button(L10n.t("清理已下载缓存", "Clear Downloaded Cache")) {
                    Task { await model.clearDownloadedCache() }
                }
                .nativeButton()
            }
            if let stats = model.cacheStats {
                HStack(spacing: DesignSpacing.medium) {
                    StatTile(title: L10n.t("本机已下载", "Downloaded locally"),
                             value: "\(stats.downloadedFiles) \(L10n.t("个文件", "files")) · \(Fmt.bytes(stats.downloadedBytes))")
                    StatTile(title: L10n.t("已索引条目", "Indexed entries"), value: "\(stats.records)")
                    StatTile(title: L10n.t("元数据缓存", "Metadata cache"), value: Fmt.bytes(stats.metadataBytes))
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            } else {
                HStack(spacing: DesignSpacing.tight) {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("正在统计…", "Measuring…"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .transition(.opacity)
            }
            if let free = model.diskFree, let total = model.diskTotal, total > 0 {
                InfoRow(title: L10n.t("磁盘可用", "Disk free"),
                        value: "\(Fmt.bytes(free)) / \(Fmt.bytes(total))")
            }
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
        .animation(reduceMotion ? nil : DesignMotion.settle, value: model.cacheStats)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.cacheClearMessage)
    }

    // MARK: - Transfers

    private var transfersContent: some View {
        let active = model.activity.active
        let filteredRecent = model.activity.recent.filter { model.transferHistoryFilter.matches($0) }
        let recent = Array(filteredRecent.prefix(20))
        return VStack(alignment: .leading, spacing: DesignSpacing.large) {
            uploadCard
            if active.isEmpty && model.activity.recent.isEmpty && model.conflictCopies.isEmpty {
                EmptyState(systemName: "checkmark.circle",
                           title: L10n.t("全部已是最新", "Everything is up to date"))
                    .frame(maxWidth: .infinity)
                    .nativeGlassCard(cornerRadius: DesignRadius.card)
            } else {
                if !active.isEmpty {
                    VStack(alignment: .leading, spacing: DesignSpacing.medium) {
                        HStack(spacing: DesignSpacing.small) {
                            Text(L10n.t("正在传输", "Transferring"))
                                .font(.headline)
                            CountBadge(text: "\(active.count)")
                            Spacer()
                        }
                        VStack(spacing: DesignSpacing.small) {
                            ForEach(Array(active.enumerated()), id: \.element.id) { index, record in
                                activeTransferRow(record)
                                    .transition(.opacity.combined(with: .move(edge: .top)))
                                if index < active.count - 1 {
                                    Divider().padding(.leading, DesignSize.rowIcon + DesignSpacing.small)
                                }
                            }
                        }
                        .animation(reduceMotion ? nil : DesignMotion.standard, value: active.map(\.id))
                    }
                    .padding(DesignSpacing.large)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nativeGlassCard(cornerRadius: DesignRadius.card)
                }
                if !model.activity.recent.isEmpty {
                    VStack(alignment: .leading, spacing: DesignSpacing.medium) {
                        HStack(spacing: DesignSpacing.small) {
                            Text(L10n.t("最近传输", "Recent"))
                                .font(.headline)
                            CountBadge(text: "\(filteredRecent.count)")
                            Spacer()
                            Picker("", selection: $model.transferHistoryFilter) {
                                ForEach(TransferHistoryFilter.allCases) { filter in
                                    Text(filter.title).tag(filter)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.segmented)
                            .frame(width: 260)
                            Button {
                                model.clearTransferHistory()
                            } label: {
                                Image(systemName: "trash")
                            }
                            .nativeIconButton()
                            .controlSize(.small)
                            .help(L10n.t("清空历史", "Clear history"))
                        }
                        if recent.isEmpty {
                            Text(L10n.t("没有匹配的记录", "No matching transfers"))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, DesignSpacing.small)
                                .transition(.opacity)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(recent.enumerated()), id: \.element.id) { index, record in
                                    recentTransferRow(record)
                                        .transition(.opacity.combined(with: .move(edge: .top)))
                                    if index < recent.count - 1 {
                                        Divider().padding(.leading, DesignSize.rowIcon + DesignSpacing.small)
                                    }
                                }
                            }
                            .animation(reduceMotion ? nil : DesignMotion.settle, value: recent.map(\.id))
                        }
                    }
                    .padding(DesignSpacing.large)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nativeGlassCard(cornerRadius: DesignRadius.card)
                    .animation(reduceMotion ? nil : DesignMotion.fade, value: model.transferHistoryFilter)
                }
            }
            if !model.conflictCopies.isEmpty || model.conflictMessage != nil {
                conflictCopiesCard
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(reduceMotion ? nil : DesignMotion.standard, value: model.conflictCopies.map(\.id))
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.conflictMessage)
    }

    private var uploadCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "arrow.up.circle.fill", tint: AppTheme.good, size: DesignSize.headerTile)
                VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                    Text(L10n.t("发送文件", "Send files"))
                        .font(.headline)
                    HStack(spacing: DesignSpacing.tight) {
                        Text(L10n.t("目标", "To"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if model.libraries.isEmpty {
                            Text(L10n.t("未找到文档库", "No library available"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Picker("", selection: Binding(get: { model.uploadDestination?.id },
                                                           set: { model.setUploadDestination($0) })) {
                                ForEach(model.libraries) { library in
                                    Text("\(library.category.folderName) · \(library.name)").tag(Optional(library.id))
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .frame(maxWidth: 280, alignment: .leading)
                        }
                    }
                }
                Spacer(minLength: DesignSpacing.small)
                Button(L10n.t("选择文件…", "Files…")) {
                    model.chooseAndUpload()
                }
                .nativeButton()
                Button(L10n.t("选择文件夹…", "Folder…")) {
                    model.chooseAndUploadFolder()
                }
                .nativeButton()
            }
            if !model.uploadQueue.isEmpty {
                HStack(spacing: DesignSpacing.small) {
                    Text(L10n.t("发送队列", "Upload queue"))
                        .font(.subheadline.weight(.semibold))
                    CountBadge(text: "\(model.uploadQueue.count)")
                    if model.uploadQueuePaused {
                        StatusPill(text: L10n.t("已暂停", "Paused"), color: AppTheme.warn)
                    }
                    Spacer()
                    Button {
                        model.toggleUploadQueuePause()
                    } label: {
                        Label(model.uploadQueuePaused ? L10n.t("继续", "Resume") : L10n.t("暂停全部", "Pause All"),
                              systemImage: model.uploadQueuePaused ? "play.fill" : "pause.fill")
                    }
                    .nativeButton()
                    .controlSize(.small)
                    .disabled(model.pendingUploadCount == 0 && model.activity.active.isEmpty && !model.uploadQueuePaused)
                    if model.uploadQueue.contains(where: { $0.state.isFinished }) {
                        Button(L10n.t("清除已完成", "Clear Finished")) {
                            model.clearFinishedQueueItems()
                        }
                        .nativeButton()
                        .controlSize(.small)
                    }
                    Button(L10n.t("清空队列…", "Clear Queue…"), role: .destructive) {
                        model.requestClearUploadQueue()
                    }
                    .nativeButton()
                    .controlSize(.small)
                }
                VStack(spacing: 0) {
                    ForEach(Array(model.uploadQueue.enumerated()), id: \.element.id) { index, item in
                        uploadQueueRow(item)
                        if index < model.uploadQueue.count - 1 {
                            Divider().padding(.leading, DesignSize.rowIcon + DesignSpacing.small)
                        }
                    }
                }
            }
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
        .animation(reduceMotion ? nil : DesignMotion.standard, value: model.uploadQueue)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.uploadQueuePaused)
    }

    private func uploadQueueRow(_ item: UploadQueueItem) -> some View {
        let waiting = item.state == .waiting
        return HStack(spacing: DesignSpacing.small) {
            Image(systemName: queueIcon(item.state))
                .font(.system(size: DesignSize.glyphMedium))
                .foregroundStyle(queueColor(item.state))
                .frame(width: DesignSize.rowIcon)
            VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                Text(item.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: DesignSpacing.tight) {
                    Text(queueStateText(item))
                        .foregroundStyle(queueStateIsError(item.state) ? DesignPalette.danger : .secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if item.size > 0 {
                        Text("· \(Fmt.bytes(item.size))")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                .font(.caption)
                if item.state == .uploading, item.size > 0 {
                    ProgressView(value: min(Double(item.bytesDone), Double(item.size)), total: Double(item.size))
                        .progressViewStyle(.linear)
                        .frame(maxWidth: 240)
                        .animation(reduceMotion ? nil : DesignMotion.tint, value: item.bytesDone)
                }
            }
            Spacer(minLength: DesignSpacing.small)
            if waiting {
                Button {
                    model.moveQueueItem(item.id, up: true)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .nativeIconButton()
                .controlSize(.small)
                .help(L10n.t("上移", "Move up"))
                Button {
                    model.moveQueueItem(item.id, up: false)
                } label: {
                    Image(systemName: "arrow.down")
                }
                .nativeIconButton()
                .controlSize(.small)
                .help(L10n.t("下移", "Move down"))
            }
            if item.state == .uploading || waiting {
                Button(L10n.t("取消", "Cancel")) {
                    model.cancelQueueItem(item.id)
                }
                .nativeButton()
                .controlSize(.small)
            }
            if item.state.isFinished {
                if case .failed = item.state {
                    Button(L10n.t("重试", "Retry")) {
                        model.retryQueueItem(item.id)
                    }
                    .nativeButton()
                    .controlSize(.small)
                } else if case .cancelled = item.state {
                    Button(L10n.t("重试", "Retry")) {
                        model.retryQueueItem(item.id)
                    }
                    .nativeButton()
                    .controlSize(.small)
                }
                Button(L10n.t("移除", "Remove")) {
                    model.removeQueueItem(item.id)
                }
                .nativeButton()
                .controlSize(.small)
            }
        }
        .padding(.vertical, DesignSpacing.small)
    }

    private func queueIcon(_ state: UploadItemState) -> String {
        switch state {
        case .waiting: return "clock"
        case .uploading: return "arrow.up.circle.fill"
        case .done: return "checkmark.circle.fill"
        case .failed: return "xmark.circle.fill"
        case .cancelled: return "slash.circle"
        }
    }

    private func queueColor(_ state: UploadItemState) -> Color {
        switch state {
        case .waiting: return AppTheme.warn
        case .uploading, .done: return AppTheme.good
        case .failed: return DesignPalette.danger
        case .cancelled: return AppTheme.warn
        }
    }

    private func queueStateIsError(_ state: UploadItemState) -> Bool {
        if case .failed = state { return true }
        return false
    }

    private func queueStateText(_ item: UploadQueueItem) -> String {
        switch item.state {
        case .waiting: return L10n.t("等待中", "Waiting")
        case .uploading:
            if item.size > 0 {
                return "\(Fmt.percent(min(1, Double(item.bytesDone) / Double(item.size))))"
            }
            return L10n.t("上传中", "Uploading")
        case .done: return L10n.t("完成", "Done")
        case .failed(let message): return message
        case .cancelled: return L10n.t("已取消", "Cancelled")
        }
    }

    private var conflictCopiesCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.small) {
                Text(L10n.t("冲突副本", "Conflict copies"))
                    .font(.headline)
                CountBadge(text: "\(model.conflictCopies.count)")
                Spacer()
                if let message = model.conflictMessage {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
            if model.conflictCopies.isEmpty, let message = model.conflictMessage {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if !model.conflictCopies.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(model.conflictCopies.prefix(8).enumerated()), id: \.element.id) { index, record in
                        HStack(spacing: DesignSpacing.small) {
                            Image(systemName: "doc.on.doc")
                                .foregroundStyle(AppTheme.warn)
                                .frame(width: DesignSize.rowIcon)
                            VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                                Text(record.name)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                if let original = PathRules.originalName(fromConflict: record.name) {
                                    Text(L10n.t("原文件：\(original)", "Original: \(original)", "Original : \(original)"))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            Spacer(minLength: DesignSpacing.small)
                            if model.conflictBusyID == record.id {
                                ProgressView().controlSize(.small)
                            } else {
                                Button(L10n.t("打开两个", "Open Both")) {
                                    model.revealConflictPair(record)
                                }
                                .nativeButton()
                                .controlSize(.small)
                                Button(L10n.t("用副本替换…", "Replace Original…")) {
                                    model.requestConflictAction(record, kind: .replaceOriginal)
                                }
                                .nativeButton()
                                .controlSize(.small)
                                Button(L10n.t("删除副本…", "Delete Copy…")) {
                                    model.requestConflictAction(record, kind: .deleteCopy)
                                }
                                .nativeButton()
                                .controlSize(.small)
                            }
                        }
                        .padding(.vertical, DesignSpacing.small)
                        if index < min(model.conflictCopies.count, 8) - 1 {
                            Divider().padding(.leading, DesignSize.rowIcon + DesignSpacing.small)
                        }
                    }
                }
            }
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    private func activeTransferRow(_ record: TransferRecord) -> some View {
        HStack(spacing: DesignSpacing.small) {
            Image(systemName: record.kind == .download ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                .font(.system(size: DesignSize.glyphLarge))
                .foregroundStyle(record.kind == .download ? AppTheme.brand : AppTheme.good)
                .frame(width: DesignSize.rowIcon)
            VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                Text(record.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let done = record.bytesDone, record.size > 0 {
                    Text("\(Fmt.bytes(done)) / \(Fmt.bytes(record.size))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else if record.size > 0 {
                    Text(Fmt.bytes(record.size))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Spacer(minLength: DesignSpacing.small)
            if let done = record.bytesDone, record.size > 0 {
                ProgressView(value: min(Double(done), Double(record.size)), total: Double(record.size))
                    .frame(width: DesignSize.progressBar)
                    .animation(reduceMotion ? nil : DesignMotion.tint, value: done)
                Text(Fmt.percent(min(1, Double(done) / Double(record.size))))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .nativeNumericTextTransition()
            }
            if model.cancellingTransferIDs.contains(record.id) {
                HStack(spacing: DesignSpacing.tight) {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("取消中…", "Cancelling…"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } else {
                Button(L10n.t("取消", "Cancel")) {
                    model.cancelTransfer(record)
                }
                .nativeButton()
                .controlSize(.small)
            }
        }
        .padding(.vertical, DesignSpacing.hair)
    }

    private func recentTransferRow(_ record: TransferRecord) -> some View {
        let cancelled = record.cancelled == true
        let ok = record.ok == true
        let ended = record.endedDate ?? record.startedDate
        return HStack(spacing: DesignSpacing.small) {
            Image(systemName: record.kind == .download ? "arrow.down.circle" : "arrow.up.circle")
                .font(.system(size: DesignSize.glyphMedium))
                .foregroundStyle(AppTheme.brand)
                .frame(width: DesignSize.rowIcon)
            VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                Text(record.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: DesignSpacing.tight) {
                    Image(systemName: cancelled ? "slash.circle" : (ok ? "checkmark.circle.fill" : "xmark.circle.fill"))
                        .foregroundStyle(cancelled ? AppTheme.warn : (ok ? AppTheme.good : DesignPalette.danger))
                    Text(transferStateText(record))
                        .foregroundStyle(cancelled ? AppTheme.warn : (ok ? Color.secondary : DesignPalette.danger))
                    Text("· \(Fmt.relative(ended))")
                        .foregroundStyle(.secondary)
                    if !ok && !cancelled, let error = record.error, !error.isEmpty {
                        Text("— \(error)")
                            .foregroundStyle(DesignPalette.danger)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .font(.caption)
            }
            Spacer(minLength: DesignSpacing.small)
            if record.size > 0 {
                Text(Fmt.bytes(record.size))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if record.itemIdentifier != nil || record.docid != nil {
                Button(L10n.t("显示", "Show")) {
                    model.revealTransfer(record)
                }
                .nativeButton()
                .controlSize(.small)
            }
            if record.docid != nil {
                Button {
                    model.openTransferWeb(record)
                } label: {
                    Image(systemName: "globe")
                }
                .nativeIconButton()
                .controlSize(.small)
                .help(L10n.t("在网页中打开", "Open in Web"))
            }
            if !cancelled && !ok && model.canRetryTransfer(record) {
                Button(L10n.t("重试", "Retry")) {
                    model.retryTransfer(record)
                }
                .nativeButton()
                .controlSize(.small)
            }
        }
        .padding(.vertical, DesignSpacing.small)
        .help(Fmt.dateTime(ended))
    }

    // MARK: - Offline & Favorites

    private var offlineContent: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.large) {
            offlineCard
            favoritesCard
        }
    }

    private var offlineCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "arrow.down.circle.fill", tint: AppTheme.brand, size: DesignSize.headerTile)
                VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                    Text(L10n.t("离线内容", "Offline"))
                        .font(.headline)
                    if !model.pins.isEmpty {
                        Text("\(model.offlineFiles) \(L10n.t("个文件", "files")) · \(Fmt.bytes(model.offlineBytes))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                Spacer(minLength: DesignSpacing.small)
                Button(L10n.t("在 Finder 中选择离线内容…", "Choose Offline Items in Finder…")) {
                    model.openFinderLocation()
                }
                .nativeButton()
            }
            if model.pins.isEmpty {
                EmptyState(systemName: "arrow.down.circle",
                           title: L10n.t("在 Finder 中右键项目选择「离线可用」",
                                         "Right-click an item in Finder and choose Keep Offline"))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(model.pins.enumerated()), id: \.element.id) { index, pin in
                        HStack(spacing: DesignSpacing.small) {
                            Image(systemName: pin.isDir ? "folder.fill" : "doc.fill")
                                .foregroundStyle(AppTheme.brand)
                                .frame(width: DesignSize.rowIcon)
                            Text(pin.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: DesignSpacing.small)
                            Button(L10n.t("显示", "Show")) {
                                model.revealPin(pin)
                            }
                            .nativeButton()
                            .controlSize(.small)
                            Button(L10n.t("取消离线", "Remove Offline")) {
                                model.removePin(pin)
                            }
                            .nativeButton()
                            .controlSize(.small)
                        }
                        .padding(.vertical, DesignSpacing.small)
                        if index < model.pins.count - 1 {
                            Divider().padding(.leading, DesignSize.rowIcon + DesignSpacing.small)
                        }
                    }
                }
            }
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    private var favoritesCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "star.fill", tint: AppTheme.warn, size: DesignSize.headerTile)
                Text(L10n.t("收藏", "Favorites"))
                    .font(.headline)
                if !model.favorites.isEmpty {
                    CountBadge(text: "\(model.favorites.count)")
                }
                Spacer()
            }
            if model.favorites.isEmpty {
                EmptyState(systemName: "star",
                           title: L10n.t("在 Finder 中右键项目选择「添加到收藏」",
                                         "Right-click an item in Finder and choose Add to Favorites"))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(model.favorites.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: DesignSpacing.small) {
                            Image(systemName: item.isDir ? "folder.fill" : "doc.fill")
                                .foregroundStyle(AppTheme.brand)
                                .frame(width: DesignSize.rowIcon)
                            Button(item.name) {
                                model.revealFavorite(item)
                            }
                            .buttonStyle(.plain)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(L10n.t("在 Finder 中显示", "Reveal in Finder"))
                            Spacer(minLength: DesignSpacing.small)
                            Button(L10n.t("移除", "Remove")) {
                                model.removeFavorite(item)
                            }
                            .nativeButton()
                            .controlSize(.small)
                        }
                        .padding(.vertical, DesignSpacing.small)
                        if index < model.favorites.count - 1 {
                            Divider().padding(.leading, DesignSize.rowIcon + DesignSpacing.small)
                        }
                    }
                }
            }
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    // MARK: - Advanced

    private var advancedContent: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.large) {
            behaviorCard
            mirrorCard
            diagnosticsCard
            languageCard
            aboutCard
        }
    }

    private var behaviorCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "keyboard", tint: AppTheme.brand, size: DesignSize.headerTile)
                Text(L10n.t("行为与快捷键", "Behavior & Hotkey"))
                    .font(.headline)
                Spacer()
            }
            HStack(spacing: DesignSpacing.small) {
                Text(L10n.t("全局快捷键（打开/关闭菜单）", "Global hotkey (toggle menu)"))
                Spacer()
                Picker("", selection: Binding(get: { model.config.hotkey }, set: { model.setHotkey($0) })) {
                    Text(L10n.t("关闭", "Off")).tag("off")
                    Text("⌥⌘B").tag("opt+cmd+b")
                    Text("⌥⌘Espace").tag("opt+cmd+space")
                    Text("⌃⌘B").tag("ctrl+cmd+b")
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(maxWidth: 180)
            }
            Toggle(isOn: Binding(get: { model.config.completionSound }, set: { model.setCompletionSound($0) })) {
                Text(L10n.t("传输完成时播放提示音", "Play a sound when a transfer finishes"))
            }
            .toggleStyle(.checkbox)
            HStack {
                Text(L10n.t("配置引导", "Setup assistant", "Assistant de configuration"))
                Spacer()
                Button(L10n.t("重新运行…", "Run Again…", "Relancer…")) {
                    model.relaunchOnboarding()
                }
                .nativeButton()
                .controlSize(.small)
            }
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    private var diagnosticsCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "stethoscope", tint: AppTheme.brand, size: DesignSize.headerTile)
                Text(L10n.t("诊断测试", "Diagnostics"))
                    .font(.headline)
                Spacer()
                if let running = model.runningDiagnostic {
                    HStack(spacing: DesignSpacing.tight) {
                        ProgressView().controlSize(.small)
                        Text(running)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            HStack(spacing: DesignSpacing.small) {
                Button(L10n.t("测试连接", "Test Connection")) {
                    model.runConnectionTest()
                }
                .nativeButton()
                .controlSize(.small)
                .disabled(model.runningDiagnostic != nil || model.session == nil)
                Button(L10n.t("测试上传 1 MB", "Test 1 MB Upload")) {
                    model.runUploadDiagnostic()
                }
                .nativeButton()
                .controlSize(.small)
                .disabled(model.runningDiagnostic != nil || model.session == nil)
                Button(L10n.t("检查 Finder 扩展", "Check Finder Extension")) {
                    model.runExtensionDiagnostic()
                }
                .nativeButton()
                .controlSize(.small)
                .disabled(model.runningDiagnostic != nil)
            }
            if !model.diagnostics.isEmpty {
                VStack(alignment: .leading, spacing: DesignSpacing.tight) {
                    ForEach(model.diagnostics.prefix(4)) { result in
                        HStack(alignment: .firstTextBaseline, spacing: DesignSpacing.tight) {
                            Image(systemName: result.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(result.ok ? AppTheme.good : DesignPalette.danger)
                            Text(result.title)
                                .font(.callout.weight(.medium))
                            Text(result.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .truncationMode(.tail)
                            Spacer(minLength: 0)
                            Text(Fmt.clock(result.date))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .monospacedDigit()
                        }
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .animation(reduceMotion ? nil : DesignMotion.settle, value: model.diagnostics)
            }
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.runningDiagnostic)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.diagnosticsMessage)
    }

    private var mirrorCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "arrow.triangle.2.circlepath", tint: AppTheme.brand, size: DesignSize.headerTile)
                Text(L10n.t("本地镜像", "Local mirror"))
                    .font(.headline)
                Spacer()
            }
            Toggle(isOn: Binding(get: { model.config.mirrorEnabled }, set: { model.setMirrorEnabled($0) })) {
                Text(L10n.t("将文档库同时同步到本地文件夹", "Also mirror libraries to a local folder"))
            }
            .toggleStyle(.checkbox)
            if model.config.mirrorEnabled {
                HStack(spacing: DesignSpacing.small) {
                    TextField(L10n.t("本地文件夹", "Local folder"), text: $model.localRootText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { model.setLocalRoot(model.localRootText) }
                    Button(L10n.t("选择…", "Choose…")) {
                        model.chooseFolder()
                    }
                    .nativeButton()
                    Button(L10n.t("打开", "Open")) {
                        model.openSyncFolder()
                    }
                    .nativeButton()
                }
            }
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    private var languageCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "globe", tint: AppTheme.brand, size: DesignSize.headerTile)
                Text(L10n.t("语言", "Language"))
                    .font(.headline)
                Spacer()
            }
            Picker("", selection: Binding(get: { model.config.language }, set: { model.setLanguage($0) })) {
                ForEach(AppLanguage.allCases, id: \.rawValue) { language in
                    Text(language.title).tag(language.rawValue)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: 320)
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "info.circle.fill", tint: AppTheme.brand, size: DesignSize.headerTile)
                Text(L10n.t("关于", "About"))
                    .font(.headline)
                Spacer()
            }
            InfoRow(title: L10n.t("版本", "Version"), value: model.appVersion)
            if let session = model.session {
                InfoRow(title: L10n.t("登录令牌有效至", "Session valid until"),
                        value: Fmt.dateTime(session.expiresAt))
            }
            HStack(spacing: DesignSpacing.small) {
                Button(L10n.t("导出诊断报告", "Export Diagnostics")) {
                    model.exportDiagnostics()
                }
                .nativeButton()
                .controlSize(.small)
                if let message = model.diagnosticsMessage {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    // MARK: - Own link helpers (alert message)

    private func ownLinkTitle(_ link: OwnedShareLink) -> String {
        if !link.title.isEmpty { return link.title }
        if let path = link.path, let last = path.split(separator: "/").last { return String(last) }
        return link.id
    }
}
