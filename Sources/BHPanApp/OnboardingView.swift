import SwiftUI
import BHPanCore

struct OnboardingView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ZStack {
            AppBackdrop()
            VStack(spacing: 0) {
                OnboardingProgress(step: progressStep)
                    .padding(.top, 38)
                Group {
                    switch model.onboardingStep {
                    case 0: welcome
                    case 1: login
                    default: finder
                    }
                }
                .frame(maxWidth: 500, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 26)
                if model.onboardingStep != 0 {
                    footer
                        .frame(maxWidth: 500, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.top, 18)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 36)
            .padding(.bottom, 26)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(width: 620, height: 540)
        .tint(AppTheme.brand)
    }

    private var progressStep: Int {
        switch model.onboardingStep {
        case 0: return 0
        case 1: return 1
        default: return 2
        }
    }

    // MARK: - Steps

    private var welcome: some View {
        VStack(spacing: 0) {
            AppIconMark(size: 88)
            Text("bhpan")
                .font(.system(size: 34, weight: .bold))
                .padding(.top, 16)
            Text(L10n.t("北航云盘，作为 Finder 中的位置。", "BUAA cloud, as a Finder location."))
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, 6)
            HStack(spacing: 12) {
                IconTile(systemName: "icloud.fill", tint: AppTheme.brand, size: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("北航云盘")
                        .font(.headline)
                    Text(L10n.t("我的文档库 · 共享文档库 · 部门文档库", "My libraries · Shared · Department"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(16)
            .frame(maxWidth: 440)
            .nativeGlassCard(cornerRadius: 18)
            .padding(.top, 24)
            Button {
                model.onboardingStep = 1
            } label: {
                Text(L10n.t("开始", "Get started"))
                    .frame(minWidth: 240)
            }
            .nativeProminentButton(tint: AppTheme.brand)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .padding(.top, 26)
        }
        .frame(maxWidth: .infinity)
    }

    private var login: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.t("登录北航云盘", "Sign in to bhpan"))
                .font(.system(size: 26, weight: .semibold))
            Text(L10n.t("使用北航统一身份认证", "Authenticate with BUAA SSO"))
                .foregroundStyle(.secondary)
            Button {
                Task { await model.submitBrowserLogin() }
            } label: {
                Text(L10n.t("通过浏览器登录", "Sign in with browser"))
                    .frame(maxWidth: .infinity)
            }
            .nativeProminentButton(tint: AppTheme.brand)
            .controlSize(.large)
            .disabled(model.loginBusy)
            .frame(maxWidth: 340)
            Button(L10n.t("使用学号密码", "Use student ID and password")) {
                model.showPasswordLogin.toggle()
            }
            .buttonStyle(.link)
            if model.showPasswordLogin {
                VStack(alignment: .leading, spacing: 10) {
                    TextField(L10n.t("学号", "Student ID"), text: $model.loginAccount)
                        .textFieldStyle(.roundedBorder)
                        .disabled(model.loginBusy)
                    SecureField(L10n.t("密码", "Password"), text: $model.loginPassword)
                        .textFieldStyle(.roundedBorder)
                        .disabled(model.loginBusy)
                        .onSubmit { Task { await model.submitPasswordLogin() } }
                    Button(L10n.t("登录", "Sign in")) {
                        Task { await model.submitPasswordLogin() }
                    }
                    .nativeButton()
                    .disabled(model.loginAccount.trimmingCharacters(in: .whitespaces).isEmpty
                              || model.loginPassword.isEmpty || model.loginBusy)
                }
                .padding(14)
                .frame(maxWidth: 340, alignment: .leading)
                .nativeGlassCard(cornerRadius: 14)
            }
            if model.loginBusy {
                HStack(spacing: 7) {
                    ProgressView().controlSize(.small)
                    Text(model.showPasswordLogin
                         ? L10n.t("正在登录…", "Signing in…")
                         : L10n.t("等待浏览器登录完成…", "Waiting for browser sign-in…"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            if let message = model.loginMessage {
                StatusLine(text: message, isError: true)
            }
        }
        .frame(maxWidth: 500, alignment: .leading)
    }

    private var finder: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.t("在 Finder 中启用", "Enable in Finder"))
                .font(.system(size: 26, weight: .semibold))
            if model.domainEnabled {
                HStack(spacing: 12) {
                    IconTile(systemName: "folder.fill", tint: AppTheme.good, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("北航云盘")
                            .font(.headline)
                        Text(L10n.t("已显示在位置中", "Available under Locations"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(AppTheme.good)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .nativeGlassCard(cornerRadius: 16)
                if model.sidebarCloudStorageVisible == false {
                    HStack(spacing: 8) {
                        Image(systemName: "sidebar.left")
                            .foregroundStyle(AppTheme.warn)
                        Text(L10n.t("访达侧边栏的「云存储」分组未开启，位置不会出现在侧边栏。",
                                    "Finder’s “Cloud Storage” sidebar section is off, so the location stays hidden from the sidebar."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        Button(L10n.t("开启", "Turn On")) {
                            model.enableFinderSidebarDisplay()
                        }
                        .nativeButton()
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nativeGlassCard(cornerRadius: 16)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(AppTheme.warn)
                    Text(L10n.t("还需要在系统设置中开启一次", "One switch needs to be turned on in System Settings"))
                }
                VStack(alignment: .leading, spacing: 12) {
                    OnboardingStepRow(number: 1,
                                      text: L10n.t("点击下方的「打开系统设置」。", "Click “Open System Settings” below."))
                    OnboardingStepRow(number: 2,
                                      text: L10n.t("在「通用 → 登录项与扩展」的列表里找到 bhpan，打开它旁边的开关（系统语言为法语时该面板叫 « Général → Ouverture »）。",
                                                   "In General → Login Items & Extensions, find bhpan and turn on its switch (in French the pane is Général → Ouverture)."))
                    OnboardingStepRow(number: 3,
                                      text: L10n.t("回到这个窗口，状态会自动更新。", "Come back to this window — the status updates by itself."))
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .nativeGlassCard(cornerRadius: 16)
                Button(L10n.t("打开系统设置", "Open System Settings")) {
                    model.openExtensionsSettings()
                }
                .nativeProminentButton(tint: AppTheme.brand)
                .controlSize(.large)
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(maxWidth: 500, alignment: .leading)
    }

    // MARK: - Footer

    @ViewBuilder private var footer: some View {
        switch model.onboardingStep {
        case 0:
            EmptyView()
        case 1:
            HStack(spacing: 10) {
                Button(L10n.t("上一步", "Back")) {
                    model.onboardingStep = 0
                }
                .nativeButton()
                Spacer()
            }
        default:
            HStack(spacing: 10) {
                Spacer()
                Button(L10n.t("打开 Finder", "Open Finder")) {
                    model.openFinderLocation()
                }
                .nativeButton()
                .disabled(!model.domainEnabled)
                if model.domainEnabled {
                    Button(L10n.t("完成", "Done")) {
                        model.finishOnboarding()
                    }
                    .nativeProminentButton(tint: AppTheme.brand)
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button(L10n.t("完成", "Done")) {
                        model.finishOnboarding()
                    }
                    .nativeButton()
                }
            }
        }
    }
}

private struct OnboardingProgress: View {
    let step: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(index == step ? AppTheme.brand : Color.primary.opacity(0.14))
                    .frame(width: index == step ? 22 : 6, height: 4)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: step)
        .accessibilityHidden(true)
    }
}

private struct OnboardingStepRow: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(number)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.brand)
                .frame(width: 20, height: 20)
                .background(AppTheme.brand.opacity(0.14), in: Circle())
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
