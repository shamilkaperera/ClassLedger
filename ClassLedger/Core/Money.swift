import Foundation

/// Money is stored as whole minor units (cents) so totals are always exact.
enum Money {
    static let maximumMinor = 1_000_000_000_00

    static func fractionDigits(for currency: String) -> Int {
        switch currency {
        case "JPY", "KRW", "VND", "CLP", "ISK", "UGX", "RWF", "XAF", "XOF", "PYG": return 0
        case "KWD", "BHD", "OMR", "JOD", "TND", "IQD", "LYD": return 3
        default: return 2
        }
    }

    private static func scale(for currency: String) -> Int {
        (0..<fractionDigits(for: currency)).reduce(1) { value, _ in value * 10 }
    }

    /// Parses typed text such as "2,500" or "2500.50". Returns nil for anything ambiguous,
    /// zero, negative, or with too many decimals. It never rounds.
    static func parse(_ text: String, currency: String, locale: Locale = .current) -> Int? {
        let decimalMark = Character(locale.decimalSeparator ?? ".")
        let groupMark = Character(locale.groupingSeparator ?? ",")
        let trimmed = text.filter { !$0.isWhitespace }
        guard !trimmed.isEmpty else { return nil }

        let parts = trimmed.split(separator: decimalMark, omittingEmptySubsequences: false)
        guard parts.count <= 2 else { return nil }

        let groups = parts[0].split(separator: groupMark, omittingEmptySubsequences: false)
        if groups.count > 1 {
            guard let first = groups.first, (1...3).contains(first.count),
                  groups.last?.count == 3,
                  groups.dropFirst().allSatisfy({ $0.count == 3 || $0.count == 2 }) else { return nil }
        }
        guard let whole = digits(groups.joined()), whole.count <= 12 else { return nil }

        let places = fractionDigits(for: currency)
        var fraction = ""
        if parts.count == 2 {
            if !parts[1].isEmpty {
                guard let value = digits(String(parts[1])), value.count <= places else { return nil }
                fraction = value
            }
        }
        fraction = fraction.padding(toLength: places, withPad: "0", startingAt: 0)
        guard let minor = Int(whole + fraction), minor > 0, minor <= maximumMinor else { return nil }
        return minor
    }

    /// Normalises any Unicode decimal digits to ASCII. Nil if another character is present.
    private static func digits(_ text: String) -> String? {
        guard !text.isEmpty else { return nil }
        var result = ""
        for character in text {
            guard let value = character.wholeNumberValue, (0...9).contains(value) else { return nil }
            result += String(value)
        }
        return result
    }

    static func decimal(_ minor: Int, currency: String) -> Decimal {
        Decimal(minor) / Decimal(scale(for: currency))
    }

    static func format(_ minor: Int, currency: String) -> String {
        let places = fractionDigits(for: currency)
        let hasFraction = minor % scale(for: currency) != 0
        return decimal(minor, currency: currency).formatted(
            .currency(code: currency).precision(.fractionLength(hasFraction ? places : 0))
        )
    }

    /// Plain machine-readable number for CSV, e.g. 2500.00.
    static func plain(_ minor: Int, currency: String) -> String {
        let places = fractionDigits(for: currency)
        let divisor = scale(for: currency)
        guard places > 0 else { return String(minor) }
        return "\(minor / divisor)." + String(format: "%0\(places)d", minor % divisor)
    }
}
