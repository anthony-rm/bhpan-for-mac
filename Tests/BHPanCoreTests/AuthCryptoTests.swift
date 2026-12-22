import Foundation
import Testing
import Security
@testable import BHPanCore

let buaaPublicKeyPEM = """
-----BEGIN PUBLIC KEY-----
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEA4E+eiWRwffhRIPQYvlXU
jf0b3HqCmosiCxbFCYI/gdfDBhrTUzbt3fL3o/gRQQBEPf69vhJMFH2ZMtaJM6oh
E3yQef331liPVM0YvqMOgvoID+zDa1NIZFObSsjOKhvZtv9esO0REeiVEPKNc+Dp
6il3x7TV9VKGEv0+iriNjqv7TGAexo2jVtLm50iVKTju2qmCDG83SnVHzsiNj70M
iviqiLpgz72IxjF+xN4bRw8I5dD0GwwO8kDoJUGWgTds+VckCwdtZA65oui9Osk5
t1a4pg6Xu9+HFcEuqwJTDxATvGAz1/YW0oUisjM0ObKTRDVSfnTYeaBsN6L+M+8g
CwIDAQAB
-----END PUBLIC KEY-----
"""

/// Builds a SubjectPublicKeyInfo DER from a PKCS#1 RSAPublicKey DER.
func spkiDER(fromPKCS1 pkcs1: Data) -> Data {
    func der(_ tag: UInt8, _ content: Data) -> Data {
        var out = Data([tag])
        let count = content.count
        if count < 0x80 {
            out.append(UInt8(count))
        } else if count < 0x100 {
            out.append(0x81)
            out.append(UInt8(count))
        } else {
            out.append(0x82)
            out.append(UInt8(count >> 8))
            out.append(UInt8(count & 0xFF))
        }
        out.append(content)
        return out
    }
    // rsaEncryption OID 1.2.840.113549.1.1.1
    let oid = Data([0x06, 0x09, 0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 0x01, 0x01, 0x01])
    let null = Data([0x05, 0x00])
    let algorithm = der(0x30, oid + null)
    let bitString = der(0x03, Data([0x00]) + pkcs1)
    return der(0x30, algorithm + bitString)
}

func pemWrap(_ der: Data, label: String = "PUBLIC KEY") -> String {
    let base64 = der.base64EncodedString(options: [.lineLength64Characters])
    return "-----BEGIN \(label)-----\n\(base64)\n-----END \(label)-----\n"
}

@Test func spkiParserExtractsPKCS1FromBUAAKey() throws {
    let der = try AuthCrypto.derFromPEM(buaaPublicKeyPEM)
    let pkcs1 = try AuthCrypto.pkcs1PublicKey(fromSPKI: der)
    #expect(pkcs1.count == 270) // 2048-bit key: SEQUENCE header + two integers
    let key = try AuthCrypto.secKey(fromPEM: buaaPublicKeyPEM)
    #expect(SecKeyGetBlockSize(key) == 256)
}

@Test func rsaEncryptRoundTripWithGeneratedKey() throws {
    let attrs: [String: Any] = [
        kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
        kSecAttrKeySizeInBits as String: 2048,
    ]
    var error: Unmanaged<CFError>?
    let privateKey = try #require(SecKeyCreateRandomKey(attrs as CFDictionary, &error))
    let publicKey = try #require(SecKeyCopyPublicKey(privateKey))
    let pkcs1 = try #require(SecKeyCopyExternalRepresentation(publicKey, &error) as Data?)
    let pem = pemWrap(spkiDER(fromPKCS1: pkcs1))

    let encryptedBase64 = try AuthCrypto.rsaEncryptBase64("correct horse battery staple", publicKeyPEM: pem)
    let cipher = try #require(Data(base64Encoded: encryptedBase64))

    var decryptError: Unmanaged<CFError>?
    let clear = SecKeyCreateDecryptedData(privateKey, .rsaEncryptionPKCS1, cipher as CFData, &decryptError) as Data?
    #expect(clear == Data("correct horse battery staple".utf8))
}

