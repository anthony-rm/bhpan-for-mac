import SwiftUI
import BHPanCore

struct SearchView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ZStack {
            AppBackdrop()
            VStack(alignment: .leading, spacing: DesignSpacing.wide) {
                PageHeader(title: L10n.t("搜索", "Search")) {
                    if !model.searchResults.isEmpty {
                        CountBadge(text: L10n.t("\(model.searchResults.count) 个结果",
                                                 "\(model.searchResults.count) results",
                                                 "\(model.searchResults.count) résultats"))
                    }
                }
                HStack(spacing: DesignSpacing.base) {
                    TextField(L10n.t("搜索云盘", "Search drive"), text: $model.searchQuery)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.large)
                        .onSubmit { Task { await model.runSearch() } }
                    if !model.searchQuery.isEmpty {
                        Button {
                            model.clearSearch()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: DesignSize.glyphMedium))
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.tertiary)
                        .help(L10n.t("清除", "Clear"))
                    }
                    Button(L10n.t("搜索", "Search")) {
                        Task { await model.runSearch() }
                    }
                    .nativeProminentButton(tint: AppTheme.brand)
                    .disabled(model.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty || model.searchBusy)
                }
                if model.searchBusy && !model.searchResults.isEmpty {
                    ProgressView()
                        .progressViewStyle(.linear)
                }
                resultsArea
            }
            .padding(.top, DesignSpacing.chromeTop)
            .padding(.horizontal, DesignSpacing.windowEdge)
            .padding(.bottom, DesignSpacing.windowBottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minWidth: 540, minHeight: 380)
        .tint(AppTheme.brand)
    }

    @ViewBuilder private var resultsArea: some View {
        if model.searchResults.isEmpty {
            Group {
                if model.searchBusy {
                    LoadingState(title: L10n.t("正在搜索…", "Searching…"))
                } else if let message = model.searchMessage {
                    EmptyState(systemName: model.searchMessageIsError ? "exclamationmark.triangle" : "magnifyingglass",
                               title: message)
                } else {
                    EmptyState(systemName: "magnifyingglass",
                               title: L10n.t("输入关键词搜索云盘", "Type a keyword to search your drive"))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .nativeScrollCard(cornerRadius: DesignRadius.card)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.searchResults.enumerated()), id: \.offset) { index, result in
                        resultRow(result)
                        if index < model.searchResults.count - 1 {
                            Divider().padding(.leading, DesignSpacing.medium + DesignSize.rowIcon + DesignSpacing.base)
                        }
                    }
                    if model.searchHasMore {
                        Button(L10n.t("加载更多", "Load more")) {
                            Task { await model.loadMoreSearchResults() }
                        }
                        .nativeButton()
                        .padding(.vertical, DesignSpacing.medium)
                        .disabled(model.searchBusy)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .nativeScrollCard(cornerRadius: DesignRadius.card)
        }
    }

    private func resultRow(_ result: SearchResult) -> some View {
        HStack(spacing: DesignSpacing.tight) {
            Button {
                model.revealSearchResult(result)
            } label: {
                HStack(spacing: DesignSpacing.base) {
                    Image(systemName: result.isDir ? "folder.fill" : "doc.fill")
                        .foregroundStyle(AppTheme.brand)
                        .frame(width: DesignSize.rowIcon)
                    VStack(alignment: .leading, spacing: DesignSpacing.hairline) {
                        Text(result.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        HStack(spacing: DesignSpacing.compact) {
                            if let parent = result.parentPath, !parent.isEmpty {
                                Text(parent.replacingOccurrences(of: "gns://", with: ""))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text("·")
                            }
                            Text(Fmt.relative(result.modified))
                            if !result.isDir {
                                Text("· \(Fmt.bytes(result.size))")
                                    .monospacedDigit()
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: DesignSpacing.base)
                }
                .padding(.leading, DesignSpacing.medium)
                .padding(.vertical, DesignSpacing.base)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.t("在访达中显示（未缓存时在网页中打开）", "Reveal in Finder (opens the web client if not cached)"))
            if !result.isDir {
                Button {
                    model.downloadSearchResult(result)
                } label: {
                    Image(systemName: "arrow.down.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(L10n.t("下载…", "Download…"))
            }
            Button {
                model.openSearchResult(result)
            } label: {
                Image(systemName: "globe")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(L10n.t("在网页中打开", "Open in Web"))
            .padding(.horizontal, DesignSpacing.medium)
        }
    }
}
