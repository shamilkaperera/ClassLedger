import Foundation

enum CredentialError: LocalizedError, Equatable {
    case invalidPIN
    case weakPIN
    case notSet

    var errorDescription: String? {
        switch self {
        case .invalidPIN: return "The PIN must be exactly six digits."
        case .weakPIN: return "This PIN is too easy to guess. Avoid repeated or consecutive digits."
        case .notSet: return "No PIN has been set."
        }
    }
}

/// Wait times after repeated wrong attempts. Stored in the Keychain so restarting the app doesn't reset them.
struct AttemptState: Codable, Equatable {
    var failures = 0
    var lockDuration: TimeInterval = 0
    var lockedAt = Date.distantPast
    var lockedAtUptime: TimeInterval = 0

    static func delay(afterFailures failures: Int) -> TimeInterval {
        switch failures {
        case ..<5: return 0
        case 5: return 30
        case 6: return 60
        case 7: return 300
        case 8: return 900
        default: return 3600
        }
    }

    /// Uses time since the phone started, so changing the clock doesn't shorten the wait.
    /// After a restart only the clock is left to go by.
    func remaining(now: Date, uptime: TimeInterval) -> TimeInterval {
        guard lockDuration > 0 else { return 0 }
        let elapsed = uptime >= lockedAtUptime ? uptime - lockedAtUptime : max(0, now.timeIntervalSince(lockedAt))
        return max(0, lockDuration - elapsed)
    }
}

/// Stores the PIN as a salted PBKDF2 hash. It is never kept in readable form.
struct Credentials {
    enum Outcome: Equatable {
        case accepted
        case rejected(attemptsLeft: Int)
        case lockedOut(TimeInterval)
    }

    private struct StoredHash: Codable {
        let salt: Data
        let hash: Data
        let iterations: Int
    }

    var store: any SecretStore
    var iterations = 310_000
    var now: () -> Date = { Date() }
    var uptime: () -> TimeInterval = {
        var time = timespec()
        clock_gettime(CLOCK_MONOTONIC, &time)
        return TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1_000_000_000
    }

    func hasPIN() throws -> Bool { try store.read("pin") != nil }

    func setPIN(_ pin: String) throws {
        try Self.validate(pin: pin)
        let salt = Data(try SecureRandom.bytes(16))
        let hash = try KeyDerivation.key(secret: pin, salt: salt, iterations: iterations)
        try store.write(JSONEncoder().encode(StoredHash(salt: salt, hash: hash, iterations: iterations)), for: "pin")
    }

    func clearAll() throws {
        for key in ["pin", "attempts", "biometricState"] { try store.delete(key) }
    }

    static func validate(pin: String) throws {
        let digits = pin.compactMap { "0123456789".firstIndex(of: $0) != nil ? $0.wholeNumberValue : nil }
        guard digits.count == 6, pin.count == 6 else { throw CredentialError.invalidPIN }
        let steps = Set(zip(digits, digits.dropFirst()).map { $1 - $0 })
        if steps == [0] || steps == [1] || steps == [-1] { throw CredentialError.weakPIN }
    }

    func lockoutRemaining() throws -> TimeInterval {
        try attempts().remaining(now: now(), uptime: uptime())
    }

    func verify(_ pin: String) throws -> Outcome {
        guard let data = try store.read("pin") else { throw CredentialError.notSet }
        let stored = try JSONDecoder().decode(StoredHash.self, from: data)

        var state = try attempts()
        let wait = state.remaining(now: now(), uptime: uptime())
        guard wait == 0 else { return .lockedOut(wait) }

        // The attempt is counted before checking, so closing the app mid-check doesn't give a free guess.
        state.failures += 1
        state.lockDuration = AttemptState.delay(afterFailures: state.failures)
        state.lockedAt = now()
        state.lockedAtUptime = uptime()
        try store.write(JSONEncoder().encode(state), for: "attempts")

        let candidate = try KeyDerivation.key(secret: pin, salt: stored.salt, iterations: stored.iterations)
        if Self.matches(candidate, stored.hash) {
            try store.delete("attempts")
            return .accepted
        }
        return state.lockDuration > 0 ? .lockedOut(state.lockDuration) : .rejected(attemptsLeft: 5 - state.failures)
    }

    private func attempts() throws -> AttemptState {
        guard let data = try store.read("attempts") else { return AttemptState() }
        return try JSONDecoder().decode(AttemptState.self, from: data)
    }

    /// Takes the same time wherever the first difference is.
    private static func matches(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        return zip(lhs, rhs).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
}
