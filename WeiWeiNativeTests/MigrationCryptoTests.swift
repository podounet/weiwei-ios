import XCTest
@testable import WeiWeiNative

/// 迁移包口令加密：与 Android 端 AES-GCM 格式互通性测试
final class MigrationCryptoTests: XCTestCase {
    /// 由 Python (cryptography) 生成的固定向量：
    /// PBKDF2-HMAC-SHA256(120000, salt=00..0f, password=WeiWei@2026) + AES-256-GCM(iv=00..0b)
    /// 明文：{"presets":[],"playlists":{},"history":[],"templates":[]}
    private let fixture = """
    {"v":1,"salt":"AAECAwQFBgcICQoLDA0ODw==","iv":"AAECAwQFBgcICQoL","ct":"AMSdUq7WAtxCFTQ5IUjr3JOftutLaIQHorXaBRYzdWqQ7EmUcybVWs73+sRvOHTQ57rbtaTmmFiQrB+MHzIYku3DMILQ0h/bXw=="}
    """
    private let fixturePassword = "WeiWei@2026"
    private let fixturePlain = "{\"presets\":[],\"playlists\":{},\"history\":[],\"templates\":[]}"

    func testDetectEncryptedPayload() {
        XCTAssertTrue(MigrationCrypto.isEncrypted(fixture))
        XCTAssertFalse(MigrationCrypto.isEncrypted("{\"presets\":[]}"))
        XCTAssertFalse(MigrationCrypto.isEncrypted("not json"))
        XCTAssertFalse(MigrationCrypto.isEncrypted(""))
    }

    func testDecryptAndroidCompatibleFixture() throws {
        let plain = try MigrationCrypto.decrypt(fixture, password: fixturePassword)
        XCTAssertEqual(plain, fixturePlain)
    }

    func testWrongPasswordThrows() {
        XCTAssertThrowsError(try MigrationCrypto.decrypt(fixture, password: "wrong-password")) { error in
            guard case MigrationCrypto.CryptoError.badPassword = error else {
                XCTFail("应抛出 badPassword，实际：\(error)")
                return
            }
        }
    }

    func testEncryptRoundTrip() throws {
        let text = "{\"presets\":[{\"name\":\"明亮\",\"filter\":1}],\"playlists\":{}}"
        let password = "WeiWei#2026"
        let encrypted = try MigrationCrypto.encrypt(text, password: password)
        XCTAssertTrue(MigrationCrypto.isEncrypted(encrypted))
        XCTAssertEqual(try MigrationCrypto.decrypt(encrypted, password: password), text)
    }

    func testEncryptWithFixedSaltAndNonceMatchesFixtureFields() throws {
        var salt = Data()
        for i in 0..<16 { salt.append(UInt8(i)) }
        var nonce = Data()
        for i in 0..<12 { nonce.append(UInt8(i)) }
        let encrypted = try MigrationCrypto.encrypt(fixturePlain, password: fixturePassword,
                                                    salt: salt, nonce: nonce)
        guard let data = encrypted.data(using: .utf8),
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let fixtureData = fixture.data(using: .utf8),
              let fixtureObj = try JSONSerialization.jsonObject(with: fixtureData) as? [String: Any] else {
            XCTFail("加密结果不是 JSON"); return
        }
        XCTAssertEqual(obj["v"] as? Int, 1)
        XCTAssertEqual(obj["salt"] as? String, fixtureObj["salt"] as? String)
        XCTAssertEqual(obj["iv"] as? String, fixtureObj["iv"] as? String)
        XCTAssertEqual(obj["ct"] as? String, fixtureObj["ct"] as? String)
    }

    func testFingerprintStable() {
        let fp1 = MigrationCrypto.fingerprint("WeiWei@2026")
        let fp2 = MigrationCrypto.fingerprint("WeiWei@2026")
        XCTAssertEqual(fp1, fp2)
        XCTAssertEqual(fp1.count, 64)
        XCTAssertNotEqual(fp1, MigrationCrypto.fingerprint("WeiWei@2027"))
    }

    func testTamperedCiphertextFails() {
        guard let data = fixture.data(using: .utf8),
              var obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let ctText = obj["ct"] as? String,
              var ctData = Data(base64Encoded: ctText),
              !ctData.isEmpty else {
            XCTFail("fixture 解析失败"); return
        }
        // 翻转密文第一个字节，确保内容确实改变（避免 base64 首字符相同导致未篡改）
        ctData[0] = ctData[0] ^ 0xFF
        obj["ct"] = ctData.base64EncodedString()
        guard let tamperedData = try? JSONSerialization.data(withJSONObject: obj),
              let tampered = String(data: tamperedData, encoding: .utf8) else {
            XCTFail("构造篡改包失败"); return
        }
        XCTAssertThrowsError(try MigrationCrypto.decrypt(tampered, password: fixturePassword))
    }
}
