import SwiftUI
import BHPanCore

struct MenuHandlers {
    var openFinder: () -> Void
    var openSearch: () -> Void
    var upload: () -> Void
    var refreshFinder: () -> Void
    var openSettings: () -> Void
    var openExtensions: () -> Void
    var showLogin: () -> Void
    var quit: () -> Void
}

struct MenuContentView: View {
    @ObservedObject var model: AppModel
    let handlers: MenuHandlers
    @ObservedObject var metrics: MenuMetrics = MenuMetrics()
    var onHeightChange: ((CGFloat) -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let maxScrollHeight: CGFloat = 520

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: DesignSpacing.medium) {
                    header
                    if let quota = model.quota, quota.allocated > 0 {
                        quotaSection(quota)
                    }
                    activeSection
                    queueSection
                    lastTransferSection
                    if !model.favorites.isEmpty { favoritesSection }
                    if !model.pins.isEmpty { pinsSection }
                    Divider()
                    actionsSection
                }
                .padding(DesignSpacing.large)
                .background(GeometryReader { proxy in
                    Color.clear.preference(key: MenuScrollHeightKey.self, value: proxy.size.height)
                })
            }
            .frame(height: min(max(metrics.scrollHeight, 1), maxScrollHeight))
            .onPreferenceChange(MenuScrollHeightKey.self) { metrics.scrollHeight = $0 }
            Divider()
            Button {
                handlers.quit()
            } label: {
                HStack(spacing: DesignSpacing.small) {
                    Image(systemName: "power")
                        .frame(width: DesignSize.sidebarGlyph)
                    Text(L10n.t("退出 bhpan", "Quit bhpan", "Quitter bhpan"))
                    Spacer()
                }
                .padding(.horizontal, DesignSpacing.large)
                .padding(.vertical, DesignSpacing.small)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: 320)
        .animation(reduceMotion ? nil : DesignMotion.standard, value: model.activity.active.map(\.id))
        .animation(reduceMotion ? nil : DesignMotion.standard, value: model.uploadQueue.map(\.state))
        .animation(reduceMotion ? nil : DesignMotion.settle, value: model.activity.recent.first?.id)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.favorites.count)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.pins.count)
        .background(GeometryReader { proxy in
            Color.clear.preference(key: MenuTotalHeightKey.self, value: proxy.size.height)
        })
        .onPreferenceChange(MenuTotalHeightKey.self) { height in
            onHeightChange?(height)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: DesignSpacing.medium) {
            AppIconMark(size: 32)
            VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                Text(accountName)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                statusPill
            }
            Spacer(minLength: 0)
        }
    }

    private var accountName: String {
        if let account = model.session?.account, !account.isEmpty { return account }
        return L10n.t("未登录", "Not signed in")
    }

    @ViewBuilder private var statusPill: some View {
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
        } else if model.session == nil {
            StatusPill(text: L10n.t("未登录", "Not signed in"), color: AppTheme.warn)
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

    private func quotaSection(_ quota: QuotaInfo) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacing.tight) {
            HStack(alignment: .firstTextBaseline) {
                Text(Fmt.bytes(quota.used))
                    .font(.callout.weight(.semibold))
                    .monospacedDigit()
                    .nativeNumericTextTransition()
                Text("/ \(Fmt.bytes(quota.allocated))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Spacer()
                Text(Fmt.percent(quota.fraction))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .nativeNumericTextTransition()
            }
            QuotaBar(fraction: quota.fraction)
        }
        .animation(reduceMotion ? nil : DesignMotion.tint, value: quota.used)
    }

    @ViewBuilder private var activeSection: some View {
        let active = model.activity.active
        if !active.isEmpty {
            VStack(alignment: .leading, spacing: DesignSpacing.small) {
                Text(L10n.t("正在传输", "Transferring"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ForEach(active.prefix(4)) { record in
                    HStack(spacing: DesignSpacing.small) {
                        Image(systemName: record.kind == .download ? "arrow.down.circle.fill" : "arrow.up.circle.fill")
                            .foregroundStyle(record.kind == .download ? AppTheme.brand : AppTheme.good)
                        VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                            Text(record.name)
                                .font(.callout)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if let done = record.bytesDone, record.size > 0 {
                                ProgressView(value: min(Double(done), Double(record.size)), total: Double(record.size))
                                    .progressViewStyle(.linear)
                                    .animation(reduceMotion ? nil : DesignMotion.tint, value: done)
                            } else if record.size > 0 {
                                Text(Fmt.bytes(record.size))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: DesignSpacing.tight)
                        if let done = record.bytesDone, record.size > 0 {
                            Text(Fmt.percent(min(1, Double(done) / Double(record.size))))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .nativeNumericTextTransition()
                        }
                        Button {
                            model.cancelTransfer(record)
                        } label: {
                            Image(systemName: "xmark.circle")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help(L10n.t("取消", "Cancel"))
                    }
                }
                if active.count > 4 {
                    Text(L10n.t("…以及其他 \(active.count - 4) 项",
                                "…and \(active.count - 4) more",
                                "…et \(active.count - 4) de plus"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var queueSection: some View {
        let pending = model.uploadQueue.filter { $0.state != .uploading && $0.state != .done }
        if !pending.isEmpty || model.uploadQueuePaused {
            VStack(alignment: .leading, spacing: DesignSpacing.small) {
                HStack(spacing: DesignSpacing.tight) {
                    Text(L10n.t("发送队列", "Upload queue"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if !pending.isEmpty { CountBadge(text: "\(pending.count)") }
                    if model.uploadQueuePaused {
                        Text(L10n.t("已暂停", "Paused"))
                            .font(.caption)
                            .foregroundStyle(AppTheme.warn)
                    }
                    Spacer()
                    Button {
                        model.toggleUploadQueuePause()
                    } label: {
                        Image(systemName: model.uploadQueuePaused ? "play.fill" : "pause.fill")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(model.uploadQueuePaused ? L10n.t("继续", "Resume") : L10n.t("暂停全部", "Pause All"))
                    if model.uploadQueue.contains(where: { $0.state.isFinished }) {
                        Button {
                            model.clearFinishedQueueItems()
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(L10n.t("清除已完成", "Clear finished"))
                    }
                    Button {
                        model.clearUploadQueue()
                    } label: {
                        Image(systemName: "xmark.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(L10n.t("清空发送队列", "Clear upload queue"))
                }
                ForEach(pending.prefix(4)) { item in
                    HStack(spacing: DesignSpacing.small) {
                        Image(systemName: queueIcon(item.state))
                            .foregroundStyle(queueColor(item.state))
                        VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                            Text(item.name)
                                .font(.callout)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Text(queueStateText(item))
                                .font(.caption)
                                .foregroundStyle(item.state.isFailed ? DesignPalette.danger : .secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Spacer(minLength: DesignSpacing.tight)
                        if item.state.isFinished {
                            Button {
                                model.retryQueueItem(item.id)
                            } label: {
                                Image(systemName: "arrow.clockwise")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            .help(L10n.t("重试", "Retry"))
                        }
                        Button {
                            model.removeQueueItem(item.id)
                        } label: {
                            Image(systemName: "xmark.circle")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(L10n.t("移除", "Remove"))
                    }
                }
                if pending.count > 4 {
                    Text(L10n.t("…以及其他 \(pending.count - 4) 项",
                                "…and \(pending.count - 4) more",
                                "…et \(pending.count - 4) de plus"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private var lastTransferSection: some View {
        if let recent = model.activity.recent.first {
            let ok = recent.ok == true
            let cancelled = recent.cancelled == true
            VStack(alignment: .leading, spacing: DesignSpacing.small) {
                Text(L10n.t("上次传输", "Last transfer"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                HStack(spacing: DesignSpacing.small) {
                    Image(systemName: cancelled ? "slash.circle" : (ok ? "checkmark.circle.fill" : "xmark.circle.fill"))
                        .foregroundStyle(cancelled ? AppTheme.warn : (ok ? AppTheme.good : DesignPalette.danger))
                    VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                        Text(recent.name)
                            .font(.callout)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(transferStateText(recent) + " · " + Fmt.relative(recent.endedDate ?? recent.startedDate))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: DesignSpacing.tight)
                    if recent.itemIdentifier != nil || recent.docid != nil {
                        Button {
                            model.revealTransfer(recent)
                        } label: {
                            Image(systemName: "folder")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(L10n.t("在 Finder 中显示", "Reveal in Finder"))
                    }
                    if recent.docid != nil {
                        Button {
                            model.openTransferWeb(recent)
                        } label: {
                            Image(systemName: "globe")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(L10n.t("在网页中打开", "Open in Web"))
                    }
                    if !ok && !cancelled && model.canRetryTransfer(recent) {
                        Button {
                            model.retryTransfer(recent)
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .help(L10n.t("重试", "Retry"))
                    }
                }
                if !ok && !cancelled, let error = recent.error, !error.isEmpty {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(DesignPalette.danger)
                        .lineLimit(2)
                }
            }
        }
    }

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.tight) {
            Text(L10n.t("收藏", "Favorites"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(model.favorites) { favorite in
                Button {
                    model.revealFavorite(favorite)
                } label: {
                    menuRow(favorite.name, symbol: favorite.isDir ? "folder.fill" : "doc.fill")
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var pinsSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.tight) {
            Text(L10n.t("离线", "Offline"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(model.pins) { pin in
                Button {
                    model.revealPin(pin)
                } label: {
                    menuRow(pin.name, symbol: pin.isDir ? "folder.fill" : "doc.fill")
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private var actionsSection: some View {
        if model.session == nil || model.sessionExpired {
            Button {
                handlers.showLogin()
            } label: {
                menuRow(model.sessionExpired ? L10n.t("重新登录…", "Sign In Again…") : L10n.t("登录…", "Sign in…"),
                        symbol: "person.crop.circle")
            }
            .buttonStyle(.plain)
        }
        if model.session != nil {
            Button { handlers.openFinder() } label: {
                menuRow(L10n.t("在 Finder 中打开", "Open in Finder"), symbol: "folder")
            }
            .buttonStyle(.plain)
            Button { handlers.openSearch() } label: {
                menuRow(L10n.t("搜索…", "Search…"), symbol: "magnifyingglass")
            }
            .buttonStyle(.plain)
            Button { handlers.upload() } label: {
                menuRow(L10n.t("上传文件或文件夹…", "Upload Files or Folder…"), symbol: "arrow.up.circle")
            }
            .buttonStyle(.plain)
            Button { handlers.refreshFinder() } label: {
                menuRow(L10n.t("刷新 Finder", "Refresh Finder"), symbol: "arrow.clockwise")
            }
            .buttonStyle(.plain)
            if !model.domainEnabled {
                Button { handlers.openExtensions() } label: {
                    menuRow(L10n.t("在系统设置中启用…", "Enable in System Settings…"), symbol: "gearshape")
                }
                .buttonStyle(.plain)
            }
            Button { handlers.openSettings() } label: {
                menuRow(L10n.t("设置…", "Settings…"), symbol: "gearshape")
            }
            .buttonStyle(.plain)
        }
    }

    private func menuRow(_ title: String, symbol: String) -> some View {
        HStack(spacing: DesignSpacing.small) {
            Image(systemName: symbol)
                .frame(width: DesignSize.sidebarGlyph)
                .foregroundStyle(.secondary)
            Text(title)
            Spacer()
        }
        .padding(.horizontal, DesignSpacing.small)
        .padding(.vertical, DesignSpacing.tight)
        .contentShape(Rectangle())
        .nativeHoverHighlight(cornerRadius: DesignRadius.small)
    }

    private func transferStateText(_ record: TransferRecord) -> String {
        if record.cancelled == true { return L10n.t("已取消", "Cancelled", "Annulé") }
        let noun = record.kind == .download
            ? L10n.t("下载", "Download", "Téléchargement")
            : L10n.t("上传", "Upload", "Envoi")
        return record.ok == true
            ? L10n.t("\(noun)完成", "\(noun) complete", "\(noun) terminé")
            : L10n.t("\(noun)失败", "\(noun) failed", "\(noun) échoué")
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

    private func queueStateText(_ item: UploadQueueItem) -> String {
        switch item.state {
        case .waiting: return L10n.t("等待中", "Waiting")
        case .uploading: return L10n.t("上传中", "Uploading")
        case .done: return L10n.t("完成", "Done")
        case .failed(let message): return message
        case .cancelled: return L10n.t("已取消", "Cancelled")
        }
    }
}

final class MenuMetrics: ObservableObject {
    @Published var scrollHeight: CGFloat = 0
}

private struct MenuScrollHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct MenuTotalHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private extension UploadItemState {
    var isFailed: Bool {
        if case .failed = self { return true }
        return false
    }
}
