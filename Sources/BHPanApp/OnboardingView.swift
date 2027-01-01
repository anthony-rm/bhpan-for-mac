import SwiftUI
import BHPanCore

struct OnboardingView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            AppBackdrop()
            VStack(spacing: 0) {
                header
                    .padding(.top, DesignSpacing.chromeTop)
                Group {
                    stepView
                        .id(model.onboardingStep)
                        .transition(stepTransition)
                }
                .frame(maxWidth: 520, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, DesignSpacing.section)
                footer
                    .frame(maxWidth: 520, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, DesignSpacing.large)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, DesignSpacing.section)
            .padding(.bottom, DesignSpacing.section)
            .animation(reduceMotion ? nil : DesignMotion.standard, value: model.onboardingStep)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(width: 620, height: 560)
        .tint(AppTheme.brand)
        .onAppear {
            if model.session != nil && model.onboardingStep == 1 {
                model.setOnboardingStep(model.domainEnabled ? 3 : 2)
            }
        }
    }

    private var stepTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .move(edge: .leading).combined(with: .opacity)
            )
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: DesignSpacing.small) {
            OnboardingProgress(step: min(max(progressStep, 0), 3))
            Spacer()
            HStack(spacing: DesignSpacing.tight) {
                Image(systemName: "globe")
                    .font(.system(size: DesignSize.glyphSmall, weight: .medium))
                    .foregroundStyle(.secondary)
                Picker("", selection: Binding(get: { model.config.language },
                                              set: { model.setLanguage($0) })) {
                    ForEach(AppLanguage.allCases, id: \.rawValue) { language in
                        Text(language.title).tag(language.rawValue)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 120, alignment: .leading)
            }
        }
    }

    private var progressStep: Int {
        switch model.onboardingStep {
        case 0: return 0
        case 1: return 1
        case 2: return 2
        default: return 3
        }
    }

    @ViewBuilder private var stepView: some View {
        switch model.onboardingStep {
        case 0: welcome
        case 1: login
        case 2: finder
        default: ready
        }
    }

    // MARK: - Step 0: Welcome

    private var welcome: some View {
        VStack(spacing: 0) {
            AppIconMark(size: 84)
            Text("bhpan")
                .font(DesignFont.display)
                .padding(.top, DesignSpacing.large)
            Text(L10n.t("北航云盘，作为 Finder 中的位置。",
                        "BUAA cloud, as a Finder location.",
                        "Le cloud de l’université, comme emplacement Finder."))
                .font(.title3)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.top, DesignSpacing.tight)
            HStack(spacing: DesignSpacing.medium) {
                IconTile(systemName: "icloud.fill", tint: AppTheme.brand, size: DesignSize.dialogTile)
                VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                    Text("北航云盘")
                        .font(.headline)
                    Text(L10n.t("我的文档库 · 共享文档库 · 部门文档库",
                                "My libraries · Shared · Department",
                                "Mes bibliothèques · Partagées · Département"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: DesignSpacing.small)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(DesignSpacing.large)
            .frame(maxWidth: 440)
            .nativeGlassCard(cornerRadius: DesignRadius.card)
            .padding(.top, DesignSpacing.section)
            Text(L10n.t("文件保留在云端，按需读取，不会整份复制到本地磁盘。",
                        "Files stay in the cloud and are read on demand — nothing is copied to your disk.",
                        "Les fichiers restent dans le cloud et sont lus à la demande — rien n’est copié sur votre disque."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 420)
                .padding(.top, DesignSpacing.medium)
            Button {
                model.setOnboardingStep(1)
            } label: {
                Text(L10n.t("开始", "Get started", "Commencer"))
                    .frame(minWidth: 240)
            }
            .nativeProminentButton(tint: AppTheme.brand)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .padding(.top, DesignSpacing.medium)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Step 1: Login

    private var login: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.large) {
            VStack(alignment: .leading, spacing: DesignSpacing.tight) {
                Text(L10n.t("登录北航云盘", "Sign in to bhpan", "Se connecter à bhpan"))
                    .font(DesignFont.title)
                Text(L10n.t("使用北航统一身份认证", "Authenticate with BUAA SSO",
                            "Authentification unique de l’université"))
                    .foregroundStyle(.secondary)
            }
            if model.loginBusy {
                HStack(spacing: DesignSpacing.medium) {
                    ProgressView().controlSize(.small)
                    VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                        Text(model.showPasswordLogin
                             ? L10n.t("正在登录…", "Signing in…", "Connexion…")
                             : L10n.t("等待浏览器登录完成…", "Waiting for browser sign-in…",
                                      "En attente de la connexion dans le navigateur…"))
                            .font(.callout)
                        if !model.showPasswordLogin {
                            Text(L10n.t("在打开的浏览器页面中完成登录。",
                                        "Finish signing in in the browser window that opened.",
                                        "Terminez la connexion dans la fenêtre du navigateur ouverte."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: DesignSpacing.small)
                    Button(L10n.t("取消", "Cancel", "Annuler")) {
                        model.cancelLogin()
                    }
                    .nativeButton()
                    .controlSize(.small)
                }
                .padding(DesignSpacing.large)
                .nativeGlassCard(cornerRadius: DesignRadius.card)
            } else {
                Button {
                    model.startBrowserLogin()
                } label: {
                    Text(L10n.t("通过浏览器登录", "Sign in with browser", "Se connecter via le navigateur"))
                        .frame(maxWidth: .infinity)
                }
                .nativeProminentButton(tint: AppTheme.brand)
                .controlSize(.large)
                .frame(maxWidth: 340)
                Button(L10n.t("使用学号密码", "Use student ID and password",
                              "Utiliser identifiant et mot de passe")) {
                    model.showPasswordLogin.toggle()
                }
                .buttonStyle(.link)
                if model.showPasswordLogin {
                    VStack(alignment: .leading, spacing: DesignSpacing.medium) {
                        TextField(L10n.t("学号", "Student ID", "Identifiant"), text: $model.loginAccount)
                            .textFieldStyle(.roundedBorder)
                            .disabled(model.loginBusy)
                        SecureField(L10n.t("密码", "Password", "Mot de passe"), text: $model.loginPassword)
                            .textFieldStyle(.roundedBorder)
                            .disabled(model.loginBusy)
                            .onSubmit { model.startPasswordLogin() }
                        Button(L10n.t("登录", "Sign in", "Se connecter")) {
                            model.startPasswordLogin()
                        }
                        .nativeButton()
                        .disabled(model.loginAccount.trimmingCharacters(in: .whitespaces).isEmpty
                                  || model.loginPassword.isEmpty || model.loginBusy)
                    }
                    .padding(DesignSpacing.large)
                    .frame(maxWidth: 340, alignment: .leading)
                    .nativeGlassCard(cornerRadius: DesignRadius.card)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            if let message = model.loginMessage, !message.isEmpty {
                StatusLine(text: message, isError: true)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .frame(maxWidth: 500, alignment: .leading)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.loginMessage)
        .animation(reduceMotion ? nil : DesignMotion.standard, value: model.loginBusy)
        .animation(reduceMotion ? nil : DesignMotion.standard, value: model.showPasswordLogin)
    }

    // MARK: - Step 2: Finder

    private var finder: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.large) {
            VStack(alignment: .leading, spacing: DesignSpacing.tight) {
                Text(L10n.t("在 Finder 中启用", "Enable in Finder", "Activer dans le Finder"))
                    .font(DesignFont.title)
                Text(L10n.t("让北航云盘显示在访达的「位置」中。",
                            "Show bhpan under Locations in Finder.",
                            "Afficher bhpan dans « Emplacements » du Finder."))
                    .foregroundStyle(.secondary)
            }
            if model.domainEnabled {
                HStack(spacing: DesignSpacing.medium) {
                    IconTile(systemName: "folder.fill", tint: AppTheme.good, size: DesignSize.dialogTile)
                    VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                        Text("北航云盘")
                            .font(.headline)
                        Text(L10n.t("已显示在位置中", "Available under Locations",
                                    "Disponible dans « Emplacements »"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: DesignSpacing.small)
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(AppTheme.good)
                        .transition(.scale(scale: 0.55).combined(with: .opacity))
                }
                .padding(DesignSpacing.large)
                .frame(maxWidth: .infinity, alignment: .leading)
                .nativeGlassCard(cornerRadius: DesignRadius.card)
                .transition(.opacity.combined(with: .move(edge: .top)))
                if model.sidebarCloudStorageVisible == false {
                    HStack(spacing: DesignSpacing.small) {
                        Image(systemName: "sidebar.left")
                            .foregroundStyle(AppTheme.warn)
                        Text(L10n.t("访达侧边栏的「云存储」分组未开启，位置不会出现在侧边栏。",
                                    "Finder’s “Cloud Storage” sidebar section is off, so this location stays hidden from the sidebar.",
                                    "La section « Stockage cloud » de la barre latérale du Finder est désactivée : cet emplacement y reste masqué."))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: DesignSpacing.small)
                        Button(L10n.t("开启", "Turn On", "Activer")) {
                            model.enableFinderSidebarDisplay()
                        }
                        .nativeButton()
                    }
                    .padding(DesignSpacing.large)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .nativeGlassCard(cornerRadius: DesignRadius.card)
                }
            } else {
                HStack(spacing: DesignSpacing.small) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(AppTheme.warn)
                    Text(L10n.t("还需要在系统设置中开启一次",
                                "One switch needs to be turned on in System Settings",
                                "Un interrupteur est à activer dans Réglages Système"))
                }
                VStack(alignment: .leading, spacing: DesignSpacing.medium) {
                    OnboardingStepRow(number: 1,
                                      text: L10n.t("点击下方的「打开系统设置」。",
                                                   "Click “Open System Settings” below.",
                                                   "Cliquez sur « Ouvrir Réglages Système » ci-dessous."))
                    OnboardingStepRow(number: 2,
                                      text: L10n.t("在「通用 → 登录项与扩展」里找到 bhpan，打开它旁边的开关（法语系统为 « Général → Ouverture »）。",
                                                   "In General → Login Items & Extensions, find bhpan and turn on its switch.",
                                                   "Dans Général → Ouverture, trouvez bhpan et activez son interrupteur."))
                    OnboardingStepRow(number: 3,
                                      text: L10n.t("回到这个窗口，状态会自动更新；也可以点「我已开启，检查」。",
                                                   "Come back to this window — the status updates by itself, or click “I turned it on — check”.",
                                                   "Revenez dans cette fenêtre — l’état se met à jour, ou cliquez sur « Je l’ai activé, vérifier »."))
                }
                .padding(DesignSpacing.large)
                .frame(maxWidth: .infinity, alignment: .leading)
                .nativeGlassCard(cornerRadius: DesignRadius.card)
                Text(L10n.t("开关呈灰色时，请在「隐私与安全性 → 扩展」中允许 bhpan。",
                            "If the switch is greyed out, allow bhpan under Privacy & Security → Extensions.",
                            "Si l’interrupteur est grisé, autorisez bhpan dans Confidentialité et sécurité → Extensions."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(spacing: DesignSpacing.small) {
                    Button(L10n.t("打开系统设置", "Open System Settings", "Ouvrir Réglages Système")) {
                        model.openExtensionsSettings()
                    }
                    .nativeProminentButton(tint: AppTheme.brand)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    Button {
                        model.verifyFinderEnabled()
                    } label: {
                        HStack(spacing: DesignSpacing.tight) {
                            if model.finderCheckRunning {
                                ProgressView().controlSize(.small)
                            }
                            Text(L10n.t("我已开启，检查", "I turned it on — check",
                                        "Je l’ai activé, vérifier"))
                        }
                    }
                    .nativeButton()
                    .disabled(model.finderCheckRunning)
                }
                if let message = model.finderCheckMessage {
                    StatusLine(text: message, isError: true)
                        .transition(.opacity)
                }
            }
            Text(L10n.t("文件保留在云端，按需读取，不会整份复制到本地磁盘。",
                        "Files stay in the cloud and are read on demand — nothing is copied to your disk.",
                        "Les fichiers restent dans le cloud et sont lus à la demande — rien n’est copié sur votre disque."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: 500, alignment: .leading)
        .animation(reduceMotion ? nil : DesignMotion.settle, value: model.domainEnabled)
        .animation(reduceMotion ? nil : DesignMotion.fade, value: model.finderCheckMessage)
    }

    // MARK: - Step 3: Ready

    private var ready: some View {
        VStack(alignment: .leading, spacing: DesignSpacing.large) {
            VStack(alignment: .leading, spacing: DesignSpacing.tight) {
                Text(L10n.t("一切就绪", "You’re all set", "Tout est prêt"))
                    .font(DesignFont.title)
                Text(L10n.t("北航云盘已经可以在 Finder 中使用了。",
                            "bhpan is ready to use in Finder.",
                            "bhpan est prêt à être utilisé dans le Finder."))
                    .foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: DesignSpacing.small) {
                readyRow(symbol: model.session != nil ? "checkmark.circle.fill" : "xmark.circle.fill",
                         tint: model.session != nil ? AppTheme.good : DesignPalette.danger,
                         title: L10n.t("已登录", "Signed in", "Connecté"),
                         detail: accountDetail)
                Divider()
                HStack(alignment: .top, spacing: DesignSpacing.small) {
                    Image(systemName: model.domainEnabled ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(model.domainEnabled ? AppTheme.good : AppTheme.warn)
                        .frame(width: DesignSize.sidebarGlyph)
                    VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                        Text(L10n.t("Finder 位置", "Finder location", "Emplacement Finder"))
                            .font(.callout.weight(.medium))
                        Text(model.domainEnabled
                             ? L10n.t("可在「位置」中打开", "Available under Locations",
                                      "Disponible dans « Emplacements »")
                             : L10n.t("尚未启用", "Not enabled yet", "Pas encore activé"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: DesignSpacing.small)
                    if !model.domainEnabled {
                        Button(L10n.t("配置", "Set Up", "Configurer")) {
                            model.setOnboardingStep(2)
                        }
                        .nativeButton()
                        .controlSize(.small)
                    }
                }
                Divider()
                HStack(spacing: DesignSpacing.small) {
                    Image(systemName: testSymbol)
                        .foregroundStyle(testTint)
                        .frame(width: DesignSize.sidebarGlyph)
                    VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                        Text(L10n.t("试发一个 1 MB 文件", "Try a 1 MB upload", "Essayer un envoi de 1 Mo"))
                            .font(.callout.weight(.medium))
                        if let result = model.uploadTestResult {
                            Text(result.detail)
                                .font(.caption)
                                .foregroundStyle(result.ok ? .secondary : DesignPalette.danger)
                                .lineLimit(2)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                        if let running = model.runningDiagnostic {
                            Text(running)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: DesignSpacing.small)
                    if model.runningDiagnostic != nil {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(model.uploadTestResult == nil
                               ? L10n.t("发送测试", "Send Test", "Envoyer le test")
                               : L10n.t("重新测试", "Test Again", "Retester")) {
                            model.runUploadDiagnostic()
                        }
                        .nativeButton()
                        .controlSize(.small)
                        .disabled(model.session == nil)
                    }
                }
            }
            .padding(DesignSpacing.large)
            .frame(maxWidth: .infinity, alignment: .leading)
            .nativeGlassCard(cornerRadius: DesignRadius.card)
        }
        .frame(maxWidth: 500, alignment: .leading)
        .animation(reduceMotion ? nil : DesignMotion.settle, value: model.uploadTestResult)
        .animation(reduceMotion ? nil : DesignMotion.settle, value: model.domainEnabled)
    }

    private var accountDetail: String {
        guard let session = model.session else {
            return L10n.t("未登录", "Not signed in", "Non connecté")
        }
        if let quota = model.quota, quota.allocated > 0 {
            return "\(session.account) · \(Fmt.bytes(quota.used)) / \(Fmt.bytes(quota.allocated))"
        }
        return session.account
    }

    private var testSymbol: String {
        if let result = model.uploadTestResult {
            return result.ok ? "checkmark.circle.fill" : "xmark.circle.fill"
        }
        return "arrow.up.circle"
    }

    private var testTint: Color {
        if let result = model.uploadTestResult {
            return result.ok ? AppTheme.good : DesignPalette.danger
        }
        return AppTheme.brand
    }

    private func readyRow(symbol: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: DesignSpacing.small) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .frame(width: DesignSize.sidebarGlyph)
            VStack(alignment: .leading, spacing: DesignSpacing.hair) {
                Text(title)
                    .font(.callout.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Footer

    @ViewBuilder private var footer: some View {
        switch model.onboardingStep {
        case 0:
            EmptyView()
        case 1:
            HStack(spacing: DesignSpacing.small) {
                Button(L10n.t("上一步", "Back", "Précédent")) {
                    model.setOnboardingStep(0)
                }
                .nativeButton()
                .disabled(model.loginBusy)
                Spacer()
            }
        case 2:
            HStack(spacing: DesignSpacing.small) {
                if model.session == nil {
                    Button(L10n.t("上一步", "Back", "Précédent")) {
                        model.setOnboardingStep(1)
                    }
                    .nativeButton()
                }
                if !model.domainEnabled {
                    Button(L10n.t("稍后再说", "Later", "Plus tard")) {
                        model.deferFinderSetup()
                    }
                    .buttonStyle(.link)
                }
                Spacer()
                if model.domainEnabled {
                    Button(L10n.t("继续", "Continue", "Continuer")) {
                        model.setOnboardingStep(3)
                    }
                    .nativeProminentButton(tint: AppTheme.brand)
                    .keyboardShortcut(.defaultAction)
                }
            }
        default:
            HStack(spacing: DesignSpacing.small) {
                if !model.domainEnabled {
                    Button(L10n.t("配置 Finder", "Set Up Finder", "Configurer le Finder")) {
                        model.setOnboardingStep(2)
                    }
                    .nativeButton()
                }
                Spacer()
                Button(L10n.t("打开 Finder", "Open Finder", "Ouvrir le Finder")) {
                    model.openFinderLocation()
                }
                .nativeButton()
                .disabled(!model.domainEnabled)
                Button(L10n.t("完成", "Done", "Terminer")) {
                    model.finishOnboarding()
                }
                .nativeProminentButton(tint: AppTheme.brand)
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}

private struct OnboardingProgress: View {
    let step: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let titles: [(zh: String, en: String, fr: String)] = [
        ("欢迎", "Welcome", "Bienvenue"),
        ("登录", "Sign in", "Connexion"),
        ("Finder", "Finder", "Finder"),
        ("就绪", "Ready", "Prêt"),
    ]

    var body: some View {
        HStack(spacing: DesignSpacing.tight) {
            ForEach(0..<4, id: \.self) { index in
                HStack(spacing: DesignSpacing.tight) {
                    Circle()
                        .fill(index <= step ? AppTheme.brand : DesignPalette.chip)
                        .frame(width: 6, height: 6)
                    Text(L10n.t(Self.titles[index].zh, Self.titles[index].en, Self.titles[index].fr))
                        .font(.caption.weight(index == step ? .semibold : .regular))
                        .foregroundStyle(index == step ? AppTheme.brand : .secondary)
                }
                if index < 3 {
                    Rectangle()
                        .fill(index < step ? AppTheme.brand : DesignPalette.chip)
                        .frame(width: 14, height: 1)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(L10n.t("第 \(step + 1) 步，共 4 步", "Step \(step + 1) of 4", "Étape \(step + 1) sur 4")))
        .animation(reduceMotion ? nil : DesignMotion.quick, value: step)
    }
}

private struct OnboardingStepRow: View {
    let number: Int
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: DesignSpacing.medium) {
            Text("\(number)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(AppTheme.brand)
                .frame(width: 20, height: 20)
                .background(DesignPalette.brandTint, in: Circle())
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
