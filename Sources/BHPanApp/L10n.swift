import Foundation
import BHPanCore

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

    static func relative(_ date: Date, now: Date = Date()) -> String {
        let seconds = Int(max(now.timeIntervalSince(date), 0))
        if seconds < 60 { return L10n.t("刚刚", "Just now", "À l’instant") }
        if seconds < 3600 {
            return L10n.t("\(seconds / 60) 分钟前", "\(seconds / 60) min ago", "il y a \(seconds / 60) min")
        }
        if seconds < 86400 {
            return L10n.t("\(seconds / 3600) 小时前", "\(seconds / 3600) h ago", "il y a \(seconds / 3600) h")
        }
        return L10n.t("\(seconds / 86400) 天前", "\(seconds / 86400) d ago", "il y a \(seconds / 86400) j")
    }
}
