import SwiftUI
import BHPanCore

struct SearchView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                TextField(L10n.t("搜索云盘", "Search drive"), text: $model.searchQuery)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await model.runSearch() } }
                Button(L10n.t("搜索", "Search")) {
                    Task { await model.runSearch() }
                }
                .disabled(model.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty || model.searchBusy)
            }
            if model.searchBusy {
                ProgressView()
                    .progressViewStyle(.linear)
            }
            if let message = model.searchMessage {
                Text(message)
                    .font(.callout)
                    .foregroundColor(.secondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(model.searchResults.enumerated()), id: \.offset) { _, result in
                        resultRow(result)
                        Divider()
                    }
                }
            }
        }
        .padding(16)
    }

    private func resultRow(_ result: SearchResult) -> some View {
        Button {
            model.openSearchResult(result)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: result.isDir ? "folder" : "doc")
                    .foregroundColor(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(result.name)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if let parent = result.parentPath, !parent.isEmpty {
                        Text(parent.replacingOccurrences(of: "gns://", with: ""))
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer()
                Text(result.isDir ? "—" : Fmt.bytes(result.size))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 5)
        }
        .buttonStyle(.plain)
    }
}
