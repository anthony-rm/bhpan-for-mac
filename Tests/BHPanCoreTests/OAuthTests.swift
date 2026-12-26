import Foundation
import Testing
@testable import BHPanCore

@Test func authorizedURLCarriesOAuthParameters() throws {
    let client = OAuthClient(server: "https://bhpan.buaa.edu.cn")
    let url = client.authorizedURL(clientId: "cid", redirectURI: "http://127.0.0.1:8765/callback", state: "state12345678")
    let comps = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    #expect(comps.path == "/oauth2/auth")
    let items = Dictionary(uniqueKeysWithValues: (comps.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    #expect(items["client_id"] == "cid")
    #expect(items["redirect_uri"] == "http://127.0.0.1:8765/callback")
    #expect(items["response_type"] == "code")
    #expect(items["state"] == "state12345678")
    #expect(items["scope"] == "offline openid all")
}

@Test func extractsCodeFromRedirectURL() {
    let ok = URL(string: "http://127.0.0.1:8765/callback?code=abc123&state=s1")!
    #expect(OAuthClient.extractCode(from: ok, expectedState: "s1") == "abc123")
    #expect(OAuthClient.extractCode(from: ok, expectedState: "other") == nil)
    let errorURL = URL(string: "http://127.0.0.1:8765/callback?error=access_denied&state=s1")!
    #expect(OAuthClient.extractCode(from: errorURL, expectedState: "s1") == nil)
    let anyshare = URL(string: "anyshare://oauth2/login/callback?code=zzz")!
    #expect(OAuthClient.extractCode(from: anyshare, expectedState: nil) == "zzz")
}

@Test func extractsCodeFromHTML() {
    #expect(OAuthClient.extractCodeFromHTML("location.href='anyshare://oauth2/login/callback?code=xyz&state=1'") == "xyz")
    #expect(OAuthClient.extractCodeFromHTML(#"{"code":"qrs"}"#) == "qrs")
    #expect(OAuthClient.extractCodeFromHTML("no code here") == nil)
}

@Test func scriptSourcesAreExtracted() {
    let html = #"<script src="./_next/static/chunks/a.js"></script><script src="/oauth2/_next/static/chunks/b.js"></script><script src="./_next/static/chunks/a.js"></script>"#
    let sources = OAuthClient.scriptSources(in: html)
    #expect(sources == ["./_next/static/chunks/a.js", "/oauth2/_next/static/chunks/b.js"])
}

@Test func formEncoding() {
    let encoded = OAuthClient.formEncode(["grant_type": "authorization_code", "code": "a b&c"])
    let items = Set(encoded.split(separator: "&").map(String.init))
    #expect(items == ["grant_type=authorization_code", "code=a%20b%26c"])
}

@Test func errorParsing() {
    let json = Data(#"{"code":401001003,"message":"密码错误"}"#.utf8)
    let parsed = BHPanClient.parseError(json)
    #expect(parsed.code == 401001003)
    #expect(parsed.message == "密码错误")
    let html = Data("<html>bad gateway</html>".utf8)
    let parsedHTML = BHPanClient.parseError(html)
    #expect(parsedHTML.code == nil)
    #expect(parsedHTML.message == "<html>bad gateway</html>")
}

@Test func serverNormalization() {
    #expect(AuthFlow.normalizeServer("") == "https://bhpan.buaa.edu.cn")
    #expect(AuthFlow.normalizeServer("bhpan.buaa.edu.cn") == "https://bhpan.buaa.edu.cn")
    #expect(AuthFlow.normalizeServer("https://bhpan.buaa.edu.cn/") == "https://bhpan.buaa.edu.cn")
    #expect(AuthFlow.normalizeServer("http://example.edu.cn//") == "http://example.edu.cn")
}

@Test func refreshUpdatesSession() {
    let original = UserSession(server: "https://bhpan.buaa.edu.cn", account: "a", clientId: "cid", clientSecret: "sec",
                               redirectURI: "http://127.0.0.1:8765/callback", accessToken: "old", refreshToken: "r-old",
                               expiresAt: Date(timeIntervalSince1970: 0))
    let payload = OAuthTokenPayload(accessToken: "new", refreshToken: "r-new", expiresIn: 3600, tokenType: "bearer", scope: "all")
    let client = OAuthClient(server: "https://bhpan.buaa.edu.cn")
    let updated = client.buildSession(server: original.server, account: original.account, clientId: original.clientId,
                                      clientSecret: original.clientSecret, redirectURI: original.redirectURI,
                                      payload: payload, keyPEM: nil)
    #expect(updated.accessToken == "new")
    #expect(updated.refreshToken == "r-new")
    #expect(updated.expiresAt > Date())
}

@Test func sessionNeedsSignInOnlyWhenExpiredWithoutRefreshToken() {
    let expired = Date().addingTimeInterval(-60)
    let future = Date().addingTimeInterval(3600)
    var session = UserSession(server: "https://bhpan.buaa.edu.cn", account: "a", clientId: "c", clientSecret: "s",
                              redirectURI: "http://127.0.0.1:8765/callback", accessToken: "at", refreshToken: "",
                              expiresAt: expired)
    #expect(session.needsSignIn())
    session.refreshToken = "rt"
    #expect(!session.needsSignIn())
    #expect(session.accessTokenNeedsRefresh())
    session.expiresAt = future
    #expect(!session.needsSignIn())
    #expect(!session.accessTokenNeedsRefresh())
    session.expiresAt = Date().addingTimeInterval(60)
    #expect(session.accessTokenNeedsRefresh())
    #expect(!session.needsSignIn())
}

@Test func randomStateIsLongEnough() {
    #expect(OAuthClient.randomState().count >= 8)
    #expect(OAuthClient.randomState() != OAuthClient.randomState())
}
