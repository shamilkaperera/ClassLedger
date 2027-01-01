import Foundation

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Case, accent and width differences are ignored when comparing names.
    var folded: String {
        trimmed.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    var digitsOnly: String {
        String(compactMap { $0.wholeNumberValue.flatMap { (0...9).contains($0) ? Character(String($0)) : nil } })
    }
}

enum Validation {
    static func name(_ text: String, field: String) throws -> String {
        let value = text.trimmed
        guard !value.isEmpty else { throw LedgerError.emptyName(field) }
        return value
    }

    static func phone(_ text: String) throws -> String {
        let value = text.trimmed
        guard !value.isEmpty else { return "" }
        let allowed = CharacterSet(charactersIn: "+-() .").union(.decimalDigits)
        guard value.unicodeScalars.allSatisfy(allowed.contains),
              (7...15).contains(value.digitsOnly.count) else { throw LedgerError.invalidPhone }
        return value
    }
}

enum StudentSearch {
    /// Matches name, student ID, or either phone number. "077 123" also finds "+94 77 123".
    static func matches(query: String, name: String, code: String, phones: [String]) -> Bool {
        let text = query.folded
        guard !text.isEmpty else { return true }

        let foldedName = name.folded
        let words = text.split(separator: " ")
        if words.allSatisfy({ foldedName.contains($0) }) { return true }
        if code.folded.contains(text) { return true }

        let phoneCharacters = CharacterSet(charactersIn: "+-() .").union(.decimalDigits)
        guard text.unicodeScalars.allSatisfy(phoneCharacters.contains) else { return false }
        let queryDigits = text.digitsOnly
        guard !queryDigits.isEmpty else { return false }
        if let typed = Int(queryDigits), let number = Int(code.digitsOnly), typed == number { return true }
        let localDigits = queryDigits.hasPrefix("0") ? String(queryDigits.dropFirst()) : queryDigits
        guard localDigits.count >= 3 else { return false }
        return phones.contains { $0.digitsOnly.contains(localDigits) }
    }
}
