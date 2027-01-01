import AppKit
import SwiftUI
import BHPanCore

@MainActor
final class ShareModel: ObservableObject {
    enum ExpiryChoice: String, CaseIterable, Identifiable {
        case permanent, week, month, custom

        var id: String { rawValue }

        var label: String {
            switch self {
            case .permanent: return L10n.t("永久", "Permanent")
            case .week: return L10n.t("7 天", "7 days")
            case .month: return L10n.t("30 天", "30 days")
            case .custom: return L10n.t("自定义", "Custom")
            }
        }
    }

    let identifier: String
    private let paths: BHPanPaths
    private let sessionStore: SessionStore
    private var docid = ""

    @Published var loading = true
    @Published var name = ""
    @Published var isDir = false
    @Published var title = ""
    @Published var expiryChoice: ExpiryChoice = .permanent
    @Published var customExpiry = Date().addingTimeInterval(7 * 86400)
    @Published var password = ""
    @Published var allowPreview = true
    @Published var allowDownload = true
    @Published var allowUpload = false
    @Published var limitVisits = false
    @Published var maxVisits = "10"
    @Published var busy = false
    @Published var message: String?
    @Published var messageIsError = false
    @Published var createdLink: OwnedShareLink?
    @Published var copied = false

    var onClose: (() -> Void)?
    var onCreated: ((OwnedShareLink) -> Void)?

    init(identifier: String, paths: BHPanPaths = .standard()) {
        self.identifier = identifier
        self.paths = paths
        self.sessionStore = SessionStore(paths: paths)
        Task { await load() }
    }

    func load() async {
        loading = true
        defer { loading = false }
        let index = MetadataIndex(fileURL: paths.metadataFile)
        guard let record = await index.record(identifier), !record.docid.isEmpty, !record.readOnly,
              record.kind != .category else {
            message = L10n.t("找不到该项目，请先在 Finder 中打开所在文件夹", "Item not found — open its folder in Finder first")
            messageIsError = true
            return
        }
        name = record.name
        isDir = record.isDir
        title = record.name
        docid = record.docid
    }

    func generatePassword() {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        password = String((0..<4).map { _ in alphabet.randomElement()! })
    }

    private func endOfDay(_ date: Date) -> Date {
        let cal = Calendar.current
        let start = cal.startOfDay(for: date)
        return cal.date(byAdding: DateComponents(day: 1, second: -1), to: start) ?? date
    }

    private var resolvedExpiry: Date? {
        let cal = Calendar.current
        switch expiryChoice {
        case .permanent:
            return nil
        case .week:
            return endOfDay(cal.date(byAdding: .day, value: 7, to: Date()) ?? Date())
        case .month:
            return endOfDay(cal.date(byAdding: .day, value: 30, to: Date()) ?? Date())
        case .custom:
            return endOfDay(customExpiry)
        }
    }

    func create() async {
        guard !docid.isEmpty, !busy, let session = sessionStore.load() else { return }
        let trimmedTitle = title.trimmingCharacters(in: .whitespaces)
        let finalTitle = trimmedTitle.isEmpty ? name : trimmedTitle
        guard finalTitle.count <= 256 else {
            message = L10n.t("标题不能超过 256 个字符", "Title cannot exceed 256 characters")
            messageIsError = true
            return
        }
        let trimmedCode = password.trimmingCharacters(in: .whitespaces)
        var limited = -1
        if limitVisits {
            guard let value = Int(maxVisits.trimmingCharacters(in: .whitespaces)), value > 0 else {
                message = L10n.t("访问次数应为正整数", "Visit limit should be a positive number")
                messageIsError = true
                return
            }
            limited = value
        }
        var allow = ["display"]
        if allowPreview { allow.append("preview") }
        if allowDownload { allow.append("download") }
        if isDir && allowUpload {
            allow.append(contentsOf: ["create", "modify"])
        }
        guard allowPreview || allowDownload || (isDir && allowUpload) else {
            message = L10n.t("至少选择一项权限", "Select at least one access option")
            messageIsError = true
            return
        }
        busy = true
        message = nil
        messageIsError = false
        defer { busy = false }
        do {
            let api = BHPanClient(session: session, store: sessionStore)
            let link = try await api.createShareLink(docid: docid, isDir: isDir, title: finalTitle,
                                                     expiresAt: resolvedExpiry,
                                                     password: trimmedCode.isEmpty ? nil : trimmedCode,
                                                     allow: allow, limitedTimes: limited)
            _ = try? OwnedLinkStore(paths: paths).add(link)
            createdLink = link
            copied = false
            onCreated?(link)
        } catch {
            message = error.localizedDescription
            messageIsError = true
        }
    }

