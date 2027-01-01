import CommonCrypto
import Foundation

enum KeyDerivation {
    /// PBKDF2-HMAC-SHA256.
    static func key(secret: String, salt: Data, iterations: Int, length: Int = 32) throws -> Data {
        // Normalised so the same accented password matches whichever keyboard typed it.
        let password = Array(secret.precomposedStringWithCanonicalMapping.utf8).map { CChar(bitPattern: $0) }
        let saltBytes = [UInt8](salt)
        var output = [UInt8](repeating: 0, count: length)
        let status = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2), password, password.count, saltBytes, saltBytes.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations), &output, length
        )
        guard status == Int32(kCCSuccess) else { throw CocoaError(.coderInvalidValue) }
        return Data(output)
    }
}
