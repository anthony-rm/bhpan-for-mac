import Foundation
import Testing
@testable import BHPanCore

@Suite("Localization")
struct LocalizationTests {
    @Test func resolvesThreeLanguagesWithFrenchDictionaryAndOverride() {
        let previous = L10n.preference
        defer { L10n.preference = previous }

        L10n.preference = .zh
        #expect(L10n.t("取消", "Cancel") == "取消")

        L10n.preference = .en
        #expect(L10n.t("取消", "Cancel") == "Cancel")

        L10n.preference = .fr
        #expect(L10n.t("取消", "Cancel") == "Annuler")
        #expect(L10n.t("已是最新 · 12:00", "Up to date · 12:00") == "Up to date · 12:00")
        #expect(L10n.t("正在传输 \(2) 项", "\(2) transferring", "\(2) en cours") == "2 en cours")
    }

    @Test func languageListIncludesFrench() {
        #expect(AppLanguage.allCases.contains(.fr))
        #expect(AppLanguage(rawValue: "fr") == .fr)
        #expect(L10n.resolved == "fr" || L10n.resolved == "zh" || L10n.resolved == "en")
    }

    @Test func configDecodesOnboardingAndAccountFields() throws {
        let legacy = Data(#"{"localRoot":"~/x","syncIntervalSeconds":30}"#.utf8)
        let config = try JSONDecoder().decode(AppConfig.self, from: legacy)
        #expect(config.onboardingStep == 0)
        #expect(config.lastAccount == nil)
        #expect(config.hotkey == AppConfig.defaultHotkey)
    }
}
