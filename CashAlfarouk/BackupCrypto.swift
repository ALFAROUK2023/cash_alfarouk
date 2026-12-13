import Foundation
import CryptoKit
import CommonCrypto
import Security

enum BackupCrypto {
    private static let iterations: UInt32 = 210_000
    private static let aad = Data("alfarouk_cash_backup_v1".utf8)
    private static func random(_ count: Int) throws -> Data {
        var bytes = [UInt8](repeating:0,count:count)
        guard SecRandomCopyBytes(kSecRandomDefault,count,&bytes) == errSecSuccess else { throw CashError.invalid("تعذر إنشاء مفتاح آمن") }
        return Data(bytes)
    }
    private static func key(_ password: String, salt: Data) throws -> SymmetricKey {
        let pass = Array(password.utf8); var material = [UInt8](repeating:0,count:32)
        let status = salt.withUnsafeBytes { bytes in
            CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pass.map { Int8(bitPattern:$0) }, pass.count, bytes.bindMemory(to:UInt8.self).baseAddress, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), iterations, &material, 32)
        }
        guard status == kCCSuccess else { throw CashError.invalid("تعذر اشتقاق مفتاح النسخة") }
        let result = SymmetricKey(data:material); material = Array(repeating:0,count:32); return result
    }
    static func seal(_ plain: Data, password: String) throws -> Data {
        guard password.count >= 8 else { throw CashError.invalid("كلمة المرور ثمانية أحرف على الأقل") }
        let salt = try random(16), iv = try random(12)
        let box = try AES.GCM.seal(plain, using:key(password,salt:salt), nonce:AES.GCM.Nonce(data:iv), authenticating:aad)
        let envelope: Object = ["app":"alfarouk_cash", "format":"encrypted", "version":1, "cipher":"AES-256-GCM", "salt":salt.base64EncodedString(), "iv":iv.base64EncodedString(), "body":(box.ciphertext + box.tag).base64EncodedString(), "iterations":iterations]
        return try JSONSerialization.data(withJSONObject:envelope,options:[.sortedKeys])
    }
    static func open(_ envelope: Object, password: String) throws -> Data {
        guard envelope.string("app") == "alfarouk_cash", envelope.string("version") == "1", envelope.string("cipher") == "AES-256-GCM", envelope.string("iterations") == "210000",
              let salt = Data(base64Encoded:envelope.string("salt")), salt.count == 16,
              let iv = Data(base64Encoded:envelope.string("iv")), iv.count == 12,
              let body = Data(base64Encoded:envelope.string("body")), body.count >= 16, body.count <= 10_000_000 else { throw CashError.invalid("ملف حماية غير مدعوم") }
        let box = try AES.GCM.SealedBox(nonce:AES.GCM.Nonce(data:iv), ciphertext:body.dropLast(16), tag:body.suffix(16))
        return try AES.GCM.open(box,using:key(password,salt:salt),authenticating:aad)
    }
}
