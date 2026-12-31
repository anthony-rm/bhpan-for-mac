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

    var body: some View {
        ZStack {
            AppBackdrop()
            HStack(spacing: DesignSpacing.wide) {
                sidebar
                detail
            }
            .padding(.top, DesignSpacing.chromeTop)
            .padding(.horizontal, DesignSpacing.windowEdge)
            .padding(.bottom, DesignSpacing.windowBottom)
        }
        .frame(minWidth: 900, minHeight: 620)
        .tint(AppTheme.brand)
        .onAppear {
            model.refreshDomainStatus()
            model.refreshShareLinks()
            model.refreshExtensionState()
            Task {
                await model.refreshQuota()
                await model.refreshCacheStats()
                await model.refreshOwnLinks()
                model.refreshDiskSpace()
            }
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
    }

    // MARK: - Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.tight) {
            HStack(spacing: DesignSpacing.medium) {
                AppIconMark(size: DesignSize.headerTile)
                VStack(alignment: .leading, spacing: DesignSpacing.hairline) {
                    Text("bhpan")
                        .font(.headline)
                    Text(accountName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            .padding(.horizontal, DesignSpacing.compact)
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
                .padding(.horizontal, DesignSpacing.base)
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
            HStack(spacing: DesignSpacing.base) {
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
                        .padding(.horizontal, DesignSpacing.compact)
                        .padding(.vertical, DesignSpacing.hairline)
                        .background(selected ? DesignPalette.brandTint : DesignPalette.chip, in: Capsule())
                }
            }
            .padding(.horizontal, DesignSpacing.base)
            .padding(.vertical, DesignSpacing.compact)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .foregroundStyle(selected ? AppTheme.brand : Color.primary)
            .background(selected ? DesignPalette.brandTint : Color.clear,
                        in: RoundedRectangle(cornerRadius: DesignRadius.row, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Detail

    private var detail: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.wide) {
            PageHeader(title: model.settingsSection.title) {
                headerTrailing
            }
            ScrollView {
                sectionContent
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, DesignSpacing.compact)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private var headerTrailing: some View {
        switch model.settingsSection {
        case .overview:
            Button {
                refreshOverview()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .nativeIconButton()
            .controlSize(.small)
            .help(L10n.t("刷新", "Refresh"))
        case .transfers:
            if !model.activity.active.isEmpty {
                StatusPill(text: L10n.t("正在传输 \(model.activity.active.count) 项", "\(model.activity.active.count) transferring"),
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

    private func refreshOverview() {
        model.refreshDomainStatus()
        model.refreshExtensionState()
        model.signalFinderRefresh()
        Task {
            await model.refreshQuota()
            await model.refreshCacheStats()
            await model.refreshOwnLinks()
            model.refreshDiskSpace()
        }
    }

    private var accountName: String {
        if let account = model.session?.account, !account.isEmpty { return account }
        return L10n.t("已登录", "Signed in")
    }

    // MARK: - Overview

    private var overviewContent: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.wide) {
            accountCard
            finderCard
            storageCard
        }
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
                Spacer(minLength: DesignSpacing.base)
                Button(L10n.t("退出登录", "Sign out")) {
                    model.logout()
                }
                .nativeButton()
            }
            if let quota = model.quota, quota.allocated > 0 {
                VStack(alignment: .leading, spacing: DesignSpacing.base) {
                    HStack(alignment: .firstTextBaseline, spacing: DesignSpacing.compact) {
                        Text(Fmt.bytes(quota.used))
                            .font(.title2.weight(.semibold))
                            .monospacedDigit()
                        Text("/ \(Fmt.bytes(quota.allocated))")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Spacer(minLength: DesignSpacing.base)
                        Text(Fmt.percent(quota.fraction))
                            .font(.callout.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(AppTheme.brand)
                    }
                    QuotaBar(fraction: quota.fraction)
                }
            }
            if model.activity.active.isEmpty, let recent = model.activity.recent.first {
                latestTransferLine(recent)
            }
        }
        .padding(DesignSpacing.wide)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    @ViewBuilder private var accountStatusPill: some View {
        if model.session != nil {
            if !model.activity.active.isEmpty {
                StatusPill(text: L10n.t("正在传输 \(model.activity.active.count) 项",
                                        "\(model.activity.active.count) transferring"),
                           color: AppTheme.brand)
            } else if model.sessionExpired {
                StatusPill(text: L10n.t("登录已过期", "Session expired"), color: AppTheme.warn)
            } else if model.lastError != nil {
                StatusPill(text: L10n.t("上次操作失败", "Last action failed"), color: DesignPalette.danger)
            } else {
                StatusPill(text: L10n.t("已是最新 · \(Fmt.clock(model.lastCheckedAt))",
                                        "Up to date · \(Fmt.clock(model.lastCheckedAt))"),
                           color: AppTheme.good)
            }
        }
    }

    private func latestTransferLine(_ record: TransferRecord) -> some View {
        let cancelled = record.cancelled == true
        let ok = record.ok == true
        let color: Color = cancelled ? AppTheme.warn : (ok ? AppTheme.good : DesignPalette.danger)
        return HStack(spacing: DesignSpacing.compact) {
            Image(systemName: cancelled ? "slash.circle.fill" : (ok ? "checkmark.circle.fill" : "xmark.circle.fill"))
                .foregroundStyle(color)
            Text("\(transferStateText(record)) · \(record.name)")
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: DesignSpacing.base)
            Text(Fmt.relative(record.endedDate ?? record.startedDate))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .font(.callout)
        .help(ok ? record.name : (record.error ?? record.name))
    }

    private func transferNoun(_ record: TransferRecord) -> String {
        record.kind == .download ? L10n.t("下载", "Download") : L10n.t("上传", "Upload")
    }

    private func transferStateText(_ record: TransferRecord) -> String {
        if record.cancelled == true { return L10n.t("已取消", "Cancelled") }
        let noun = transferNoun(record)
        return record.ok == true
            ? L10n.t("\(noun)完成", "\(noun) complete")
            : L10n.t("\(noun)失败", "\(noun) failed")
    }

    private var finderCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: model.domainEnabled ? "folder.fill" : "folder",
                         tint: model.domainEnabled ? AppTheme.good : AppTheme.warn,
                         size: DesignSize.headerTile)
                VStack(alignment: .leading, spacing: DesignSpacing.hairline) {
                    Text(L10n.t("Finder 位置", "Finder location"))
                        .font(.headline)
                    HStack(spacing: DesignSpacing.compact) {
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
                Spacer(minLength: DesignSpacing.base)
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
                HStack(spacing: DesignSpacing.base) {
                    Image(systemName: "sidebar.left")
                        .foregroundStyle(AppTheme.warn)
                    Text(L10n.t("访达侧边栏的「云存储」分组未开启，位置不会出现在侧边栏。",
                                "Finder’s “Cloud Storage” sidebar section is off, so this location stays hidden from the sidebar."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: DesignSpacing.base)
                    Button(L10n.t("在访达侧边栏中显示", "Show in Finder Sidebar")) {
                        model.enableFinderSidebarDisplay()
                    }
                    .nativeButton()
                    .controlSize(.small)
                }
            }
        }
        .padding(DesignSpacing.wide)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    private var storageCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "internaldrive.fill", tint: AppTheme.brand, size: DesignSize.headerTile)
                Text(L10n.t("存储", "Storage"))
                    .font(.headline)
                Spacer(minLength: DesignSpacing.base)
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
            } else {
                HStack(spacing: DesignSpacing.compact) {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("正在统计…", "Measuring…"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            if let free = model.diskFree, let total = model.diskTotal, total > 0 {
                InfoRow(title: L10n.t("磁盘可用", "Disk free"),
                        value: "\(Fmt.bytes(free)) / \(Fmt.bytes(total))")
            }
        }
        .padding(DesignSpacing.wide)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    // MARK: - Transfers

    private var transfersContent: some View {
        let active = model.activity.active
        let recent = Array(model.activity.recent.prefix(10))
        return VStack(alignment: .leading, spacing: DesignSpacing.wide) {
            if active.isEmpty && recent.isEmpty {
                EmptyState(systemName: "checkmark.circle",
                           title: L10n.t("全部已是最新", "Everything is up to date"))
                    .frame(maxWidth: .infinity)
                    .nativeGlassCard(cornerRadius: DesignRadius.card)
            } else {
                if !active.isEmpty {
                    VStack(alignment: .leading, spacing: DesignSpacing.medium) {
                        HStack(spacing: DesignSpacing.base) {
                            Text(L10n.t("正在传输", "Transferring"))
                                .font(.headline)
                            CountBadge(text: "\(active.count)")
                            Spacer()
                        }
                        VStack(spacing: DesignSpacing.base) {
                            ForEach(Array(active.enumerated()), id: \.element.id) { index, record in
                                activeTransferRow(record)
                                if index < active.count - 1 {
                                    Divider().padding(.leading, DesignSize.rowIcon + DesignSpacing.base)
                                }
                            }
                        }
                    }
                    .padding(DesignSpacing.wide)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nativeGlassCard(cornerRadius: DesignRadius.card)
                }
                if !recent.isEmpty {
                    VStack(alignment: .leading, spacing: DesignSpacing.medium) {
                        HStack(spacing: DesignSpacing.base) {
                            Text(L10n.t("最近传输", "Recent"))
                                .font(.headline)
                            CountBadge(text: "\(recent.count)")
                            Spacer()
                        }
                        VStack(spacing: 0) {
                            ForEach(Array(recent.enumerated()), id: \.element.id) { index, record in
                                recentTransferRow(record)
                                if index < recent.count - 1 {
                                    Divider().padding(.leading, DesignSize.rowIcon + DesignSpacing.base)
                                }
                            }
                        }
                    }
                    .padding(DesignSpacing.wide)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nativeGlassCard(cornerRadius: DesignRadius.card)
                }
            }
            if !model.conflictCopies.isEmpty {
                conflictCopiesCard
            }
        }
    }

    private var conflictCopiesCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.base) {
                Text(L10n.t("冲突副本", "Conflict copies"))
                    .font(.headline)
                CountBadge(text: "\(model.conflictCopies.count)")
                Spacer()
            }
            VStack(spacing: 0) {
                ForEach(Array(model.conflictCopies.prefix(8).enumerated()), id: \.element.id) { index, record in
                    HStack(spacing: DesignSpacing.base) {
                        Image(systemName: "doc.on.doc")
                            .foregroundStyle(AppTheme.warn)
                            .frame(width: DesignSize.rowIcon)
                        Text(record.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: DesignSpacing.base)
                        Button(L10n.t("显示", "Show")) {
                            model.revealConflictCopy(record)
                        }
                        .nativeButton()
                        .controlSize(.small)
                    }
                    .padding(.vertical, DesignSpacing.base)
                    if index < min(model.conflictCopies.count, 8) - 1 {
                        Divider().padding(.leading, DesignSize.rowIcon + DesignSpacing.base)
                    }
                }
            }
        }
        .padding(DesignSpacing.wide)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    private func activeTransferRow(_ record: TransferRecord) -> some View {
        HStack(spacing: DesignSpacing.base) {
            Image(systemName: record.kind == .download ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                .font(.system(size: DesignSize.glyphLarge))
                .foregroundStyle(record.kind == .download ? AppTheme.brand : AppTheme.good)
                .frame(width: DesignSize.rowIcon)
            VStack(alignment: .leading, spacing: DesignSpacing.hairline) {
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
            Spacer(minLength: DesignSpacing.base)
            if let done = record.bytesDone, record.size > 0 {
                ProgressView(value: min(Double(done), Double(record.size)), total: Double(record.size))
                    .frame(width: DesignSize.progressBar)
                Text(Fmt.percent(min(1, Double(done) / Double(record.size))))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if model.cancellingTransferIDs.contains(record.id) {
                HStack(spacing: DesignSpacing.compact) {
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
        .padding(.vertical, DesignSpacing.hairline)
    }

    private func recentTransferRow(_ record: TransferRecord) -> some View {
        let cancelled = record.cancelled == true
        let ok = record.ok == true
        let ended = record.endedDate ?? record.startedDate
        return HStack(spacing: DesignSpacing.base) {
            Image(systemName: record.kind == .download ? "arrow.down.circle" : "arrow.up.circle")
                .font(.system(size: DesignSize.glyphMedium))
                .foregroundStyle(AppTheme.brand)
                .frame(width: DesignSize.rowIcon)
            VStack(alignment: .leading, spacing: DesignSpacing.hairline) {
                Text(record.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: DesignSpacing.compact) {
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
            Spacer(minLength: DesignSpacing.base)
            if record.size > 0 {
                Text(Fmt.bytes(record.size))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            if record.itemIdentifier != nil {
                Button(L10n.t("显示", "Show")) {
                    model.revealTransfer(record)
                }
                .nativeButton()
                .controlSize(.small)
            }
            if record.kind == .download && !cancelled && !ok && record.itemIdentifier != nil {
                Button(L10n.t("重试", "Retry")) {
                    model.retryTransfer(record)
                }
                .nativeButton()
                .controlSize(.small)
            }
        }
        .padding(.vertical, DesignSpacing.base)
        .help(Fmt.dateTime(ended))
    }

    // MARK: - Offline & Favorites

    private var offlineContent: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.wide) {
            offlineCard
            favoritesCard
        }
    }

    private var offlineCard: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "arrow.down.circle.fill", tint: AppTheme.brand, size: DesignSize.headerTile)
                VStack(alignment: .leading, spacing: DesignSpacing.hairline) {
                    Text(L10n.t("离线内容", "Offline"))
                        .font(.headline)
                    if !model.pins.isEmpty {
                        Text("\(model.offlineFiles) \(L10n.t("个文件", "files")) · \(Fmt.bytes(model.offlineBytes))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                Spacer(minLength: DesignSpacing.base)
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
                        HStack(spacing: DesignSpacing.base) {
                            Image(systemName: pin.isDir ? "folder.fill" : "doc.fill")
                                .foregroundStyle(AppTheme.brand)
                                .frame(width: DesignSize.rowIcon)
                            Text(pin.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: DesignSpacing.base)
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
                        .padding(.vertical, DesignSpacing.base)
                        if index < model.pins.count - 1 {
                            Divider().padding(.leading, DesignSize.rowIcon + DesignSpacing.base)
                        }
                    }
                }
            }
        }
        .padding(DesignSpacing.wide)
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
                        HStack(spacing: DesignSpacing.base) {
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
                            Spacer(minLength: DesignSpacing.base)
                            Button(L10n.t("移除", "Remove")) {
                                model.removeFavorite(item)
                            }
                            .nativeButton()
                            .controlSize(.small)
                        }
                        .padding(.vertical, DesignSpacing.base)
                        if index < model.favorites.count - 1 {
                            Divider().padding(.leading, DesignSize.rowIcon + DesignSpacing.base)
                        }
                    }
                }
            }
        }
        .padding(DesignSpacing.wide)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    // MARK: - Advanced

    private var advancedContent: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.wide) {
            mirrorCard
            languageCard
            aboutCard
        }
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
                HStack(spacing: DesignSpacing.base) {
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
        .padding(DesignSpacing.wide)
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
        .padding(DesignSpacing.wide)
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
            HStack(spacing: DesignSpacing.base) {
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
        .padding(DesignSpacing.wide)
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
