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

    private var docid = ""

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
        guard let record = await index.record(identifier), !record.docid.isEmpty else {
            message = L10n.t("找不到该项目，请先在 Finder 中打开所在文件夹", "Item not found — open its folder in Finder first")
            return
        }
        name = record.name
        docid = record.docid
        guard let session = sessionStore.load() else {
            message = L10n.t("未登录", "Signed out")
            return
        }
        let api = BHPanClient(session: session, store: sessionStore)
        do {
            revisions = try await api.revisions(docid: docid)
        } catch {
            message = error.localizedDescription
        }
    }

    func restore(_ revision: FileRevision) async {
        guard busyRev == nil, !docid.isEmpty, let session = sessionStore.load() else { return }
        busyRev = revision.rev
        message = nil
        defer { busyRev = nil }
        let api = BHPanClient(session: session, store: sessionStore)
        do {
            _ = try await api.restoreRevision(docid: docid, rev: revision.rev)
            message = L10n.t("已恢复到该版本", "Restored to this version")
            await load()
            FinderLocation.signalChange(extra: [identifier])
        } catch {
            message = error.localizedDescription
        }
    }
}

struct VersionsView: View {
    @ObservedObject var model: RevisionsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(model.name)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.middle)
            if model.loading {
                ProgressView()
                    .progressViewStyle(.linear)
            }
            if let message = model.message {
                Text(message)
                    .font(.callout)
                    .foregroundColor(.secondary)
            }
            if model.revisions.isEmpty && !model.loading && model.message == nil {
                Text(L10n.t("没有可恢复的历史版本", "No restorable versions"))
                    .foregroundColor(.secondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(model.revisions.enumerated()), id: \.offset) { index, revision in
                        row(index: index, revision: revision)
                        Divider()
                    }
                }
            }
        }
        .padding(16)
    }

    private func row(index: Int, revision: FileRevision) -> some View {
        HStack(spacing: 10) {
            Text("#\(index + 1)")
                .font(.callout)
                .foregroundColor(.secondary)
                .frame(width: 32, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(Fmt.dateTime(revision.modified))
                Text("\(Fmt.bytes(revision.size)) · \(String(revision.rev.prefix(10)))" + (revision.editor.map { " · \($0)" } ?? ""))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            if model.busyRev == revision.rev {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button(L10n.t("恢复", "Restore")) {
                    Task { await model.restore(revision) }
                }
                .disabled(model.busyRev != nil)
            }
        }
        .padding(.vertical, 6)
    }
}
