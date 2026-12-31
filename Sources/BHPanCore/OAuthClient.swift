import Foundation

public struct OAuthError: Error, LocalizedError, Equatable, Sendable {
    public var message: String

    public init(_ message: String) {
        self.message = message
    }

    public var localizedDescription: String { message }
}

public struct OAuthTokenRequestError: Error, LocalizedError, Equatable, Sendable {
    public var status: Int
    public var body: String

    public init(status: Int, body: String) {
        self.status = status
        self.body = body
    }

    public var isAuthRejection: Bool { [400, 401, 403].contains(status) }

    public var localizedDescription: String {
        L10n.t("获取登录令牌失败: \(body)", "Could not obtain the sign-in token: \(body)", "Impossible d’obtenir le jeton de connexion : \(body)")
    }
}

public struct OAuthTokenPayload: Decodable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String?
    public var expiresIn: Double?
    public var tokenType: String?
    public var scope: String?
}

/// AnyShare 7 OAuth2 flow against a BUAA bhpan server.
public final class OAuthClient: @unchecked Sendable {
    public let server: String
    private let session: URLSession

    public init(server: String, session: URLSession? = nil) {
        self.server = server
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.default
            config.httpShouldSetCookies = true
            config.httpCookieAcceptPolicy = .always
            config.timeoutIntervalForRequest = 30
            self.session = URLSession(configuration: config)
        }
    }

    public struct RegisteredClient: Equatable, Sendable {
        public var clientId: String
        public var clientSecret: String
    }

    // MARK: - Client registration & URLs

    public func registerClient(redirectURI: String, name: String = "bhpan-for-mac") async throws -> RegisteredClient {
        let body: [String: Any] = [
            "grant_types": ["authorization_code", "refresh_token", "implicit"],
            "response_types": ["token id_token", "code", "token"],
            "scope": "offline openid all",
            "redirect_uris": [redirectURI],
            "post_logout_redirect_uris": [redirectURI],
            "client_name": name,
            "metadata": ["device": ["name": name, "client_type": "web", "description": name]],
            "login_form": ["remember_password_visible": true],
        ]
        var request = URLRequest(url: URL(string: server + "/oauth2/clients")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw OAuthError(L10n.t("OAuth 客户端注册失败: \(Self.shortBody(data))", "OAuth client registration failed: \(Self.shortBody(data))", "Échec de l’enregistrement du client OAuth : \(Self.shortBody(data))"))
        }
        struct Raw: Decodable {
            let client_id: String
            let client_secret: String
        }
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else {
            throw OAuthError(L10n.t("OAuth 客户端注册响应无法解析", "Could not parse the OAuth client registration response"))
        }
        return RegisteredClient(clientId: raw.client_id, clientSecret: raw.client_secret)
    }

    public func authorizedURL(clientId: String, redirectURI: String, state: String) -> URL {
        var comps = URLComponents(string: server + "/oauth2/auth")!
        comps.queryItems = [
            URLQueryItem(name: "audience", value: ""),
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "scope", value: "offline openid all"),
            URLQueryItem(name: "lang", value: "zh-cn"),
            URLQueryItem(name: "udids", value: Self.deviceUDID()),
        ]
        return comps.url!
    }

    public static func randomState() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "")
    }

    static func deviceUDID() -> String {
        "02-42-48-50-41-4E"
    }

    // MARK: - Login

    public func loginPage(authURL: URL) async throws -> (html: String, pageURL: URL) {
        let (data, response) = try await session.data(from: authURL)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw OAuthError(L10n.t("登录页请求失败", "Could not load the sign-in page"))
        }
        return (String(decoding: data, as: UTF8.self), http.url ?? authURL)
    }

    public func discoverPublicKey(authURL: URL) async throws -> String {
        let (html, pageURL) = try await loginPage(authURL: authURL)
        return try await discoverPublicKey(html: html, pageURL: pageURL)
    }

    public func discoverPublicKey(html: String, pageURL: URL) async throws -> String {
        var best: String?
        for src in Self.scriptSources(in: html) {
            guard let url = URL(string: src, relativeTo: pageURL)?.absoluteURL else { continue }
            guard let (data, _) = try? await session.data(from: url) else { continue }
            let js = String(decoding: data, as: UTF8.self)
            if let key = AuthCrypto.extractPublicKeys(fromJS: js).first {
                if best == nil || key.count > best!.count { best = key }
                if key.count > 360 { break }
            }
        }
        guard let best else { throw OAuthError(L10n.t("未能从登录页获取加密公钥", "Could not obtain the encryption key from the sign-in page")) }
        return best
    }

    public func loginWithPassword(server: String, account: String, password: String,
                                  clientId: String, clientSecret: String, redirectURI: String,
                                  cachedKeyPEM: String? = nil) async throws -> UserSession {
        let state = Self.randomState()
        let authURL = authorizedURL(clientId: clientId, redirectURI: redirectURI, state: state)
        let (html, pageURL) = try await loginPage(authURL: authURL)
        guard let fields = AuthCrypto.extractLoginFields(html: html) else {
            throw OAuthError(L10n.t("登录页缺少 challenge/csrftoken", "Sign-in page is missing challenge/csrftoken"))
        }
        let keyPEM: String
        if let cachedKeyPEM, !cachedKeyPEM.isEmpty {
            keyPEM = cachedKeyPEM
        } else {
            keyPEM = try await discoverPublicKey(html: html, pageURL: pageURL)
        }
        let encrypted = try AuthCrypto.rsaEncryptBase64(password, publicKeyPEM: keyPEM)
        let signinBody: [String: Any] = [
            "_csrf": fields.csrf,
            "challenge": fields.challenge,
            "account": account,
            "password": encrypted,
            "vcode": ["id": "", "content": ""],
            "dualfactorauthinfo": ["validcode": ["vcode": ""], "OTP": ["OTP": ""]],
            "remember": false,
            "device": ["name": "bhpan-for-mac", "description": "bhpan-for-mac", "client_type": "web", "udids": [Self.deviceUDID()]],
        ]
        var request = URLRequest(url: URL(string: server + "/oauth2/signin")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: signinBody)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw OAuthError(L10n.t("登录失败", "Sign-in failed")) }
        let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        if let redirect = object?["redirect"] as? String, let url = URL(string: redirect) {
            let code = try await walkToCode(from: url, expectedState: state)
            let tokens = try await exchangeCode(code: code, redirectURI: redirectURI, clientId: clientId, clientSecret: clientSecret)
            return buildSession(server: server, account: account, clientId: clientId, clientSecret: clientSecret,
                                redirectURI: redirectURI, payload: tokens, keyPEM: keyPEM)
        }
        let message = (object?["message"] as? String) ?? (object?["msg"] as? String) ?? Self.shortBody(data)
        throw OAuthError(L10n.t("登录失败: \(message)", "Sign-in failed: \(message)", "Échec de la connexion : \(message)"))
    }

    public func exchangeCode(code: String, redirectURI: String, clientId: String, clientSecret: String) async throws -> OAuthTokenPayload {
        try await requestToken(
            form: ["grant_type": "authorization_code", "code": code, "redirect_uri": redirectURI],
            clientId: clientId, clientSecret: clientSecret)
    }

    public func refresh(session: UserSession) async throws -> UserSession {
        let payload = try await requestToken(
            form: ["grant_type": "refresh_token", "refresh_token": session.refreshToken],
            clientId: session.clientId, clientSecret: session.clientSecret)
        var fresh = session
        fresh.accessToken = payload.accessToken
        if let refreshToken = payload.refreshToken, !refreshToken.isEmpty {
            fresh.refreshToken = refreshToken
        }
        fresh.expiresAt = Date().addingTimeInterval((payload.expiresIn ?? 3600) - 30)
        return fresh
    }

    public func buildSession(server: String, account: String, clientId: String, clientSecret: String,
                             redirectURI: String, payload: OAuthTokenPayload, keyPEM: String?) -> UserSession {
        UserSession(server: server, account: account, clientId: clientId, clientSecret: clientSecret,
                    redirectURI: redirectURI, accessToken: payload.accessToken,
                    refreshToken: payload.refreshToken ?? "", expiresAt: Date().addingTimeInterval((payload.expiresIn ?? 3600) - 30),
                    publicKeyPEM: keyPEM)
    }

    // MARK: - Internals

    private func requestToken(form: [String: String], clientId: String, clientSecret: String) async throws -> OAuthTokenPayload {
        var request = URLRequest(url: URL(string: server + "/oauth2/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let basic = Data("\(clientId):\(clientSecret)".utf8).base64EncodedString()
        request.setValue("Basic " + basic, forHTTPHeaderField: "Authorization")
        request.httpBody = Data(Self.formEncode(form).utf8)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw OAuthError(L10n.t("无效响应", "Invalid response"))
        }
        guard (200..<300).contains(http.statusCode) else {
            throw OAuthTokenRequestError(status: http.statusCode, body: Self.shortBody(data))
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            return try decoder.decode(OAuthTokenPayload.self, from: data)
        } catch {
            throw OAuthError(L10n.t("登录令牌响应无法解析", "Could not parse the token response"))
        }
    }

    private func walkToCode(from url: URL, expectedState: String?) async throws -> String {
        var current = url
        for _ in 0..<12 {
            let stopper = RedirectStopper()
            let (data, response) = try await session.data(for: URLRequest(url: current), delegate: stopper)
            guard let http = response as? HTTPURLResponse else { throw OAuthError(L10n.t("无效响应", "Invalid response")) }
            let location = stopper.location ?? http.value(forHTTPHeaderField: "Location")
            if let location, let next = URL(string: location, relativeTo: current)?.absoluteURL {
                if let code = Self.extractCode(from: next, expectedState: expectedState) {
                    return code
                }
                current = next
                continue
            }
            if (200..<300).contains(http.statusCode) {
                if let code = Self.extractCodeFromHTML(String(decoding: data, as: UTF8.self)), !code.isEmpty {
                    return code
                }
            }
            throw OAuthError(L10n.t("登录未返回授权码 (HTTP \(http.statusCode))", "Sign-in did not return an authorization code (HTTP \(http.statusCode))", "La connexion n’a pas renvoyé de code d’autorisation (HTTP \(http.statusCode))"))
        }
        throw OAuthError(L10n.t("登录重定向次数过多", "Too many sign-in redirects"))
    }

    static func extractCode(from url: URL, expectedState: String?) -> String? {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let items = comps.queryItems ?? []
        if let error = items.first(where: { $0.name == "error" })?.value {
            return nil
        }
        guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else { return nil }
        if let state = items.first(where: { $0.name == "state" })?.value, let expectedState, state != expectedState {
            return nil
        }
        return code
    }

    static func extractCodeFromHTML(_ html: String) -> String? {
        for pattern in [#"code=([A-Za-z0-9._~-]+)"#, #""code"\s*:\s*"([^"]+)""#] {
            if let value = AuthCrypto.firstCapture(pattern, in: html) { return value }
        }
        return nil
    }

    static func scriptSources(in html: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"src="([^"]+\.js[^"]*)""#) else { return [] }
        let ns = html as NSString
        var out: [String] = []
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges > 1 {
            let src = ns.substring(with: match.range(at: 1))
            if !out.contains(src) { out.append(src) }
        }
        return out
    }

    static func formEncode(_ form: [String: String]) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return form.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }

    static func shortBody(_ data: Data) -> String {
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? L10n.t("空响应", "Empty response") : String(text.prefix(200))
    }
}

private final class RedirectStopper: NSObject, URLSessionTaskDelegate {
    private(set) var location: String?

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        location = response.value(forHTTPHeaderField: "Location")
        completionHandler(nil)
    }
}
