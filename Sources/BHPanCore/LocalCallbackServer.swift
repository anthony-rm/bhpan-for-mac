import Foundation
import Darwin

/// One-shot local HTTP listener that receives the OAuth2 redirect for browser login.
public final class LocalCallbackServer: @unchecked Sendable {
    public struct Callback: Sendable {
        public var code: String?
        public var state: String?
        public var error: String?
    }

    public let port: UInt16
    private var fd: Int32

    public init(preferredPort: UInt16 = 8765) throws {
        var candidate = Int(preferredPort)
        var bound: Int32 = -1
        for _ in 0..<12 {
            let sock = socket(AF_INET, SOCK_STREAM, 0)
            guard sock >= 0 else { throw OAuthError(L10n.t("无法创建本地监听", "Could not create the local callback listener")) }
            var yes: Int32 = 1
            setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
            var addr = sockaddr_in()
            addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr.sin_family = sa_family_t(AF_INET)
            addr.sin_port = UInt16(candidate).bigEndian
            addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
            let bindResult = withUnsafePointer(to: &addr) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            if bindResult == 0 && listen(sock, 4) == 0 {
                bound = sock
                break
            }
            close(sock)
            candidate += 1
        }
        guard bound >= 0 else { throw OAuthError(L10n.t("本地回调端口不可用", "Local callback port is unavailable")) }
        fd = bound
        port = UInt16(candidate)
    }

    deinit {
        if fd >= 0 { close(fd) }
    }

    public func wait(timeout: TimeInterval) throws -> Callback {
        var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let ready = poll(&pfd, 1, Int32(timeout * 1000))
        guard ready > 0 else {
            throw OAuthError(L10n.t("等待浏览器登录超时", "Timed out waiting for browser sign-in",
                                    "Délai dépassé en attendant la connexion via le navigateur"))
        }
        return try readCallback()
    }

    /// Cancellable variant for the app: polls in short slices so cancelling the
    /// surrounding task stops waiting immediately instead of blocking 5 minutes.
    public func waitCancellable(timeout: TimeInterval) async throws -> Callback {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if Task.isCancelled { throw CancellationError() }
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&pfd, 1, 200)
            if ready > 0 { return try readCallback() }
            if ready < 0 && errno != EINTR {
                throw OAuthError(L10n.t("本地回调失败", "Local callback failed", "Échec du retour local"))
            }
            if Task.isCancelled { throw CancellationError() }
        }
        throw OAuthError(L10n.t("等待浏览器登录超时", "Timed out waiting for browser sign-in",
                                "Délai dépassé en attendant la connexion via le navigateur"))
    }

    private func readCallback() throws -> Callback {
        var client = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let clientFD = withUnsafeMutablePointer(to: &client) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                accept(fd, $0, &length)
            }
        }
        guard clientFD >= 0 else {
            throw OAuthError(L10n.t("本地回调失败", "Local callback failed", "Échec du retour local"))
        }
        defer { close(clientFD) }
        var buffer = [UInt8](repeating: 0, count: 8192)
        let count = read(clientFD, &buffer, buffer.count)
        let request = String(decoding: buffer[0..<max(count, 0)], as: UTF8.self)
        let target = Self.requestTarget(from: request)
        let html = """
        <!doctype html><meta charset="utf-8"><title>bhpan</title>
        <body style="font-family:-apple-system,sans-serif;padding:4rem;text-align:center">登录完成，可以关闭此页面。</body>
        """
        let response = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
        _ = response.withCString { write(clientFD, $0, strlen($0)) }
        let comps = URLComponents(string: "http://localhost" + target)
        let items = comps?.queryItems ?? []
        return Callback(
            code: items.first(where: { $0.name == "code" })?.value,
            state: items.first(where: { $0.name == "state" })?.value,
            error: items.first(where: { $0.name == "error" })?.value
        )
    }

    static func requestTarget(from request: String) -> String {
        let firstLine = request.split(separator: "\r\n").first.map(String.init) ?? ""
        let parts = firstLine.split(separator: " ")
        return parts.count >= 2 ? String(parts[1]) : "/"
    }
}
