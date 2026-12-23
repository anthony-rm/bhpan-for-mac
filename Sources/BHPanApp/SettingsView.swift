import SwiftUI
import BHPanCore

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                accountSection
                finderSection
                activitySection
                storageSection
                librariesSection
                linksSection
                favoritesSection
                ownLinksSection
                mirrorSection
                languageSection
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 640, minHeight: 500)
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
    }

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("账户", "Account"))
                .font(.headline)
            HStack(spacing: 12) {
                Text(model.session?.account.isEmpty == false ? model.session!.account : L10n.t("已登录", "Signed in"))
                Spacer()
                Button(L10n.t("退出登录", "Sign out")) {
                    model.logout()
                }
            }
            if let quota = model.quota, quota.allocated > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: quota.fraction)
                        .progressViewStyle(.linear)
                        .frame(maxWidth: 360)
                    Text(L10n.t("云盘已用 \(Fmt.bytes(quota.used)) / \(Fmt.bytes(quota.allocated))（\(Fmt.percent(quota.fraction))）",
                                "Drive: \(Fmt.bytes(quota.used)) of \(Fmt.bytes(quota.allocated)) used (\(Fmt.percent(quota.fraction)))"))
                        .font(.callout)
                        .foregroundColor(.secondary)
                }
            }
        }
    }

    private var finderSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("Finder 位置", "Finder location"))
                .font(.headline)
            HStack(spacing: 8) {
                Image(systemName: model.domainEnabled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundColor(model.domainEnabled ? .green : .orange)
                Text(model.domainEnabled
                     ? L10n.t("已显示在位置中", "Available under Locations")
                     : L10n.t("未启用", "Not enabled"))
                Spacer()
                if !model.domainEnabled {
                    Button(L10n.t("打开系统设置", "Open System Settings")) {
                        model.openExtensionsSettings()
                    }
                }
                Button(L10n.t("在 Finder 中打开", "Open in Finder")) {
                    model.openFinderLocation()
                }
                .disabled(!model.domainEnabled)
                Button(L10n.t("刷新", "Refresh")) {
                    model.refreshDomainStatus()
                    model.signalFinderRefresh()
                }
            }
            if !model.domainEnabled {
                Text(L10n.t("在「系统设置 → 通用 → 登录项与扩展」中打开 bhpan 的开关；状态会自动更新。",
                            "Turn on bhpan in System Settings → General → Login Items & Extensions; the status updates automatically."))
                    .font(.callout)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("传输", "Transfers"))
                .font(.headline)
            let active = model.activity.active
            let recent = Array(model.activity.recent.prefix(5))
            if active.isEmpty && recent.isEmpty {
                Text(L10n.t("暂无传输", "No transfers yet"))
                    .foregroundColor(.secondary)
            }
            ForEach(active) { record in
                HStack(spacing: 8) {
                    Image(systemName: record.kind == .download ? "arrow.down.circle" : "arrow.up.circle")
                        .foregroundColor(.accentColor)
                    Text(record.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    if record.size > 0 {
                        Text(Fmt.bytes(record.size))
                            .foregroundColor(.secondary)
                    }
                    if model.cancellingTransferIDs.contains(record.id) {
                        Text(L10n.t("取消中…", "Cancelling…"))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else {
                        Button(L10n.t("取消", "Cancel")) {
                            model.cancelTransfer(record)
                        }
                        .font(.caption)
                    }
                }
            }
            ForEach(recent) { record in
                let cancelled = record.cancelled == true
                HStack(spacing: 8) {
                    Image(systemName: cancelled ? "slash.circle" : (record.ok == true ? "checkmark.circle" : "xmark.circle"))
                        .foregroundColor(cancelled ? .orange : (record.ok == true ? .green : .red))
                    Text(record.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundColor(.secondary)
                    if cancelled {
                        Text(L10n.t("已取消", "Cancelled"))
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                    Spacer()
                    if record.size > 0 {
                        Text(Fmt.bytes(record.size))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Text(Fmt.clock(record.startedDate))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if record.kind == .download && !cancelled && record.ok != true && record.itemIdentifier != nil {
                        Button(L10n.t("重试", "Retry")) {
                            model.retryTransfer(record)
                        }
                        .font(.caption)
                    }
                }
            }
        }
    }

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("存储", "Storage"))
                .font(.headline)
            if let stats = model.cacheStats {
                statRow(L10n.t("本机已下载", "Downloaded locally"),
                        "\(stats.downloadedFiles) \(L10n.t("个文件", "files")) · \(Fmt.bytes(stats.downloadedBytes))")
                statRow(L10n.t("已索引条目", "Indexed entries"), "\(stats.records)")
                statRow(L10n.t("元数据缓存", "Metadata cache"), Fmt.bytes(stats.metadataBytes))
            }
            if let free = model.diskFree, let total = model.diskTotal, total > 0 {
                statRow(L10n.t("磁盘可用", "Disk free"), "\(Fmt.bytes(free)) / \(Fmt.bytes(total))")
            }
            if let session = model.session {
                statRow(L10n.t("登录令牌有效至", "Session valid until"), Fmt.dateTime(session.expiresAt))
            }
            statRow(L10n.t("版本", "Version"), model.appVersion)
            HStack(spacing: 8) {
                Button(L10n.t("清理已下载缓存", "Clear Downloaded Cache")) {
                    Task { await model.clearDownloadedCache() }
                }
                if let message = model.cacheClearMessage {
                    Text(message)
                        .font(.callout)
                        .foregroundColor(.secondary)
                }
            }
            if !model.pins.isEmpty {
                ForEach(model.pins) { pin in
                    HStack(spacing: 8) {
                        Image(systemName: "pin")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text(pin.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button(L10n.t("取消离线", "Unpin")) {
                            model.removePin(pin)
                        }
                    }
                }
            }
        }
    }

    private func statRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value)
                .foregroundColor(.secondary)
        }
    }

    private var librariesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("文档库", "Libraries"))
                .font(.headline)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(LibraryCategory.allCases, id: \.self) { category in
                    let items = model.libraries.filter { $0.category == category }
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(category.folderName)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            ForEach(items) { library in
                                Toggle(isOn: Binding(get: { model.isEnabled(library) },
                                                     set: { model.setLibrary(library, enabled: $0) })) {
                                    Text(library.name)
                                }
                                .toggleStyle(.checkbox)
                            }
                        }
                    }
                }
            }
        }
    }

    private var linksSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("共享链接", "Shared links"))
                .font(.headline)
            HStack(spacing: 8) {
                TextField(L10n.t("粘贴分享链接", "Paste a share link"), text: $model.linkInput)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await model.addShareLink() } }
                SecureField(L10n.t("提取码", "Code"), text: $model.linkPasswordInput)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 120)
                    .onSubmit { Task { await model.addShareLink() } }
                Button(L10n.t("添加", "Add")) {
                    Task { await model.addShareLink() }
                }
                .disabled(model.linkInput.trimmingCharacters(in: .whitespaces).isEmpty || model.linkBusy)
            }
            if let message = model.linkMessage {
                Text(message)
                    .font(.callout)
                    .foregroundColor(.secondary)
            }
            if model.shareLinks.isEmpty {
                Text(L10n.t("暂无共享链接", "No shared links"))
                    .foregroundColor(.secondary)
            }
            ForEach(model.shareLinks) { link in
                HStack(spacing: 8) {
                    Image(systemName: "link")
                        .foregroundColor(.secondary)
                    Text(link.title)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if link.password != nil {
                        Image(systemName: "lock")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if model.importBusyLinkID == link.id {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button(L10n.t("保存到我的网盘", "Save to My Drive")) {
                            Task { await model.importShareLink(link) }
                        }
                        .disabled(model.importBusyLinkID != nil)
                    }
                    Button(L10n.t("移除", "Remove")) {
                        model.removeShareLink(link.id)
                    }
                }
            }
        }
    }

    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("收藏", "Favorites"))
                .font(.headline)
            if model.favorites.isEmpty {
                Text(L10n.t("在 Finder 中右键项目选择「添加到收藏」", "Right-click an item in Finder and choose Add to Favorites"))
                    .foregroundColor(.secondary)
            }
            ForEach(model.favorites) { item in
                HStack(spacing: 8) {
                    Image(systemName: item.isDir ? "folder" : "doc")
                        .foregroundColor(.secondary)
                    Button(item.name) {
                        model.revealFavorite(item)
                    }
                    .buttonStyle(.plain)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    Spacer()
                    Button(L10n.t("移除", "Remove")) {
                        model.removeFavorite(item)
                    }
                }
            }
        }
    }

    private var ownLinksSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("我的分享链接", "My share links"))
                .font(.headline)
            HStack(spacing: 8) {
                TextField(L10n.t("远端路径，例如 我的文档库/课程/资料", "Remote path, e.g. 我的文档库/Course"), text: $model.ownLinkPath)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await model.createOwnLink() } }
                TextField(L10n.t("标题", "Title"), text: $model.ownLinkTitle)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
            }
            HStack(spacing: 8) {
                TextField(L10n.t("到期 YYYY-MM-DD（留空永久）", "Expires YYYY-MM-DD (optional)"), text: $model.ownLinkExpires)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 210)
                SecureField(L10n.t("提取码（可选）", "Code (optional)"), text: $model.ownLinkPassword)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 160)
                Button(L10n.t("创建", "Create")) {
                    Task { await model.createOwnLink() }
                }
                .disabled(model.ownLinkPath.trimmingCharacters(in: .whitespaces).isEmpty || model.ownLinkBusy)
            }
            if let message = model.ownLinkMessage {
                Text(message)
                    .font(.callout)
                    .foregroundColor(.secondary)
            }
            if model.ownedLinks.isEmpty {
                Text(L10n.t("尚未创建分享链接", "No share links created yet"))
                    .foregroundColor(.secondary)
            }
            ForEach(model.ownedLinks) { link in
                if model.editingOwnLinkID == link.id {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            TextField(L10n.t("标题", "Title"), text: $model.editOwnLinkTitle)
                                .textFieldStyle(.roundedBorder)
                            TextField(L10n.t("到期 YYYY-MM-DD（留空永久）", "Expires YYYY-MM-DD (optional)"), text: $model.editOwnLinkExpires)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 210)
                            SecureField(L10n.t("提取码（留空无）", "Code (empty = none)"), text: $model.editOwnLinkPassword)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 160)
                        }
                        HStack(spacing: 8) {
                            Button(L10n.t("保存", "Save")) {
                                Task { await model.saveOwnLinkEdit() }
                            }
                            Button(L10n.t("取消", "Cancel")) {
                                model.cancelOwnLinkEdit()
                            }
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: link.isExpired() ? "link.badge.plus" : "link")
                            .foregroundColor(.secondary)
                        Text(link.title)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if link.password != nil {
                            Image(systemName: "lock")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        if link.isExpired() {
                            Text(L10n.t("已过期", "Expired"))
                                .font(.caption)
                                .foregroundColor(.orange)
                        } else if let expires = link.expiresDate {
                            Text(L10n.t("到期 ", "Expires ") + Fmt.date(expires))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        if let visits = link.accessedTimes {
                            Text(L10n.t("\(visits) 次访问", "\(visits) visits"))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        Button(L10n.t("复制链接", "Copy Link")) {
                            model.copyText(link.url)
                        }
                        Button(L10n.t("编辑", "Edit")) {
                            model.beginOwnLinkEdit(link)
                        }
                        Button(L10n.t("取消分享", "Revoke")) {
                            Task { await model.revokeOwnLink(link.id) }
                        }
                    }
                }
            }
        }
    }

    private var mirrorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("本地镜像", "Local mirror"))
                .font(.headline)
            Toggle(isOn: Binding(get: { model.config.mirrorEnabled }, set: { model.setMirrorEnabled($0) })) {
                Text(L10n.t("将文档库同时同步到本地文件夹", "Also mirror libraries to a local folder"))
            }
            .toggleStyle(.checkbox)
            if model.config.mirrorEnabled {
                HStack(spacing: 8) {
                    TextField(L10n.t("本地文件夹", "Local folder"), text: $model.localRootText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { model.setLocalRoot(model.localRootText) }
                    Button(L10n.t("选择…", "Choose…")) {
                        model.chooseFolder()
                    }
                    Button(L10n.t("打开", "Open")) {
                        model.openSyncFolder()
                    }
                }
            }
        }
    }

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("语言", "Language"))
                .font(.headline)
            Picker("", selection: Binding(get: { model.config.language }, set: { model.setLanguage($0) })) {
                ForEach(AppLanguage.allCases, id: \.rawValue) { language in
                    Text(language.title).tag(language.rawValue)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: 320)
        }
    }
}
