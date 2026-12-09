import Foundation
import CryptoKit
import CommonCrypto
import Security

/// 迁移包口令加密：与 Android 端完全一致的格式
/// 算法：PBKDF2-HMAC-SHA256（120000 次迭代，32 字节密钥）+ AES-256-GCM（12 字节 nonce）
/// 载荷格式：{"v":1,"salt":"<b64>","iv":"<b64>","ct":"<b64>"}
/// 其中 ct = GCM 密文 + 16 字节认证标签（与 Java Cipher.doFinal 输出一致）
enum MigrationCrypto {
    enum CryptoError: LocalizedError {
        case badPayload
        case badPassword
        case keyDeriveFailed

        var errorDescription: String? {
            switch self {
            case .badPayload: return "迁移包格式不正确"
            case .badPassword: return "口令错误或迁移包已损坏"
            case .keyDeriveFailed: return "密钥派生失败"
            }
        }
    }

    static let iterations: UInt32 = 120_000
    static let saltLength = 16
    static let nonceLength = 12

    // MARK: - 检测

    static func isEncrypted(_ payload: String) -> Bool {
        guard let data = payload.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        return (obj["v"] as? Int) == 1
            && obj["ct"] is String
            && obj["salt"] is String
            && obj["iv"] is String
    }

    // MARK: - 加密

    static func encrypt(_ plain: String, password: String,
                        salt: Data? = nil, nonce: Data? = nil) throws -> String {
        let saltData = salt ?? randomData(length: saltLength)
        let nonceData = nonce ?? randomData(length: nonceLength)
        let key = try deriveKey(password: password, salt: saltData)
        guard let plainData = plain.data(using: .utf8) else { throw CryptoError.badPayload }
        let sealed = try AES.GCM.seal(plainData, using: key, nonce: AES.GCM.Nonce(data: nonceData))
        let combined = sealed.ciphertext + sealed.tag
        let envelope: [String: Any] = [
            "v": 1,
            "salt": saltData.base64EncodedString(),
            "iv": nonceData.base64EncodedString(),
            "ct": combined.base64EncodedString()
        ]
        let data = try JSONSerialization.data(withJSONObject: envelope, options: [])
        guard let text = String(data: data, encoding: .utf8) else { throw CryptoError.badPayload }
        return text
    }

    // MARK: - 解密

    static func decrypt(_ payload: String, password: String) throws -> String {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let saltText = obj["salt"] as? String,
              let ivText = obj["iv"] as? String,
              let ctText = obj["ct"] as? String,
              let saltData = Data(base64Encoded: saltText),
              let nonceData = Data(base64Encoded: ivText),
              let combined = Data(base64Encoded: ctText),
              combined.count > 16 else {
            throw CryptoError.badPayload
        }
        let key = try deriveKey(password: password, salt: saltData)
        let tagLength = 16
        let ciphertext = Data(combined.prefix(combined.count - tagLength))
        let tag = Data(combined.suffix(tagLength))
        do {
            let sealed = try AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: nonceData),
                                               ciphertext: ciphertext,
                                               tag: tag)
            let plainData = try AES.GCM.open(sealed, using: key)
            guard let text = String(data: plainData, encoding: .utf8) else {
                throw CryptoError.badPayload
            }
            return text
        } catch {
            throw CryptoError.badPassword
        }
    }

    // MARK: - 口令指纹（记录展示用，不存储口令）

    static func fingerprint(_ password: String) -> String {
        let digest = SHA256.hash(data: Data(password.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 内部

    private static func deriveKey(password: String, salt: Data) throws -> SymmetricKey {
        var keyBytes = [UInt8](repeating: 0, count: 32)
        let status = password.withCString { passwordPtr -> Int32 in
            salt.withUnsafeBytes { saltRaw -> Int32 in
                guard let saltPtr = saltRaw.bindMemory(to: UInt8.self).baseAddress else {
                    return Int32(kCCParamError)
                }
                return CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordPtr, strlen(passwordPtr),
                    saltPtr, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    iterations,
                    &keyBytes, keyBytes.count
                )
            }
        }
        guard status == kCCSuccess else { throw CryptoError.keyDeriveFailed }
        return SymmetricKey(data: Data(keyBytes))
    }

    private static func randomData(length: Int) -> Data {
        var bytes = [UInt8](repeating: 0, count: length)
        _ = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        return Data(bytes)
    }
}
