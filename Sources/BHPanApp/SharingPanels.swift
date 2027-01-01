import SwiftUI
import BHPanCore

struct SharingSettingsContent: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.large) {
            ownLinksSection
            subscriptionsSection
        }
        .animation(reduceMotion ? nil : DesignMotion.standard, value: model.ownedLinks)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.editingOwnLinkID)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.ownLinkMessage)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.copiedOwnLinkID)
        .animation(reduceMotion ? nil : DesignMotion.standard, value: model.shareLinks)
    }

    // MARK: - Own share links

    private var ownLinksSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "link", tint: AppTheme.brand, size: DesignSize.headerTile)
                Text(L10n.t("我的分享链接", "My share links"))
                    .font(.headline)
                if !model.ownedLinks.isEmpty {
                    CountBadge(text: "\(model.ownedLinks.count)")
                }
                Spacer()
            }
            ownLinkForm
            if let message = model.ownLinkMessage {
                StatusLine(text: message, isError: model.ownLinkMessageIsError)
            }
            if model.ownedLinks.isEmpty {
                EmptyState(systemName: "link", title: L10n.t("暂无分享链接", "No share links"))
                    .nativeScrollCard(cornerRadius: DesignRadius.card)
            } else {
                ownLinksTable
            }
        }
    }

    private var ownLinkForm: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.small) {
                TextField(L10n.t("远端路径，例如 我的文档库/课程/资料", "Remote path, e.g. 我的文档库/Course"),
                          text: $model.ownLinkPath)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await model.createOwnLink() } }
                TextField(L10n.t("标题", "Title"), text: $model.ownLinkTitle)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)
            }
            HStack(spacing: DesignSpacing.small) {
                TextField(L10n.t("到期 YYYY-MM-DD（可选）", "Expires YYYY-MM-DD (optional)"),
                          text: $model.ownLinkExpires)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 210)
                    .help(L10n.t("留空表示永久有效", "Leave empty for no expiry"))
                    .onSubmit { Task { await model.createOwnLink() } }
                SecureField(L10n.t("提取码（可选）", "Code (optional)"), text: $model.ownLinkPassword)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                    .onSubmit { Task { await model.createOwnLink() } }
                Spacer(minLength: DesignSpacing.small)
                Button(L10n.t("创建", "Create")) {
                    Task { await model.createOwnLink() }
                }
                .nativeProminentButton(tint: AppTheme.brand)
                .disabled(model.ownLinkPath.trimmingCharacters(in: .whitespaces).isEmpty || model.ownLinkBusy)
            }
        }
        .padding(DesignSpacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
        .nativeGlassCard(cornerRadius: DesignRadius.card)
    }

    private var ownLinksTable: some View {
        VStack(spacing: 0) {
            HStack(spacing: DesignSpacing.small) {
                Text(L10n.t("名称", "Name")).frame(maxWidth: .infinity, alignment: .leading)
                Text(L10n.t("标题", "Title")).frame(maxWidth: .infinity, alignment: .leading)
                Text(L10n.t("权限", "Permissions")).frame(width: 110, alignment: .leading)
                Text(L10n.t("有效期", "Expires")).frame(width: 82, alignment: .leading)
                Text(L10n.t("访问", "Visits")).frame(width: 44, alignment: .trailing)
                Text("").frame(width: 84, alignment: .trailing)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, DesignSpacing.medium)
            .padding(.vertical, DesignSpacing.small)
            Divider()
            ForEach(Array(model.ownedLinks.enumerated()), id: \.element.id) { index, link in
                if model.editingOwnLinkID == link.id {
                    editRow(link)
                } else {
                    linkRow(link)
                }
                if index < model.ownedLinks.count - 1 {
                    Divider().padding(.leading, DesignSpacing.medium)
                }
            }
        }
        .nativeScrollCard(cornerRadius: DesignRadius.card)
    }

    private func linkRow(_ link: OwnedShareLink) -> some View {
        HStack(spacing: DesignSpacing.small) {
            HStack(spacing: DesignSpacing.small) {
                Image(systemName: link.isDir ? "folder.fill" : "doc.fill")
                    .foregroundStyle(AppTheme.brand)
                VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                    Text(ownLinkTargetName(link))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let path = link.path, path != ownLinkTargetName(link) {
                        Text(path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(link.path ?? link.url)

            VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                Text(ownLinkTitle(link))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if link.password != nil {
                    HStack(spacing: DesignSpacing.tight) {
                        Image(systemName: "lock.fill")
                        Text(L10n.t("提取码", "Code"))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(link.url)

            Text(ownLinkPermissions(link))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 110, alignment: .leading)

            Text(ownLinkExpiry(link))
                .font(.callout)
                .foregroundStyle(link.isExpired() ? AppTheme.warn : .secondary)
                .frame(width: 82, alignment: .leading)

            Text(link.accessedTimes.map(String.init) ?? "—")
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 44, alignment: .trailing)

            rowActions(link)
                .frame(width: 84, alignment: .trailing)
        }
        .padding(.horizontal, DesignSpacing.medium)
        .padding(.vertical, DesignSpacing.small)
    }

    private func rowActions(_ link: OwnedShareLink) -> some View {
        HStack(spacing: DesignSpacing.hair) {
            RowActionButton(systemName: model.copiedOwnLinkID == link.id ? "checkmark" : "doc.on.doc",
                            help: L10n.t("复制链接", "Copy Link"),
                            tint: model.copiedOwnLinkID == link.id ? AppTheme.good : Color.secondary) {
                model.copyOwnLink(link)
            }
            RowActionButton(systemName: "pencil", help: L10n.t("编辑", "Edit")) {
                model.beginOwnLinkEdit(link)
            }
            if model.revokingOwnLinkID == link.id {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: DesignSize.rowAction, height: DesignSize.rowAction)
            } else {
                RowActionButton(systemName: "trash",
                                help: L10n.t("取消分享", "Revoke"),
                                tint: DesignPalette.danger,
                                disabled: model.revokingOwnLinkID != nil) {
                    model.pendingRevokeOwnLink = link
                }
            }
        }
    }

    private func editRow(_ link: OwnedShareLink) -> some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.tight) {
                Image(systemName: link.isDir ? "folder.fill" : "doc.fill")
                    .foregroundStyle(AppTheme.brand)
                Text(ownLinkTargetName(link))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
            }
            HStack(spacing: DesignSpacing.small) {
                TextField(L10n.t("标题", "Title"), text: $model.editOwnLinkTitle)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await model.saveOwnLinkEdit() } }
                TextField(L10n.t("到期 YYYY-MM-DD（可选）", "Expires YYYY-MM-DD (optional)"),
                          text: $model.editOwnLinkExpires)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 210)
                    .help(L10n.t("留空表示永久有效", "Leave empty for no expiry"))
                    .onSubmit { Task { await model.saveOwnLinkEdit() } }
                SecureField(L10n.t("提取码（留空无）", "Code (empty = none)"), text: $model.editOwnLinkPassword)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 140)
                    .onSubmit { Task { await model.saveOwnLinkEdit() } }
            }
            HStack(spacing: DesignSpacing.medium) {
                Text(L10n.t("权限", "Permissions"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Toggle(L10n.t("预览", "Preview"), isOn: $model.editOwnLinkAllowPreview)
                    .toggleStyle(.checkbox)
                Toggle(L10n.t("下载", "Download"), isOn: $model.editOwnLinkAllowDownload)
                    .toggleStyle(.checkbox)
                if link.isDir {
                    Toggle(L10n.t("上传", "Upload"), isOn: $model.editOwnLinkAllowUpload)
                        .toggleStyle(.checkbox)
                }
                Spacer()
            }
            HStack(spacing: DesignSpacing.small) {
                Spacer()
                Button(L10n.t("取消", "Cancel")) {
                    model.cancelOwnLinkEdit()
                }
                .nativeButton()
                Button(L10n.t("保存", "Save")) {
                    Task { await model.saveOwnLinkEdit() }
                }
                .nativeProminentButton(tint: AppTheme.brand)
            }
        }
        .padding(DesignSpacing.medium)
        .background(DesignPalette.fill, in: RoundedRectangle(cornerRadius: DesignRadius.medium, style: .continuous))
        .padding(.horizontal, DesignSpacing.small)
        .padding(.vertical, DesignSpacing.tight)
    }

    // MARK: - Shared-link subscriptions

    private var subscriptionsSection: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.medium) {
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "square.and.arrow.down", tint: AppTheme.brand, size: DesignSize.headerTile)
                Text(L10n.t("共享链接", "Shared links"))
                    .font(.headline)
                if !model.shareLinks.isEmpty {
                    CountBadge(text: "\(model.shareLinks.count)")
                }
                Spacer()
            }
            HStack(spacing: DesignSpacing.small) {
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
                .nativeProminentButton(tint: AppTheme.brand)
                .disabled(model.linkInput.trimmingCharacters(in: .whitespaces).isEmpty || model.linkBusy)
            }
            .padding(DesignSpacing.large)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nativeGlassCard(cornerRadius: DesignRadius.card)
            if let message = model.linkMessage {
                StatusLine(text: message, isError: model.linkMessageIsError)
            }
            if model.shareLinks.isEmpty {
                EmptyState(systemName: "link", title: L10n.t("暂无共享链接", "No shared links"))
                    .nativeScrollCard(cornerRadius: DesignRadius.card)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(model.shareLinks.enumerated()), id: \.element.id) { index, link in
                        HStack(spacing: DesignSpacing.small) {
                            Image(systemName: "link")
                                .foregroundStyle(AppTheme.brand)
                                .frame(width: DesignSize.rowIcon)
                            Text(link.title)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            if link.password != nil {
                                HStack(spacing: DesignSpacing.tight) {
                                    Image(systemName: "lock.fill")
                                    Text(L10n.t("提取码", "Code"))
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            Spacer(minLength: DesignSpacing.small)
                            if model.importBusyLinkID == link.id {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Button(L10n.t("保存到我的网盘", "Save to My Drive")) {
                                    Task { await model.importShareLink(link) }
                                }
                                .nativeButton()
                                .controlSize(.small)
                                .disabled(model.importBusyLinkID != nil)
                            }
                            Button(L10n.t("移除", "Remove")) {
                                model.removeShareLink(link.id)
                            }
                            .nativeButton()
                            .controlSize(.small)
                        }
                        .padding(.horizontal, DesignSpacing.medium)
                        .padding(.vertical, DesignSpacing.small)
                        if index < model.shareLinks.count - 1 {
                            Divider().padding(.leading, DesignSpacing.medium + DesignSize.rowIcon + DesignSpacing.small)
                        }
                    }
                }
                .nativeScrollCard(cornerRadius: DesignRadius.card)
            }
        }
    }

    // MARK: - Formatting

    private func ownLinkTargetName(_ link: OwnedShareLink) -> String {
        if let path = link.path, let last = path.split(separator: "/").last {
            return String(last)
        }
        return link.title.isEmpty ? link.id : link.title
    }

    private func ownLinkTitle(_ link: OwnedShareLink) -> String {
        if !link.title.isEmpty { return link.title }
        if let path = link.path, let last = path.split(separator: "/").last { return String(last) }
        return link.id
    }

    private func ownLinkExpiry(_ link: OwnedShareLink) -> String {
        if link.isExpired() { return L10n.t("已过期", "Expired") }
        if let expires = link.expiresDate { return Fmt.date(expires) }
        return L10n.t("永久", "Permanent")
    }

    private func ownLinkPermissions(_ link: OwnedShareLink) -> String {
        var parts: [String] = []
        if link.allowsPreview { parts.append(L10n.t("预览", "Preview")) }
        if link.allowsDownload { parts.append(L10n.t("下载", "Download")) }
        if link.allowsUpload { parts.append(L10n.t("上传", "Upload")) }
        return parts.isEmpty ? L10n.t("仅查看", "View only") : parts.joined(separator: " · ")
    }
}

private struct RowActionButton: View {
    let systemName: String
    let help: String
    var tint: Color = .secondary
    var disabled: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: DesignSize.glyphSmall))
                .frame(width: DesignSize.rowAction, height: DesignSize.rowAction)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(disabled ? DesignPalette.disabled : tint)
        .help(help)
        .disabled(disabled)
    }
}
