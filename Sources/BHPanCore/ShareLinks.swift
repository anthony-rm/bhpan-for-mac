import Foundation

public struct ShareLink: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var url: String
    public var title: String
    public var password: String?
    public var addedAt: Double

    public init(id: String, url: String, title: String, password: String? = nil,
                addedAt: Double = Date().timeIntervalSince1970) {
        self.id = id
        self.url = url
        self.title = title
        self.password = password
        self.addedAt = addedAt
    }

    public var server: String {
        if let scheme = URL(string: url)?.scheme, let host = URL(string: url)?.host {
            return "\(scheme)://\(host)"
        }
        return AuthFlow.defaultServer
    }
}

/// Public metadata of a share link (`GET /api/shared-link/v1/links/<id>` needs no token).
public struct ShareLinkInfo: Decodable, Equatable, Sendable {
    public var id: String
    public var title: String?
    public var expiresAt: String?
    public var passwordRequired: Bool
    public var verifyMobile: Bool
    public var itemType: String?
    public var belongsTo: String?
    public var type: String?

    private struct Item: Decodable {
        let belongs_to: String?
        let type: String?
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, type, item
        case expiresAt = "expires_at"
        case passwordRequired = "password_required"
        case verifyMobile = "verify_mobile"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title)
        expiresAt = try c.decodeIfPresent(String.self, forKey: .expiresAt)
        passwordRequired = try c.decodeIfPresent(Bool.self, forKey: .passwordRequired) ?? false
        verifyMobile = try c.decodeIfPresent(Bool.self, forKey: .verifyMobile) ?? false
        type = try c.decodeIfPresent(String.self, forKey: .type)
        let item = try c.decodeIfPresent(Item.self, forKey: .item)
        itemType = item?.type
        belongsTo = item?.belongs_to
    }

    /// `expires_at` of "1970-01-01T08:00:00+08:00" means never.
    public var expiresDate: Date? {
        guard let date = ShareLinkParsing.date(expiresAt), date.timeIntervalSince1970 > 0 else { return nil }
        return date
    }

    public func isExpired(now: Date = Date()) -> Bool {
        guard let expiresDate else { return false }
        return expiresDate < now
    }
}

public enum ShareLinkError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL
    case notFound
    case expired
    case passwordRequired
    case wrongPassword
    case mobileVerification
    case notAuthorized
    case api(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return L10n.t("链接格式不正确", "Invalid link format")
        case .notFound: return L10n.t("链接不存在或已失效", "Link does not exist or is no longer valid")
        case .expired: return L10n.t("链接已过期", "Link has expired")
        case .passwordRequired: return L10n.t("该链接需要提取码", "This link requires an extraction code")
        case .wrongPassword: return L10n.t("提取码不正确", "Incorrect extraction code")
        case .mobileVerification: return L10n.t("该链接需要手机验证，暂不支持", "This link requires phone verification, which is not supported")
        case .notAuthorized: return L10n.t("链接访问令牌无效", "Invalid link access token")
        case .api(let message): return message
        }
    }
}

public enum ShareLinkParsing {
    public static func date(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: raw)
    }
}

/// Password gate page served by `GET /link/<id>`: `POST /link` with these hidden fields
/// plus `password` answers 302 and sets the `link_token:<id>` cookie.
public struct LinkPasswordForm: Equatable, Sendable {
    public var fields: [String: String]
    public var hasPasswordField: Bool
}

public final class ShareLinkStore: @unchecked Sendable {
    private struct File: Codable {
        var version: Int = 1
        var links: [ShareLink]
    }

    public let paths: BHPanPaths

    public init(paths: BHPanPaths = .standard()) {
        self.paths = paths
    }

    public var fileURL: URL { paths.linksFile }

    public func load() -> [ShareLink] {
        (try? JSONFile.load(File.self, from: paths.linksFile))?.links ?? []
    }

    public func save(_ links: [ShareLink]) throws {
        try paths.ensureRoot()
        try JSONFile.save(File(links: links), to: paths.linksFile, secure: true)
    }

