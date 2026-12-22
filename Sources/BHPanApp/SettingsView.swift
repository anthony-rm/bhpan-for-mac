import SwiftUI
import BHPanCore

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                accountSection
                finderSection
                librariesSection
                mirrorSection
                languageSection
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minWidth: 640, minHeight: 500)
        .onAppear { model.refreshDomainStatus() }
    }

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("账户", "Account"))
                .font(.headline)
            HStack(spacing: 12) {
                Text(model.session?.account.isEmpty == false ? model.session!.account : L10n.t("已登录", "Signed in"))
                Spacer()
                Button(L10n.t("退出登录", "Sign out")) {
                    model.logout()
                }
            }
        }
    }

    private var finderSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("Finder 位置", "Finder location"))
                .font(.headline)
            HStack(spacing: 8) {
                Image(systemName: model.domainEnabled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundColor(model.domainEnabled ? .green : .orange)
                Text(model.domainEnabled
                     ? L10n.t("已显示在位置中", "Available under Locations")
                     : L10n.t("未启用", "Not enabled"))
                Spacer()
                if !model.domainEnabled {
                    Button(L10n.t("打开系统设置", "Open System Settings")) {
                        model.openExtensionsSettings()
                    }
                }
                Button(L10n.t("在 Finder 中打开", "Open in Finder")) {
                    model.openFinderLocation()
                }
                .disabled(!model.domainEnabled)
                Button(L10n.t("刷新", "Refresh")) {
                    model.refreshDomainStatus()
                    model.signalFinderRefresh()
                }
            }
        }
    }

    private var librariesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("文档库", "Libraries"))
                .font(.headline)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(LibraryCategory.allCases, id: \.self) { category in
                    let items = model.libraries.filter { $0.category == category }
                    if !items.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(category.folderName)
                                .font(.caption)
                                .foregroundColor(.secondary)
                            ForEach(items) { library in
                                Toggle(isOn: Binding(get: { model.isEnabled(library) },
                                                     set: { model.setLibrary(library, enabled: $0) })) {
                                    Text(library.name)
                                }
                                .toggleStyle(.checkbox)
                            }
                        }
                    }
                }
            }
        }
    }

    private var mirrorSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("本地镜像", "Local mirror"))
                .font(.headline)
            Toggle(isOn: Binding(get: { model.config.mirrorEnabled }, set: { model.setMirrorEnabled($0) })) {
                Text(L10n.t("将文档库同时同步到本地文件夹", "Also mirror libraries to a local folder"))
            }
            .toggleStyle(.checkbox)
            if model.config.mirrorEnabled {
                HStack(spacing: 8) {
                    TextField(L10n.t("本地文件夹", "Local folder"), text: $model.localRootText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { model.setLocalRoot(model.localRootText) }
                    Button(L10n.t("选择…", "Choose…")) {
                        model.chooseFolder()
                    }
                    Button(L10n.t("打开", "Open")) {
                        model.openSyncFolder()
                    }
                }
            }
        }
    }

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.t("语言", "Language"))
                .font(.headline)
            Picker("", selection: Binding(get: { model.config.language }, set: { model.setLanguage($0) })) {
                ForEach(AppLanguage.allCases, id: \.rawValue) { language in
                    Text(language.title).tag(language.rawValue)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: 320)
        }
    }
}
