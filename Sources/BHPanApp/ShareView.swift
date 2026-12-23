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
    }
}

struct ShareView: View {
    @ObservedObject var model: ShareModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if model.loading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("正在加载…", "Loading…"))
                        .foregroundColor(.secondary)
                }
            } else if let link = model.createdLink {
                resultView(link)
            } else if model.messageIsError && model.name.isEmpty {
                errorOnlyView
            } else {
                formView
            }
        }
        .padding(18)
    }

    private var errorOnlyView: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                Text(model.message ?? "")
            }
            HStack {
                Spacer()
                Button(L10n.t("关闭", "Close")) { model.onClose?() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 380)
    }

    private var formView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: model.isDir ? "folder.fill" : "doc.fill")
                    .font(.title2)
                    .foregroundColor(.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.name)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(model.isDir ? L10n.t("文件夹", "Folder") : L10n.t("文件", "File"))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }

            Divider()

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(L10n.t("标题", "Title"))
                    .frame(width: 72, alignment: .leading)
                    .foregroundColor(.secondary)
                TextField("", text: $model.title)
                    .textFieldStyle(.roundedBorder)
            }

            HStack(alignment: .center, spacing: 10) {
                Text(L10n.t("有效期", "Expires"))
                    .frame(width: 72, alignment: .leading)
                    .foregroundColor(.secondary)
                VStack(alignment: .leading, spacing: 8) {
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

            HStack(alignment: .center, spacing: 10) {
                Text(L10n.t("提取码", "Code"))
                    .frame(width: 72, alignment: .leading)
                    .foregroundColor(.secondary)
                TextField(L10n.t("留空表示无提取码", "Leave empty for no code"), text: $model.password)
                    .textFieldStyle(.roundedBorder)
                Button(L10n.t("随机", "Random")) {
                    model.generatePassword()
                }
            }

            HStack(alignment: .center, spacing: 10) {
                Text(L10n.t("权限", "Access"))
                    .frame(width: 72, alignment: .leading)
                    .foregroundColor(.secondary)
                Toggle(L10n.t("预览", "Preview"), isOn: $model.allowPreview)
                Toggle(L10n.t("下载", "Download"), isOn: $model.allowDownload)
                if model.isDir {
                    Toggle(L10n.t("上传", "Upload"), isOn: $model.allowUpload)
                        .help(L10n.t("匿名访问者可以上传文件到该文件夹", "Anonymous visitors can upload files to this folder"))
                }
            }

            HStack(alignment: .center, spacing: 10) {
                Text(L10n.t("访问", "Visits"))
                    .frame(width: 72, alignment: .leading)
                    .foregroundColor(.secondary)
                Toggle(L10n.t("限制次数", "Limit visits"), isOn: $model.limitVisits)
                if model.limitVisits {
                    TextField("10", text: $model.maxVisits)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 64)
                    Text(L10n.t("次", "times"))
                        .foregroundColor(.secondary)
                }
            }

            if let message = model.message {
                Text(message)
                    .font(.callout)
                    .foregroundColor(model.messageIsError ? .red : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                Spacer()
                Button(L10n.t("取消", "Cancel")) {
                    model.onClose?()
                }
                Button(L10n.t("创建分享链接", "Create Share Link")) {
                    Task { await model.create() }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.busy || model.name.isEmpty)
            }
        }
        .frame(width: 430)
    }

    private func resultView(_ link: OwnedShareLink) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.green)
                Text(L10n.t("已创建分享链接", "Share link created"))
                    .font(.headline)
            }
            Text(link.title.isEmpty ? model.name : link.title)
                .lineLimit(1)
                .truncationMode(.middle)
            HStack(spacing: 8) {
                Text(link.url)
                    .font(.callout)
                    .textSelection(.enabled)
                    .lineLimit(2)
                Spacer()
            }
            VStack(alignment: .leading, spacing: 3) {
                if let expires = link.expiresDate {
                    Text(L10n.t("到期 ", "Expires ") + Fmt.date(expires))
                } else {
                    Text(L10n.t("永久有效", "Permanent"))
                }
                if let code = link.password, !code.isEmpty {
                    Text(L10n.t("提取码：", "Code: ") + code)
                }
                if let limit = link.limitedTimes, limit > 0 {
                    Text(L10n.t("限 \(limit) 次访问", "Limited to \(limit) visits"))
                }
            }
            .font(.caption)
            .foregroundColor(.secondary)
            HStack(spacing: 8) {
                Button(L10n.t("复制链接", "Copy Link")) {
                    model.copyLink()
                }
                Button(L10n.t("在网页中打开", "Open in Web")) {
                    if let url = URL(string: link.url) { NSWorkspace.shared.open(url) }
                }
                Spacer()
                Button(L10n.t("完成", "Done")) {
                    model.onClose?()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 430)
    }
}
