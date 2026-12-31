import Foundation

/// Shared login flows used by the CLI and the app.
public enum AuthFlow {
    public static let defaultServer = "https://bhpan.buaa.edu.cn"

    public static func normalizeServer(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty { value = defaultServer }
        if !value.contains("://") { value = "https://" + value }
        while value.hasSuffix("/") { value.removeLast() }
        return value
    }

    public static func passwordLogin(server: String = defaultServer, account: String, password: String) async throws -> UserSession {
        let normalized = normalizeServer(server)
        let oauth = OAuthClient(server: normalized)
        let redirect = "http://127.0.0.1:8765/callback"
        let client = try await oauth.registerClient(redirectURI: redirect)
        return try await oauth.loginWithPassword(
            server: normalized, account: account, password: password,
            clientId: client.clientId, clientSecret: client.clientSecret, redirectURI: redirect)
    }

    public static func browserLogin(server: String = defaultServer, openBrowser: ((URL) -> Void)? = nil) async throws -> UserSession {
        let normalized = normalizeServer(server)
        let listener = try LocalCallbackServer(preferredPort: 8765)
        let redirect = "http://127.0.0.1:\(listener.port)/callback"
        let oauth = OAuthClient(server: normalized)
        let client = try await oauth.registerClient(redirectURI: redirect)
        let state = OAuthClient.randomState()
        let url = oauth.authorizedURL(clientId: client.clientId, redirectURI: redirect, state: state)
        openBrowser?(url)
        let callback = try await listener.waitCancellable(timeout: 300)
        if let error = callback.error { throw OAuthError(L10n.t("登录失败: \(error)", "Sign-in failed: \(error)", "Échec de la connexion : \(error)")) }
        guard let code = callback.code else { throw OAuthError(L10n.t("未收到授权码", "No authorization code received")) }
        if let returnedState = callback.state, returnedState != state { throw OAuthError(L10n.t("state 不匹配", "state mismatch")) }
        let payload = try await oauth.exchangeCode(code: code, redirectURI: redirect, clientId: client.clientId, clientSecret: client.clientSecret)
        return oauth.buildSession(server: normalized, account: "", clientId: client.clientId, clientSecret: client.clientSecret,
                                  redirectURI: redirect, payload: payload, keyPEM: nil)
    }
}