@Test func rsaEncryptWithBUAAPublicKeyProducesBlockSizedCiphertext() throws {
    let encrypted = try AuthCrypto.rsaEncryptBase64("some-password", publicKeyPEM: buaaPublicKeyPEM)
    let cipher = try #require(Data(base64Encoded: encrypted))
    #expect(cipher.count == 256)
}

@Test func extractsChallengeAndCSRF() throws {
    let html = #"<script>window.__DATA__={"challenge":"b4f87490384d488bafaa4de9ea596bd1","csrftoken":"BQre575l-Q6OyFG9ISoDHIo-iALYuCBUSuKE"}</script>"#
    let fields = try #require(AuthCrypto.extractLoginFields(html: html))
    #expect(fields.challenge == "b4f87490384d488bafaa4de9ea596bd1")
    #expect(fields.csrf == "BQre575l-Q6OyFG9ISoDHIo-iALYuCBUSuKE")
    #expect(AuthCrypto.extractLoginFields(html: "<html></html>") == nil)
}

@Test func extractsLargestPublicKeyFromJavaScript() throws {
    // Build the JS literal exactly as the Next.js chunk stores it: PEM newlines escaped as \n.
    let escaped = buaaPublicKeyPEM.replacingOccurrences(of: "\n", with: "\\n")
    let js = "var b = publicKeyFromPem(\"\(escaped)\");"
    let keys = AuthCrypto.extractPublicKeys(fromJS: js)
    #expect(keys.count == 1)
    #expect(keys.first?.trimmingCharacters(in: .whitespacesAndNewlines) == buaaPublicKeyPEM)
    let first = try #require(keys.first)
    #expect(!first.contains("\\n"))
    let key = try AuthCrypto.secKey(fromPEM: first)
    #expect(SecKeyGetBlockSize(key) == 256)
}

@Test func prefersLargerKeyFromJavaScript() throws {
    let attrs: [String: Any] = [
        kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
        kSecAttrKeySizeInBits as String: 1024,
    ]
    var error: Unmanaged<CFError>?
    let smallKey = try #require(SecKeyCreateRandomKey(attrs as CFDictionary, &error))
    let smallPublic = try #require(SecKeyCopyPublicKey(smallKey))
    let smallDER = try #require(SecKeyCopyExternalRepresentation(smallPublic, &error) as Data?)
    let smallPEM = pemWrap(spkiDER(fromPKCS1: smallDER))

    let escape: (String) -> String = { $0.replacingOccurrences(of: "\n", with: "\\n") }
    let js = """
    publicKeyFromPem("\(escape(smallPEM))");
    publicKeyFromPem("\(escape(buaaPublicKeyPEM))");
    """
    let keys = AuthCrypto.extractPublicKeys(fromJS: js)
    #expect(keys.count == 2)
    #expect(keys.first?.trimmingCharacters(in: .whitespacesAndNewlines) == buaaPublicKeyPEM)
    // Both keys remain usable.
    _ = try AuthCrypto.secKey(fromPEM: smallPEM)
    _ = try AuthCrypto.secKey(fromPEM: keys[1])
}

@Test func ignoresInvalidPEMBlocks() {
    let js = #"publicKeyFromPem("-----BEGIN PUBLIC KEY-----\nnot-base64!!!\n-----END PUBLIC KEY-----")"#
    #expect(AuthCrypto.extractPublicKeys(fromJS: js).isEmpty)
}

@Test func secKeyRejectsGarbage() {
    #expect(throws: AuthCrypto.CryptoError.self) {
        _ = try AuthCrypto.secKey(fromPEM: "-----BEGIN PUBLIC KEY-----\nAAAA\n-----END PUBLIC KEY-----")
    }
}
