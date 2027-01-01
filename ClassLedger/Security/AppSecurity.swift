import Foundation
import LocalAuthentication
import Observation

@MainActor
@Observable
final class AppSecurity {
    enum State { case needsSetup, locked, unlocked }

    private(set) var state: State = .locked
    /// Records are never put on screen before the first unlock.
    private(set) var hasUnlocked = false
    /// True while the app is not in front, so the app switcher shows a cover instead of records.
    private(set) var isCovered = false
    private(set) var usesPassword = false
    private(set) var biometricsEnabled: Bool
    /// Seconds in the background before locking.
    private(set) var backgroundDelay: Int
    /// Seconds without a touch before locking. 0 means never.
    private(set) var idleDelay: Int
    private(set) var startupError: String?

    @ObservationIgnored let credentials: Credentials
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var backgroundedAt: TimeInterval?
    @ObservationIgnored private var lastTouch: TimeInterval = 0
    @ObservationIgnored private var idleTask: Task<Void, Never>?

    static let backgroundChoices = [0, 30, 60, 300]
    static let idleChoices = [60, 120, 300, 600, 0]

    init(credentials: Credentials = Credentials(store: KeychainStore()), defaults: UserDefaults = .standard) {
        self.credentials = credentials
        self.defaults = defaults
        defaults.register(defaults: ["biometrics": false, "backgroundDelay": 0, "idleDelay": 120])
        biometricsEnabled = defaults.bool(forKey: "biometrics")
        backgroundDelay = defaults.integer(forKey: "backgroundDelay")
        idleDelay = defaults.integer(forKey: "idleDelay")
    }

    /// Call once at launch, before the database is opened.
    func start(storeExists: Bool) {
        startupError = nil
        do {
            // The Keychain outlives a deleted app. With no database there is nothing left to protect,
            // so a PIN from an earlier installation is cleared.
            if !storeExists, !defaults.bool(forKey: "setupDone") { try credentials.clearAll() }
            state = try credentials.isSet(.pin) ? .locked : .needsSetup
            usesPassword = try credentials.isSet(.password)
        } catch {
            // If the Keychain can't be read the app stays locked; it never falls back to open.
            state = .locked
            startupError = error.localizedDescription
        }
    }

    // MARK: Unlocking

    func completeSetup(pin: String) throws {
        guard state == .needsSetup else { return }
        try credentials.setPIN(pin)
        defaults.set(true, forKey: "setupDone")
        unlock()
    }

    func verify(_ secret: String) async throws -> Credentials.Outcome {
        let credentials = credentials
        let kind: Credentials.Kind = usesPassword ? .password : .pin
        return try await Task.detached(priority: .userInitiated) { try credentials.verify(secret, kind: kind) }.value
    }

    func unlock() {
        state = .unlocked
        hasUnlocked = true
        backgroundedAt = nil
        noteActivity()
        watchForIdle()
    }

    func lock() {
        guard state == .unlocked else { return }
        state = .locked
        idleTask?.cancel()
    }

    // MARK: Automatic locking

    func willLeaveForeground() { isCovered = true }

    func didEnterBackground() {
        isCovered = true
        guard state == .unlocked else { return }
        if backgroundDelay == 0 {
            lock()
        } else {
            backgroundedAt = credentials.uptime()
        }
    }

    func didBecomeActive() {
        if let since = backgroundedAt {
            if credentials.uptime() - since >= TimeInterval(backgroundDelay) { lock() }
            // Time away is governed by the background setting only, so the idle timer starts afresh.
            noteActivity()
        }
        backgroundedAt = nil
        isCovered = false
    }

    func noteActivity() { lastTouch = credentials.uptime() }

    private func lockIfIdle() {
        if idleDelay > 0, credentials.uptime() - lastTouch >= TimeInterval(idleDelay) { lock() }
    }

    private func watchForIdle() {
        idleTask?.cancel()
        idleTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled, let self, self.state == .unlocked else { return }
                if !self.isCovered { self.lockIfIdle() }
            }
        }
    }

    // MARK: Settings

    func setBackgroundDelay(_ seconds: Int) {
        backgroundDelay = seconds
        defaults.set(seconds, forKey: "backgroundDelay")
    }

    func setIdleDelay(_ seconds: Int) {
        idleDelay = seconds
        defaults.set(seconds, forKey: "idleDelay")
    }

    func changePIN(_ pin: String) throws { try credentials.setPIN(pin) }

    func setPassword(_ password: String) throws {
        try credentials.setPassword(password)
        usesPassword = true
    }

    func removePassword() throws {
        try credentials.removePassword()
        usesPassword = false
    }

    // MARK: Face ID

    /// "Face ID" or "Touch ID", or nil if this phone has neither set up.
    var biometricName: String? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        return context.biometryType == .touchID ? "Touch ID" : "Face ID"
    }

    func setBiometrics(_ enabled: Bool) async -> Bool {
        if enabled {
            guard await evaluateBiometrics(reason: "Turn on quick unlocking"), rememberEnrolledFaces() else { return false }
        }
        biometricsEnabled = enabled
        defaults.set(enabled, forKey: "biometrics")
        return true
    }

    func authenticateWithBiometrics(reason: String) async -> Bool {
        guard biometricsEnabled else { return false }
        // If a face or fingerprint was added to the phone since, the PIN is required again.
        guard enrolledFacesAreUnchanged() else {
            biometricsEnabled = false
            defaults.set(false, forKey: "biometrics")
            return false
        }
        return await evaluateBiometrics(reason: reason)
    }

    private func evaluateBiometrics(reason: String) async -> Bool {
        let context = LAContext()
        context.localizedFallbackTitle = ""
        context.localizedCancelTitle = usesPassword ? "Use password" : "Use PIN"
        return (try? await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason)) ?? false
    }

    private func currentBiometricState() -> Data? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { return nil }
        return context.evaluatedPolicyDomainState
    }

    private func rememberEnrolledFaces() -> Bool {
        guard let current = currentBiometricState() else { return false }
        return (try? credentials.store.write(current, for: "biometricState")) != nil
    }

    private func enrolledFacesAreUnchanged() -> Bool {
        // Temporarily unavailable, for example after too many tries: leave the setting alone.
        guard let current = currentBiometricState() else { return true }
        return (try? credentials.store.read("biometricState")) == current
    }
}
