import Foundation
import Observation

/// Preferences that are not sensitive.
@MainActor
@Observable
final class AppSettings {
    private(set) var currency: String
    private(set) var lastBackup: Date?
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        currency = defaults.string(forKey: "currency") ?? Locale.current.currency?.identifier ?? "LKR"
        lastBackup = defaults.object(forKey: "lastBackup") as? Date
        // Saved at once, so travelling with a different region setting never changes the currency.
        defaults.set(currency, forKey: "currency")
    }

    func setCurrency(_ code: String) {
        currency = code
        defaults.set(code, forKey: "currency")
    }

    func noteBackup(at date: Date) {
        lastBackup = date
        defaults.set(date, forKey: "lastBackup")
    }

    var backupIsDue: Bool {
        guard let lastBackup else { return true }
        return Date().timeIntervalSince(lastBackup) > 7 * 86_400
    }
}
