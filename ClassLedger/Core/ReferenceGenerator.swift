import Foundation
#if canImport(Security)
import Security
#endif

enum SecureRandom {
    static func bytes(_ count: Int) throws -> [UInt8] {
        #if canImport(Security)
        var buffer = [UInt8](repeating: 0, count: count)
        guard SecRandomCopyBytes(kSecRandomDefault, count, &buffer) == errSecSuccess else {
            throw LedgerError.randomUnavailable
        }
        return buffer
        #else
        var generator = SystemRandomNumberGenerator()
        return (0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        #endif
    }
}

/// Eight characters from a 32-character alphabet. 0, O, 1 and I are left out because they are
/// easily confused when read aloud. 32 divides 256 evenly, so no character is favoured.
enum ReferenceGenerator {
    static let length = 8
    static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    static func next() throws -> String {
        String(try SecureRandom.bytes(length).map { alphabet[Int($0) % alphabet.count] })
    }

    static func isValid(_ reference: String) -> Bool {
        reference.count == length && reference.allSatisfy { alphabet.contains($0) }
    }

    /// "ABCD EFGH" is easier to read out than one block.
    static func display(_ reference: String) -> String {
        guard reference.count == length else { return reference }
        return "\(reference.prefix(4)) \(reference.suffix(4))"
    }
}
