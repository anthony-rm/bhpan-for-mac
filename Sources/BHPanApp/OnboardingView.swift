import SwiftUI
import BHPanCore

struct OnboardingView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Group {
            switch model.onboardingStep {
            case 0: welcome
            case 1: login
            case 2: libraries
            default: finder
            }
        }
        .frame(width: 560, height: 480)
        .padding(28)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 12) {
            Spacer()
            Image(systemName: "icloud.fill")
                .font(.system(size: 44))
                .foregroundColor(.accentColor)
            Text("bhpan")
                .font(.system(size: 34, weight: .semibold))
            Text(L10n.t("北航云盘，作为 Finder 中的位置。", "BUAA cloud, as a Finder location."))
                .font(.title3)
                .foregroundColor(.secondary)
            Spacer()
            HStack {
                Spacer()
                Button(L10n.t("开始", "Get started")) {
                    model.onboardingStep = 1
                }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
            }
        }
    }

    private var login: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.t("登录北航云盘", "Sign in to bhpan"))
                .font(.system(size: 24, weight: .semibold))
            Text(L10n.t("使用北航统一身份认证", "Authenticate with BUAA SSO"))
                .foregroundColor(.secondary)
            Button {
                Task { await model.submitBrowserLogin() }
            } label: {
                Text(L10n.t("通过浏览器登录", "Sign in with browser"))
                    .frame(maxWidth: 260)
            }
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(model.loginBusy)

            Button(L10n.t("使用学号密码", "Use student ID and password")) {
                model.showPasswordLogin.toggle()
            }
            .buttonStyle(.link)

            if model.showPasswordLogin {
                VStack(alignment: .leading, spacing: 10) {
                    TextField(L10n.t("学号", "Student ID"), text: $model.loginAccount)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                        .disabled(model.loginBusy)
                    SecureField(L10n.t("密码", "Password"), text: $model.loginPassword)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                        .disabled(model.loginBusy)
                        .onSubmit { Task { await model.submitPasswordLogin() } }
                    Button(L10n.t("登录", "Sign in")) {
                        Task { await model.submitPasswordLogin() }
                    }
                    .disabled(model.loginAccount.trimmingCharacters(in: .whitespaces).isEmpty || model.loginPassword.isEmpty || model.loginBusy)
                }
            }

            HStack(spacing: 10) {
                if model.loginBusy {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("等待浏览器登录完成…", "Waiting for browser sign-in…"))
                        .foregroundColor(.secondary)
                }
                if let message = model.loginMessage {
                    Text(message)
                        .foregroundColor(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
        }
    }

    private var libraries: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("在 Finder 中显示哪些文档库？", "Which libraries should appear in Finder?"))
                .font(.system(size: 22, weight: .semibold))
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button(L10n.t("继续", "Continue")) {
                    model.finishLibrariesStep()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(model.enabledIds.isEmpty)
            }
        }
    }

    private var finder: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.t("在 Finder 中启用", "Enable in Finder"))
                .font(.system(size: 22, weight: .semibold))
            HStack(spacing: 8) {
                Image(systemName: model.domainEnabled ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundColor(model.domainEnabled ? .green : .orange)
                Text(model.domainEnabled
                     ? L10n.t("北航云盘已显示在位置中", "bhpan is available under Locations")
                     : L10n.t("请在系统设置中启用 bhpan", "Turn on bhpan in System Settings"))
            }
            if !model.domainEnabled {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.t("系统设置 → 通用 → 登录项与扩展 → 文件提供程序", "System Settings → General → Login Items & Extensions → File Providers"))
                        .font(.callout)
                        .foregroundColor(.secondary)
                    Button(L10n.t("打开系统设置", "Open System Settings")) {
                        model.openExtensionsSettings()
                    }
                }
                .padding(.top, 4)
            }
            Spacer()
            HStack {
                Button(L10n.t("打开 Finder", "Open Finder")) {
                    model.openFinderLocation()
                }
                .disabled(!model.domainEnabled)
                Spacer()
                Button(L10n.t("完成", "Done")) {
                    model.finishOnboarding()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}