    public func add(_ link: ShareLink) throws -> [ShareLink] {
        var links = load()
        links.removeAll { $0.id == link.id }
        links.append(link)
        links.sort { $0.addedAt < $1.addedAt }
        try save(links)
        return links
    }

    public func remove(id: String) throws -> [ShareLink] {
        var links = load()
        links.removeAll { $0.id == id }
        try save(links)
        return links
    }
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// Anonymous access to a share link: mint a `link_token:<id>` (revisiting `/link/<id>`,
/// or POSTing the password form when protected) and call the efast API with it as Bearer.
public actor ShareLinkClient {
    private struct CachedToken {
        var token: String
        var expiresAt: Date
    }

    private let base: String
    private let http: URLSession
    private let cookieStorage: HTTPCookieStorage?
    private let redirectDelegate = NoRedirectDelegate()
    private var tokens: [String: CachedToken] = [:]

    public init(server: String = AuthFlow.defaultServer, http: URLSession? = nil) {
        var base = server
        while base.hasSuffix("/") { base.removeLast() }
        self.base = base
        if let http {
            self.http = http
            self.cookieStorage = http.configuration.httpCookieStorage
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 30
            config.timeoutIntervalForResource = 600
            config.httpCookieAcceptPolicy = .always
            self.cookieStorage = config.httpCookieStorage
            self.http = URLSession(configuration: config)
        }
    }

    // MARK: - Link id

    /// Accepts a full `/link/<id>` URL, an `/anyshare/link/<id>` URL, or a bare id.
    public static func linkID(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var candidate = trimmed
        if let range = trimmed.range(of: "/link/") {
            candidate = String(trimmed[range.upperBound...])
        }
        if let cut = candidate.firstIndex(where: { $0 == "?" || $0 == "#" || $0 == "/" }) {
            candidate = String(candidate[..<cut])
        }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        guard candidate.count >= 16, candidate.count <= 64,
              candidate.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return candidate
    }

    // MARK: - Metadata

    public func info(linkID: String) async throws -> ShareLinkInfo {
        guard let url = URL(string: base + "/api/shared-link/v1/links/" + linkID) else {
            throw ShareLinkError.invalidURL
        }
        let (data, response) = try await http.data(for: URLRequest(url: url))
        guard let httpResponse = response as? HTTPURLResponse else { throw ShareLinkError.api(L10n.t("无效响应", "Invalid response")) }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let (code, message) = Self.parseError(data)
            if code == 400007001 || httpResponse.statusCode == 404 { throw ShareLinkError.notFound }
            throw ShareLinkError.api(message ?? "HTTP \(httpResponse.statusCode)")
        }
        return try JSONDecoder().decode(ShareLinkInfo.self, from: data)
    }

    // MARK: - Token

    public func token(for link: ShareLink) async throws -> String {
        if let cached = tokens[link.id], cached.expiresAt > Date() {
            return cached.token
        }
        return try await mintToken(for: link)
    }

    public func invalidate(_ linkID: String) {
        tokens.removeValue(forKey: linkID)
    }

    private func cachedCookieToken(linkID: String) -> (token: String, expiresAt: Date)? {
        let name = "link_token:" + linkID
        guard let cookie = cookieStorage?.cookies?.first(where: { $0.name == name }) else { return nil }
        let expiresAt = cookie.expiresDate ?? Date().addingTimeInterval(3000)
        guard expiresAt > Date().addingTimeInterval(30) else { return nil }
        return (cookie.value, expiresAt)
    }

