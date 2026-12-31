import Foundation

public enum PathRules {
    public static func isIgnored(name: String) -> Bool {
        if name == ".DS_Store" || name == "__MACOSX" || name == ".Trashes" || name == ".Spotlight-V100" || name == ".fseventsd" {
            return true
        }
        return name.hasPrefix("._") || name.hasPrefix(".bhpan")
    }

    public static func isIgnored(path: String) -> Bool {
        for part in path.split(separator: "/") where isIgnored(name: String(part)) {
            return true
        }
        return false
    }

    public static func sanitizeComponent(_ name: String) -> String {
        name.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
    }

    public static func join(_ base: String, _ name: String) -> String {
        base.isEmpty ? name : base + "/" + name
    }

    public static func parent(of path: String) -> String {
        guard let idx = path.lastIndex(of: "/") else { return "" }
        return String(path[..<idx])
    }

    public static func name(of path: String) -> String {
        if let idx = path.lastIndex(of: "/") { return String(path[path.index(after: idx)...]) }
        return path
    }

    public static func depth(of path: String) -> Int {
        path.split(separator: "/").count
    }

    public static func splitExtension(_ name: String) -> (base: String, ext: String) {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return (name, "") }
        return (String(name[..<dot]), String(name[dot...]))
    }

    /// `report.pdf` -> `report (conflict 2026-12-22 21.45.03).pdf`
    public static func conflictFileName(for name: String, at date: Date, timeZone: TimeZone = .current) -> String {
        let (base, ext) = splitExtension(name)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let stamp = formatter.string(from: date)
        return "\(base) (conflict \(stamp))\(ext)"
    }

    /// `dir/report.pdf` -> `dir/report (conflict 2026-12-22 21.45.03).pdf`
    public static func conflictPath(for path: String, at date: Date, timeZone: TimeZone = .current) -> String {
        join(parent(of: path), conflictFileName(for: name(of: path), at: date, timeZone: timeZone))
    }

    /// `report (conflict 2026-12-22 21.45.03).pdf` -> `report.pdf`; nil when not a conflict copy.
    public static func originalName(fromConflict name: String) -> String? {
        let pattern = #" \(conflict \d{4}-\d{2}-\d{2} \d{2}\.\d{2}\.\d{2}\)"#
        guard let range = name.range(of: pattern, options: .regularExpression) else { return nil }
        return String(name[..<range.lowerBound]) + String(name[range.upperBound...])
    }

    public static func isConflictName(_ name: String) -> Bool {
        originalName(fromConflict: name) != nil
    }
}
