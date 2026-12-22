import Foundation

enum AppLanguage: String, CaseIterable {
    case system
    case zh
    case en

    var title: String {
        switch self {
        case .system: return L10n.t("跟随系统", "System")
        case .zh: return "中文"
        case .en: return "English"
        }
    }
}

enum L10n {
    static var preference: AppLanguage = .system

    static var resolved: String {
        switch preference {
        case .zh: return "zh"
        case .en: return "en"
        case .system:
            return (Locale.preferredLanguages.first?.hasPrefix("zh") ?? false) ? "zh" : "en"
        }
    }

    static func t(_ zh: String, _ en: String) -> String {
        resolved == "zh" ? zh : en
    }

    static func apply(_ raw: String) {
        preference = AppLanguage(rawValue: raw) ?? .system
    }
}
