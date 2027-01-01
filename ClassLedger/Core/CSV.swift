import Foundation

enum CSV {
    /// UTF-8 with a byte-order mark so Excel shows Sinhala, Tamil and accented names correctly.
    static func data(header: [String], rows: [[String]]) -> Data {
        let lines = ([header] + rows).map { $0.map(field).joined(separator: ",") }
        return Data([0xEF, 0xBB, 0xBF]) + Data((lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    static func field(_ raw: String) -> String {
        var value = raw
        // A cell starting with one of these can run as a formula in a spreadsheet.
        if let first = value.unicodeScalars.first, "=+-@\t\r".unicodeScalars.contains(first), !isPlainNumber(value) {
            value = "'" + value
        }
        let needsQuotes = value.unicodeScalars.contains { ",\"\r\n".unicodeScalars.contains($0) }
        return needsQuotes ? "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : value
    }

    /// Phone numbers such as +94 77 123 4567 are harmless and stay as typed.
    private static func isPlainNumber(_ value: String) -> Bool {
        guard value.first == "+" else { return false }
        return value.dropFirst().allSatisfy { $0.isNumber || $0 == " " }
    }
}
