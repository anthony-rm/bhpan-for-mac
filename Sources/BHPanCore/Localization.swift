import Foundation

public enum AppLanguage: String, CaseIterable, Sendable {
    case system
    case zh
    case en

    public var title: String {
        switch self {
        case .system: return L10n.t("跟随系统", "System")
        case .zh: return "中文"
        case .en: return "English"
        }
    }
}

/// Shared zh/en switch for every target (app UI, CLI and Core error text).
public enum L10n {
    public static var preference: AppLanguage = .system

    public static var resolved: String {
        switch preference {
        case .zh: return "zh"
        case .en: return "en"
        case .system:
            return (Locale.preferredLanguages.first?.hasPrefix("zh") ?? false) ? "zh" : "en"
        }
    }

    public static func t(_ zh: String, _ en: String) -> String {
        resolved == "zh" ? zh : en
    }

    public static func apply(_ raw: String) {
        preference = AppLanguage(rawValue: raw) ?? .system
    }
}
