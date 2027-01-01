import SwiftUI
import BHPanCore

struct SearchView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            AppBackdrop()
            VStack(alignment: .leading, spacing: DesignSpacing.large) {
                PageHeader(title: L10n.t("搜索", "Search")) {
                    if !model.searchResults.isEmpty {
                        CountBadge(text: L10n.t("\(model.searchResults.count) 个结果",
                                                 "\(model.searchResults.count) results",
                                                 "\(model.searchResults.count) résultats"))
                            .nativeNumericTextTransition()
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
                HStack(spacing: DesignSpacing.small) {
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
            .padding(.horizontal, DesignSpacing.xl)
            .padding(.bottom, DesignSpacing.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minWidth: 540, minHeight: 380)
        .tint(AppTheme.brand)
        .animation(reduceMotion ? nil : DesignMotion.standard, value: model.searchResults)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.searchBusy)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.searchMessage)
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
            .id("\(model.searchBusy)-\(model.searchMessage ?? "")-\(model.searchResults.count)")
            .transition(.opacity)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .nativeScrollCard(cornerRadius: DesignRadius.card)
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.searchResults.enumerated()), id: \.offset) { index, result in
                        resultRow(result)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        if index < model.searchResults.count - 1 {
                            Divider().padding(.leading, DesignSpacing.medium + DesignSize.rowIcon + DesignSpacing.small)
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
            .transition(.opacity)
        }
    }

    private func resultRow(_ result: SearchResult) -> some View {
        HStack(spacing: DesignSpacing.small) {
            Button {
                model.revealSearchResult(result)
            } label: {
                HStack(spacing: DesignSpacing.small) {
                    Image(systemName: result.isDir ? "folder.fill" : "doc.fill")
                        .foregroundStyle(AppTheme.brand)
                        .frame(width: DesignSize.rowIcon)
                    VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                        Text(result.name)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        HStack(spacing: DesignSpacing.tight) {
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
                    Spacer(minLength: DesignSpacing.small)
                }
                .padding(.leading, DesignSpacing.tight)
                .padding(.vertical, DesignSpacing.small)
                .contentShape(Rectangle())
                .nativeHoverHighlight(cornerRadius: DesignRadius.small)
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
                .nativeIconButton()
                .controlSize(.small)
                .help(L10n.t("下载…", "Download…"))
            }
            Button {
                model.openSearchResult(result)
            } label: {
                Image(systemName: "globe")
                    .foregroundStyle(.secondary)
            }
            .nativeIconButton()
            .controlSize(.small)
            .help(L10n.t("在网页中打开", "Open in Web"))
            .padding(.horizontal, DesignSpacing.medium)
        }
    }
}
