import Foundation
import Security

/// RSA password encryption and sign-in page parsing for the AnyShare OAuth2 login.
public enum AuthCrypto {
    public enum CryptoError: Error, LocalizedError, Equatable {
        case invalidKey
        case encryptFailed(String)

        public var errorDescription: String? {
            switch self {
            case .invalidKey: return L10n.t("登录公钥解析失败", "Could not parse the sign-in public key")
            case .encryptFailed(let m): return L10n.t("密码加密失败: \(m)", "Could not encrypt the password: \(m)", "Impossible de chiffrer le mot de passe : \(m)")
            }
        }
    }

    // MARK: - PEM -> SecKey

    public static func secKey(fromPEM pem: String) throws -> SecKey {
        let der = try derFromPEM(pem)
        let pkcs1: Data
        if pem.contains("BEGIN RSA PUBLIC KEY") {
            pkcs1 = der
        } else {
            pkcs1 = try pkcs1PublicKey(fromSPKI: der)
        }
        let attrs: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateWithData(pkcs1 as CFData, attrs as CFDictionary, &error) else {
            throw CryptoError.invalidKey
        }
        return key
    }

    public static func derFromPEM(_ pem: String) throws -> Data {
        let lines = pem.split(whereSeparator: \.isNewline).filter { !$0.contains("-----") }
        let body = lines.joined().filter { !$0.isWhitespace }
        guard let data = Data(base64Encoded: body), !data.isEmpty else { throw CryptoError.invalidKey }
        return data
    }

    /// SubjectPublicKeyInfo DER -> PKCS#1 RSAPublicKey DER.
    public static func pkcs1PublicKey(fromSPKI der: Data) throws -> Data {
        var outer = DERReader(der)
        let seq = try outer.readTLV()
        guard seq.tag == 0x30 else { throw CryptoError.invalidKey }
        var body = DERReader(Data(seq.content))
        let algorithm = try body.readTLV()
        guard algorithm.tag == 0x30 else { throw CryptoError.invalidKey }
        let bitString = try body.readTLV()
        guard bitString.tag == 0x03, bitString.content.count > 1, bitString.content.first == 0 else {
            throw CryptoError.invalidKey
        }
        return Data(bitString.content.dropFirst())
    }

    public static func rsaEncryptBase64(_ plaintext: String, publicKeyPEM: String) throws -> String {
        let key = try secKey(fromPEM: publicKeyPEM)
        var error: Unmanaged<CFError>?
        guard let encrypted = SecKeyCreateEncryptedData(key, .rsaEncryptionPKCS1, Data(plaintext.utf8) as CFData, &error) else {
            let message = error.map { (($0.takeRetainedValue()) as Error).localizedDescription } ?? "unknown"
            throw CryptoError.encryptFailed(message)
        }
        return (encrypted as Data).base64EncodedString()
    }

    // MARK: - Login page parsing

    /// Extracts the OAuth2 login challenge and csrf token from the sign-in page HTML.
    public static func extractLoginFields(html: String) -> (challenge: String, csrf: String)? {
        guard let challenge = firstCapture(#""challenge":"([^"]+)""#, in: html),
              let csrf = firstCapture(#""csrftoken":"([^"]+)""#, in: html) else { return nil }
        return (challenge, csrf)
    }

    /// Finds `publicKeyFromPem("-----BEGIN PUBLIC KEY-----\n…")` literals in JS chunks,
    /// largest (2048-bit) first.
    public static func extractPublicKeys(fromJS js: String) -> [String] {
        var keys: [String] = []
        let pattern = #"-----BEGIN PUBLIC KEY-----((?:\\n|\s|[A-Za-z0-9+/=])*)-----END PUBLIC KEY-----"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = js as NSString
        for match in regex.matches(in: js, range: NSRange(location: 0, length: ns.length)) {
            let body = ns.substring(with: match.range(at: 1))
                .replacingOccurrences(of: "\\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let cleaned = body.filter { !$0.isWhitespace }
            guard !cleaned.isEmpty, let data = Data(base64Encoded: cleaned), !data.isEmpty else { continue }
            let pem = "-----BEGIN PUBLIC KEY-----\n" + body + "\n-----END PUBLIC KEY-----\n"
            if !keys.contains(pem) { keys.append(pem) }
        }
        return keys.sorted { $0.count > $1.count }
    }

    static func firstCapture(_ pattern: String, in text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else { return nil }
        return ns.substring(with: match.range(at: 1))
    }
}

struct DERReader {
    let bytes: [UInt8]
    var index = 0

    init(_ data: Data) {
        bytes = [UInt8](data)
    }

    mutating func readTLV() throws -> (tag: UInt8, content: ArraySlice<UInt8>) {
        guard index < bytes.count else { throw AuthCrypto.CryptoError.invalidKey }
        let tag = bytes[index]
        index += 1
        guard index < bytes.count else { throw AuthCrypto.CryptoError.invalidKey }
        var length = Int(bytes[index])
        index += 1
        if length & 0x80 != 0 {
            let count = length & 0x7F
            guard count > 0, count <= 4, index + count <= bytes.count else {
                throw AuthCrypto.CryptoError.invalidKey
            }
            length = 0
            for _ in 0..<count {
                length = (length << 8) | Int(bytes[index])
                index += 1
            }
        }
        guard length >= 0, index + length <= bytes.count else { throw AuthCrypto.CryptoError.invalidKey }
        let content = bytes[index..<(index + length)]
        index += length
        return (tag, content)
    }
}
