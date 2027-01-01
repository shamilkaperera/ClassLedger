import CryptoKit
import Foundation

enum BackupError: LocalizedError, Equatable {
    case notABackup
    case newerVersion
    case cannotOpen
    case tooShort
    case tooLarge
    case invalidContents(String)
    case currencyMismatch(backup: String, current: String)
    case verificationFailed

    var errorDescription: String? {
        switch self {
        case .notABackup: return "This file is not a ClassLedger backup."
        case .newerVersion: return "This backup was made by a newer version of ClassLedger. Update the app, then try again."
        case .cannotOpen: return "The backup could not be opened. Either the password is wrong or the file is damaged. Nothing was changed."
        case .tooShort: return "Use a backup password of at least \(BackupCipher.minimumPasswordLength) characters."
        case .tooLarge: return "This file is too large to be a ClassLedger backup."
        case .invalidContents(let problem): return "The backup failed its integrity check, so nothing was changed. \(problem)"
        case .currencyMismatch(let backup, let current):
            return "This backup uses \(backup), but this app has payments in \(current). They can't be combined."
        case .verificationFailed: return "The backup could not be verified after writing, so it was discarded. Try again."
        }
    }
}

/// File layout: "CLBK", version (1 byte), PBKDF2 rounds (4 bytes), salt (16 bytes), then AES-256-GCM data.
/// The header is authenticated too, so changing any byte of the file makes it refuse to open.
enum BackupCipher {
    static let minimumPasswordLength = 8
    static let defaultIterations = 600_000
    private static let magic = Data("CLBK".utf8)
    private static let version: UInt8 = 1
    private static let headerLength = 25
    private static let acceptedIterations = 1_000...5_000_000

    static func seal(_ plaintext: Data, password: String, iterations: Int = defaultIterations) throws -> Data {
        guard password.count >= minimumPasswordLength else { throw BackupError.tooShort }
        let salt = Data(try SecureRandom.bytes(16))
        var header = magic
        header.append(version)
        for shift in [24, 16, 8, 0] { header.append(UInt8((iterations >> shift) & 0xFF)) }
        header.append(salt)
        let key = SymmetricKey(data: try KeyDerivation.key(secret: password, salt: salt, iterations: iterations))
        guard let sealed = try AES.GCM.seal(plaintext, using: key, authenticating: header).combined else {
            throw BackupError.verificationFailed
        }
        return header + sealed
    }

    static func open(_ file: Data, password: String) throws -> Data {
        let file = Data(file)
        guard file.count > headerLength + 28, file.prefix(4) == magic else { throw BackupError.notABackup }
        guard file[4] == version else { throw BackupError.newerVersion }
        let iterations = file[5..<9].reduce(0) { $0 << 8 | Int($1) }
        guard acceptedIterations.contains(iterations) else { throw BackupError.cannotOpen }
        let header = file.prefix(headerLength)
        let salt = Data(file[9..<headerLength])
        let key = SymmetricKey(data: try KeyDerivation.key(secret: password, salt: salt, iterations: iterations))
        do {
            let box = try AES.GCM.SealedBox(combined: Data(file.dropFirst(headerLength)))
            return try AES.GCM.open(box, using: key, authenticating: Data(header))
        } catch {
            throw BackupError.cannotOpen
        }
    }
}