    private func mintToken(for link: ShareLink) async throws -> String {
        guard let url = URL(string: base + "/link/" + link.id) else { throw ShareLinkError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let (data, _) = try await http.data(for: request, delegate: redirectDelegate)
        if let found = cachedCookieToken(linkID: link.id) {
            tokens[link.id] = CachedToken(token: found.token, expiresAt: found.expiresAt)
            return found.token
        }
        guard let html = String(data: data, encoding: .utf8),
              let form = Self.parsePasswordForm(html) else {
            throw ShareLinkError.notFound
        }
        guard let password = link.password, !password.isEmpty else {
            throw ShareLinkError.passwordRequired
        }
        var fields = form.fields
        fields["password"] = password
        guard let postURL = URL(string: base + "/link") else { throw ShareLinkError.invalidURL }
        var post = URLRequest(url: postURL)
        post.httpMethod = "POST"
        post.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        post.httpBody = Data(Self.encodedForm(fields).utf8)
        _ = try await http.data(for: post, delegate: redirectDelegate)
        if let found = cachedCookieToken(linkID: link.id) {
            tokens[link.id] = CachedToken(token: found.token, expiresAt: found.expiresAt)
            return found.token
        }
        throw ShareLinkError.wrongPassword
    }

    // MARK: - Content

    public func entries(for link: ShareLink) async throws -> [DirEntry] {
        let data = try await apiData(link: link, method: "GET", path: "/api/efast/v1/entry-item")
        return try Self.parseEntryItems(data)
    }

    public func listDir(_ link: ShareLink, docid: String) async throws -> [DirEntry] {
        let data = try await apiData(link: link, method: "POST", path: "/api/efast/v1/dir/list", body: ["docid": docid, "attr": false])
        return try Self.parseDirList(data)
    }

    public func download(_ link: ShareLink, docid: String, rev: String?, to destination: URL) async throws -> Int64 {
        try await downloadCancellable(link, docid: docid, rev: rev, to: destination, isCancelled: nil)
    }

    public func downloadCancellable(_ link: ShareLink, docid: String, rev: String?, to destination: URL,
                                    isCancelled: (@Sendable () async -> Bool)?) async throws -> Int64 {
        try Task.checkCancellation()
        if let isCancelled, await isCancelled() { throw CancellationError() }
        var body: [String: Any] = ["docid": docid, "authtype": "QUERY_STRING", "use_https": true]
        if let rev, !rev.isEmpty { body["rev"] = rev }
        let data = try await apiData(link: link, method: "POST", path: "/api/efast/v1/file/osdownload", body: body)
        struct Response: Decodable {
            let authrequest: [String]
            let size: Int64?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        guard response.authrequest.count >= 2, let url = URL(string: response.authrequest[1]) else {
            throw ShareLinkError.api(L10n.t("下载地址无效", "Invalid download address"))
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        for line in response.authrequest.dropFirst(2) {
            if let range = line.range(of: ": ") {
                request.setValue(String(line[range.upperBound...]), forHTTPHeaderField: String(line[..<range.lowerBound]))
            }
        }
        let http = self.http
        let (temporary, urlResponse) = try await CancellableOperation.run(isCancelled: isCancelled) {
            try await http.download(for: request)
        }
        guard let httpResponse = urlResponse as? HTTPURLResponse, (200..<300).contains(httpResponse.statusCode) else {
            let status = (urlResponse as? HTTPURLResponse)?.statusCode ?? 0
            throw ShareLinkError.api(L10n.t("下载失败 (HTTP \(status))", "Download failed (HTTP \(status))", "Échec du téléchargement (HTTP \(status))"))
        }
        if let isCancelled, await isCancelled() { throw CancellationError() }
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        do {
            try fm.moveItem(at: temporary, to: destination)
        } catch {
            try fm.copyItem(at: temporary, to: destination)
            try? fm.removeItem(at: temporary)
        }
        let attrs = try fm.attributesOfItem(atPath: destination.path)
        return (attrs[.size] as? NSNumber)?.int64Value ?? response.size ?? 0
    }

    // MARK: - Transport

    private func apiData(link: ShareLink, method: String, path: String, body: [String: Any]? = nil,
                         retried: Bool = false) async throws -> Data {
        let token = try await token(for: link)
        guard let url = URL(string: base + path) else { throw ShareLinkError.invalidURL }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("zh-CN", forHTTPHeaderField: "X-Language")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await http.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else { throw ShareLinkError.api(L10n.t("无效响应", "Invalid response")) }
        if httpResponse.statusCode == 401 && !retried {
            invalidate(link.id)
            return try await apiData(link: link, method: method, path: path, body: body, retried: true)
        }
        guard (200..<300).contains(httpResponse.statusCode) else {
            let (code, message) = Self.parseError(data)
            if code == 400007001 || httpResponse.statusCode == 404 { throw ShareLinkError.notFound }
            if code == 400001010 { throw ShareLinkError.expired }
            if code == 401001001 { throw ShareLinkError.notAuthorized }
            throw ShareLinkError.api(message ?? "HTTP \(httpResponse.statusCode)")
        }
        return data
    }

    static func parseError(_ data: Data) -> (code: Int?, message: String?) {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return (nil, nil)
        }
        let code = object["code"] as? Int
        let message = (object["message"] as? String) ?? (object["msg"] as? String)
        return (code, message)
    }

    // MARK: - Parsing

    static func parseEntryItems(_ data: Data) throws -> [DirEntry] {
        struct Raw: Decodable {
            let id: String
            let name: String
            let type: String?
            let size: Int64?
            let rev: String?
            let modified_at: String?
        }
        let raw = try JSONDecoder().decode([Raw].self, from: data)
        return raw.map { item in
            let isDir = item.type == "folder" || (item.size ?? 0) < 0
            return DirEntry(docid: item.id, name: item.name, isDir: isDir, size: isDir ? -1 : (item.size ?? 0),
                            rev: item.rev ?? "", modified: ShareLinkParsing.date(item.modified_at) ?? Date())
        }
    }

    static func parseDirList(_ data: Data) throws -> [DirEntry] {
        struct Raw: Decodable {
            let docid: String
            let name: String
            let size: Int64?
            let rev: String?
            let modified: Int64?
        }
        struct Response: Decodable {
            let dirs: [Raw]?
            let files: [Raw]?
        }
        let response = try JSONDecoder().decode(Response.self, from: data)
        let dirs = (response.dirs ?? []).map {
            DirEntry(docid: $0.docid, name: $0.name, isDir: true, size: -1, rev: $0.rev ?? "", modified: .bhDate(micros: $0.modified))
        }
        let files = (response.files ?? []).map {
            DirEntry(docid: $0.docid, name: $0.name, isDir: false, size: $0.size ?? 0, rev: $0.rev ?? "", modified: .bhDate(micros: $0.modified))
        }
        return dirs + files
    }

    /// Extracts the hidden fields of the password gate form (`<input type="password" name="password">`).
    public static func parsePasswordForm(_ html: String) -> LinkPasswordForm? {
        var fields: [String: String] = [:]
        var hasPassword = false
        let pattern = #"<input\b[^>]*>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = html as NSString
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let tag = ns.substring(with: match.range)
            guard let name = attribute("name", in: tag) else { continue }
            let type = attribute("type", in: tag)?.lowercased()
            if type == "password" || name == "password" {
                hasPassword = true
                continue
            }
            if let type, type != "hidden" { continue }
            fields[name] = unescape(attribute("value", in: tag) ?? "")
        }
        guard hasPassword else { return nil }
        return LinkPasswordForm(fields: fields, hasPasswordField: true)
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = "\\b" + NSRegularExpression.escapedPattern(for: name) + "\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = tag as NSString
        guard let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: ns.length)) else { return nil }
        for group in 1...2 where match.range(at: group).location != NSNotFound {
            return ns.substring(with: match.range(at: group))
        }
        return nil
    }

    private static func unescape(_ value: String) -> String {
        value.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }

    public static func encodedForm(_ fields: [String: String]) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._*")
        func enc(_ value: String) -> String {
            value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
        }
        return fields.map { "\(enc($0.key))=\(enc($0.value))" }.sorted().joined(separator: "&")
    }
}
