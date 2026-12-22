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

    /// `dir/report.pdf` -> `dir/report (conflict 2026-12-22 2145).pdf`
    public static func conflictPath(for path: String, at date: Date, timeZone: TimeZone = .current) -> String {
        let parent = parent(of: path)
        let name = name(of: path)
        let (base, ext) = splitExtension(name)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HHmm"
        let stamp = formatter.string(from: date)
        let conflictName = "\(base) (conflict \(stamp))\(ext)"
        return join(parent, conflictName)
    }
}
