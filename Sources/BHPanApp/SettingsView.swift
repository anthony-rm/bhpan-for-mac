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
            Task {
                await model.refreshQuota()
                await model.refreshCacheStats()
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
                }
            }
            ForEach(recent) { record in
                HStack(spacing: 8) {
                    Image(systemName: record.ok == true ? "checkmark.circle" : "xmark.circle")
                        .foregroundColor(record.ok == true ? .green : .red)
                    Text(record.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundColor(.secondary)
                    Spacer()
                    if record.size > 0 {
                        Text(Fmt.bytes(record.size))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Text(Fmt.clock(record.startedDate))
                        .font(.caption)
                        .foregroundColor(.secondary)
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
                    .foregroundColor(.red)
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
                    Button(L10n.t("移除", "Remove")) {
                        model.removeShareLink(link.id)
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
