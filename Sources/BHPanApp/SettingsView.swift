import SwiftUI
import BHPanCore

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("同步到")
                TextField("", text: $model.localRootText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { model.setLocalRoot(model.localRootText) }
                Button("选择…") { model.chooseFolder() }
            }
            List {
                ForEach(LibraryCategory.allCases, id: \.self) { category in
                    let libraries = model.libraries.filter { $0.category == category }
                    if !libraries.isEmpty {
                        Section(category.folderName) {
                            ForEach(libraries) { library in
                                Toggle(isOn: binding(for: library)) {
                                    Text(library.name)
                                }
                            }
                        }
                    }
                }
            }
            HStack(spacing: 12) {
                Button("立即同步") { model.triggerSync() }
                    .disabled(model.syncing || model.session == nil)
                Button(model.paused ? "继续" : "暂停") { model.togglePause() }
                    .disabled(model.session == nil)
                Spacer()
                Button("退出登录") { model.logout() }
            }
            HStack(spacing: 8) {
                Text(model.statusText)
                    .foregroundColor(.secondary)
                if let error = model.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 560, minHeight: 420)
    }

    private func binding(for library: Library) -> Binding<Bool> {
        Binding(
            get: { model.enabledIds.contains(library.id) },
            set: { model.setLibrary(library, enabled: $0) }
        )
    }
}