    func copyLink() {
        guard let url = createdLink?.url else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url, forType: .string)
        copied = true
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            self?.copied = false
        }
    }
}

struct ShareView: View {
    @ObservedObject var model: ShareModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isForm: Bool {
        !model.loading && model.createdLink == nil && !(model.messageIsError && model.name.isEmpty)
    }

    var body: some View {
        ZStack {
            AppBackdrop()
            Group {
                if model.loading {
                    loadingView
                } else if let link = model.createdLink {
                    resultView(link)
                        .transition(.opacity.combined(with: .scale(scale: 0.97)))
                } else if model.messageIsError && model.name.isEmpty {
                    errorOnlyView
                        .transition(.opacity)
                } else {
                    formView
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .frame(width: 420, alignment: .leading)
            .padding(.top, isForm ? DesignSpacing.chromeTop : 0)
            .padding(.bottom, isForm ? DesignSpacing.xl : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isForm ? .top : .center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(AppTheme.brand)
        .animation(reduceMotion ? nil : DesignMotion.standard, value: model.createdLink)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.loading)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.message)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.copied)
    }

    private var loadingView: some View {
        LoadingState(title: L10n.t("正在加载…", "Loading…"))
    }

    private var errorOnlyView: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.large) {
            HStack(alignment: .top, spacing: DesignSpacing.medium) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(AppTheme.warn)
                Text(model.message ?? "")
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button(L10n.t("关闭", "Close")) {
                    model.onClose?()
                }
                .nativeProminentButton(tint: AppTheme.brand)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    private var formView: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.large) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: model.isDir ? "folder.fill" : "doc.fill", tint: AppTheme.brand, size: DesignSize.dialogTile)
                VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                    Text(model.name)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(model.isDir ? L10n.t("文件夹", "Folder") : L10n.t("文件", "File"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: DesignSpacing.medium) {
                labeledRow(L10n.t("标题", "Title")) {
                    TextField("", text: $model.title)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await model.create() } }
                }
                labeledRow(L10n.t("到期", "Expires")) {
                    VStack(alignment: .leading, spacing: DesignSpacing.small) {
                        Picker("", selection: $model.expiryChoice) {
                            ForEach(ShareModel.ExpiryChoice.allCases) { choice in
                                Text(choice.label).tag(choice)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        if model.expiryChoice == .custom {
                            DatePicker("", selection: $model.customExpiry, in: Date()..., displayedComponents: .date)
                                .labelsHidden()
                                .datePickerStyle(.compact)
                        }
                    }
                }
                labeledRow(L10n.t("提取码", "Code")) {
                    HStack(spacing: DesignSpacing.small) {
                        TextField(L10n.t("提取码（可选）", "Code (optional)"), text: $model.password)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { Task { await model.create() } }
                        Button(L10n.t("随机", "Random")) {
                            model.generatePassword()
                        }
                        .nativeButton()
                    }
                }
                labeledRow(L10n.t("权限", "Permissions")) {
                    HStack(spacing: DesignSpacing.medium) {
                        Toggle(L10n.t("预览", "Preview"), isOn: $model.allowPreview)
                            .toggleStyle(.checkbox)
                        Toggle(L10n.t("下载", "Download"), isOn: $model.allowDownload)
                            .toggleStyle(.checkbox)
                        if model.isDir {
                            Toggle(L10n.t("上传", "Upload"), isOn: $model.allowUpload)
                                .toggleStyle(.checkbox)
                                .help(L10n.t("匿名访问者可以上传文件到该文件夹", "Anonymous visitors can upload files to this folder"))
                        }
                    }
                }
                labeledRow(L10n.t("访问次数", "Visits")) {
                    HStack(spacing: DesignSpacing.small) {
                        Toggle(L10n.t("限制访问次数", "Limit visits"), isOn: $model.limitVisits)
                            .toggleStyle(.checkbox)
                        if model.limitVisits {
                            TextField("10", text: $model.maxVisits)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 64)
                                .onSubmit { Task { await model.create() } }
                            Text(L10n.t("次", "times"))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(DesignSpacing.large)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nativeGlassCard(cornerRadius: DesignRadius.card)

            if let message = model.message {
                StatusLine(text: message, isError: model.messageIsError)
            }

            HStack(spacing: DesignSpacing.small) {
                Spacer()
                Button(L10n.t("取消", "Cancel")) {
                    model.onClose?()
                }
                .nativeButton()
                Button(L10n.t("创建", "Create")) {
                    Task { await model.create() }
                }
                .nativeProminentButton(tint: AppTheme.brand)
                .keyboardShortcut(.defaultAction)
                .disabled(model.busy || model.name.isEmpty)
            }
        }
    }

    private func labeledRow<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DesignSpacing.medium) {
            Text(label)
                .foregroundStyle(.secondary)
                .frame(width: 62, alignment: .leading)
            content()
        }
    }

    private func resultView(_ link: OwnedShareLink) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacing.large) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "checkmark", tint: AppTheme.good, size: DesignSize.headerTile)
                Text(L10n.t("已创建分享链接", "Share link created"))
                    .font(.headline)
            }
            VStack(alignment: .leading, spacing: DesignSpacing.medium) {
                Text(link.title.isEmpty ? model.name : link.title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(link.url)
                    .font(.callout)
                    .textSelection(.enabled)
                    .lineLimit(2)
                HStack(spacing: DesignSpacing.tight) {
                    if let expires = link.expiresDate {
                        ResultPill(systemName: "calendar", text: L10n.t("到期 ", "Expires ") + Fmt.date(expires))
                    } else {
                        ResultPill(systemName: "infinity", text: L10n.t("永久有效", "Permanent"))
                    }
                    if let code = link.password, !code.isEmpty {
                        ResultPill(systemName: "lock.fill", text: L10n.t("提取码：", "Code: ") + code)
                    }
                    if let limit = link.limitedTimes, limit > 0 {
                        ResultPill(systemName: "number",
                                   text: L10n.t("限 \(limit) 次访问", "Limited to \(limit) visits",
                                                "Limité à \(limit) visites"))
                    }
                }
            }
            .padding(DesignSpacing.large)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nativeGlassCard(cornerRadius: DesignRadius.card)

            HStack(spacing: DesignSpacing.small) {
                Button(model.copied ? L10n.t("已复制", "Copied") : L10n.t("复制链接", "Copy Link")) {
                    model.copyLink()
                }
                .nativeProminentButton(tint: AppTheme.brand)
                Button(L10n.t("在网页中打开", "Open in Web")) {
                    if let url = URL(string: link.url) { NSWorkspace.shared.open(url) }
                }
                .nativeButton()
                Spacer()
                Button(L10n.t("完成", "Done")) {
                    model.onClose?()
                }
                .nativeButton()
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}

private struct ResultPill: View {
    let systemName: String
    let text: String

    var body: some View {
        HStack(spacing: DesignSpacing.tight) {
            Image(systemName: systemName)
                .font(.caption2)
            Text(text)
                .font(.caption)
                .lineLimit(1)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, DesignSpacing.small)
        .padding(.vertical, DesignSpacing.tight)
        .background(DesignPalette.fill, in: Capsule())
    }
}
