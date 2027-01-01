import SwiftUI
import BHPanCore

@MainActor
final class RevisionsModel: ObservableObject {
    let identifier: String
    private let paths: BHPanPaths
    private let sessionStore: SessionStore

    @Published var name = ""
    @Published var revisions: [FileRevision] = []
    @Published var loading = true
    @Published var busyRev: String?
    @Published var message: String?
    @Published var messageIsError = false

    private var docid = ""

    init(identifier: String, paths: BHPanPaths = .standard()) {
        self.identifier = identifier
        self.paths = paths
        self.sessionStore = SessionStore(paths: paths)
        Task { await load() }
    }

    func load() async {
        loading = true
        message = nil
        messageIsError = false
        defer { loading = false }
        let index = MetadataIndex(fileURL: paths.metadataFile)
        guard let record = await index.record(identifier), !record.docid.isEmpty else {
            message = L10n.t("找不到该项目，请先在 Finder 中打开所在文件夹", "Item not found — open its folder in Finder first")
            messageIsError = true
            return
        }
        name = record.name
        docid = record.docid
        guard let session = sessionStore.load() else {
            message = L10n.t("未登录", "Signed out")
            messageIsError = true
            return
        }
        let api = BHPanClient(session: session, store: sessionStore)
        do {
            revisions = try await api.revisions(docid: docid)
        } catch {
            message = error.localizedDescription
            messageIsError = true
        }
    }

    func restore(_ revision: FileRevision) async {
        guard busyRev == nil, !docid.isEmpty, let session = sessionStore.load() else { return }
        busyRev = revision.rev
        message = nil
        messageIsError = false
        defer { busyRev = nil }
        let api = BHPanClient(session: session, store: sessionStore)
        do {
            _ = try await api.restoreRevision(docid: docid, rev: revision.rev)
            message = L10n.t("已恢复到该版本", "Restored to this version")
            FinderLocation.signalChange(extra: [identifier])
            if let fresh = try? await api.revisions(docid: docid) {
                revisions = fresh
            }
        } catch {
            message = error.localizedDescription
            messageIsError = true
        }
    }
}

struct VersionsView: View {
    @ObservedObject var model: RevisionsModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            AppBackdrop()
            VStack(alignment: .leading, spacing: DesignSpacing.large) {
                PageHeader(title: L10n.t("版本历史", "Version History"), subtitle: model.name) {
                    if !model.revisions.isEmpty {
                        CountBadge(text: "\(model.revisions.count)")
                            .nativeNumericTextTransition()
                    }
                }
                if model.loading && !model.revisions.isEmpty {
                    ProgressView()
                        .progressViewStyle(.linear)
                }
                content
                    .transition(.opacity)
            }
            .padding(.top, DesignSpacing.chromeTop)
            .padding(.horizontal, DesignSpacing.xl)
            .padding(.bottom, DesignSpacing.xl)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minWidth: 540, minHeight: 380)
        .tint(AppTheme.brand)
        .animation(reduceMotion ? nil : DesignMotion.standard, value: model.revisions)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.loading)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.message)
    }

    @ViewBuilder private var content: some View {
        if model.revisions.isEmpty {
            Group {
                if model.loading {
                    LoadingState(title: L10n.t("正在加载…", "Loading…"))
                } else if let message = model.message {
                    EmptyState(systemName: model.messageIsError ? "exclamationmark.triangle" : "clock.arrow.circlepath",
                               title: message)
                } else {
                    EmptyState(systemName: "clock.arrow.circlepath",
                               title: L10n.t("没有可恢复的历史版本", "No restorable versions"))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .nativeScrollCard(cornerRadius: DesignRadius.card)
        } else {
            if let message = model.message {
                StatusLine(text: message, isError: model.messageIsError)
                    .transition(.opacity)
            }
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(model.revisions.enumerated()), id: \.offset) { index, revision in
                        row(index: index, revision: revision)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        if index < model.revisions.count - 1 {
                            Divider().padding(.leading, DesignSpacing.medium * 2 + 34)
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
            .nativeScrollCard(cornerRadius: DesignRadius.card)
        }
    }

    private func row(index: Int, revision: FileRevision) -> some View {
        HStack(spacing: DesignSpacing.medium) {
            Text("#\(index + 1)")
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 34, height: 22)
                .background(DesignPalette.fill, in: Capsule())
            VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                Text(Fmt.dateTime(revision.modified))
                    .font(.callout.weight(.medium))
                Text("\(Fmt.bytes(revision.size)) · \(String(revision.rev.prefix(10)))"
                     + (revision.editor.map { " · \($0)" } ?? ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: DesignSpacing.small)
            if model.busyRev == revision.rev {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button(L10n.t("恢复", "Restore")) {
                    Task { await model.restore(revision) }
                }
                .nativeButton()
                .controlSize(.small)
                .disabled(model.busyRev != nil)
            }
        }
        .padding(.horizontal, DesignSpacing.medium)
        .padding(.vertical, DesignSpacing.small)
    }
}
