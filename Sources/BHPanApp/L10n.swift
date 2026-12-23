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

enum Fmt {
    static func bytes(_ value: Int64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var amount = Double(max(value, 0))
        var index = 0
        while amount >= 1024 && index < units.count - 1 {
            amount /= 1024
            index += 1
        }
        if index == 0 { return "\(Int(amount)) B" }
        let format: String
        if amount >= 100 { format = "%.0f %@" }
        else if amount >= 10 { format = "%.1f %@" }
        else { format = "%.2f %@" }
        return String(format: format, amount, units[index])
    }

    static func percent(_ fraction: Double) -> String {
        let value = fraction * 100
        if value >= 10 { return String(format: "%.0f%%", value) }
        if value >= 0.1 { return String(format: "%.1f%%", value) }
        return String(format: "%.2f%%", value)
    }

    static func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func date(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    static func dateTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
