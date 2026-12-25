import SwiftUI
import BHPanCore

struct SearchView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ZStack {
            AppBackdrop()
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: L10n.t("搜索", "Search")) {
                    if !model.searchResults.isEmpty {
                        CountBadge(text: L10n.t("\(model.searchResults.count) 个结果",
                                                 "\(model.searchResults.count) results"))
                    }
                }
                HStack(spacing: 8) {
                    TextField(L10n.t("搜索云盘", "Search drive"), text: $model.searchQuery)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.large)
                        .onSubmit { Task { await model.runSearch() } }
                    if !model.searchQuery.isEmpty {
                        Button {
                            model.clearSearch()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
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
            .padding(.top, 38)
            .padding(.horizontal, 22)
            .padding(.bottom, 18)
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
            .nativeScrollCard(cornerRadius: 16)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.searchResults.enumerated()), id: \.offset) { index, result in
                        resultRow(result)
                        if index < model.searchResults.count - 1 {
                            Divider().padding(.leading, 42)
                        }
                    }
                    if model.searchHasMore {
                        Button(L10n.t("加载更多", "Load more")) {
                            Task { await model.loadMoreSearchResults() }
                        }
                        .nativeButton()
                        .padding(.vertical, 10)
                        .disabled(model.searchBusy)
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .nativeScrollCard(cornerRadius: 16)
        }
    }

    private func resultRow(_ result: SearchResult) -> some View {
        HStack(spacing: 4) {
            Button {
                model.revealSearchResult(result)
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: result.isDir ? "folder.fill" : "doc.fill")
                        .foregroundStyle(AppTheme.brand)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(result.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if let parent = result.parentPath, !parent.isEmpty {
                            Text(parent.replacingOccurrences(of: "gns://", with: ""))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    Spacer(minLength: 8)
                    Text(result.isDir ? "—" : Fmt.bytes(result.size))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .padding(.leading, 12)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L10n.t("在访达中显示（未缓存时在网页中打开）", "Reveal in Finder (opens the web client if not cached)"))
            Button {
                model.openSearchResult(result)
            } label: {
                Image(systemName: "globe")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help(L10n.t("在网页中打开", "Open in Web"))
            .padding(.horizontal, 10)
        }
    }
}
