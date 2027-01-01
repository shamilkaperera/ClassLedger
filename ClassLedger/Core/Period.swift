import Foundation

extension Calendar {
    /// All periods use the Gregorian calendar, whatever calendar the phone displays.
    static var ledger: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_GB")
        calendar.timeZone = .current
        return calendar
    }
}

/// One payment month. `key` is stored in the database as yyyymm, e.g. 202701.
struct Period: Hashable, Comparable, Codable, Identifiable, Sendable {
    let key: Int

    var id: Int { key }
    var year: Int { key / 100 }
    var month: Int { key % 100 }

    init?(key: Int) {
        guard (1...12).contains(key % 100), (2000...2199).contains(key / 100) else { return nil }
        self.key = key
    }

    init(containing date: Date) {
        let parts = Calendar.ledger.dateComponents([.year, .month], from: date)
        key = (parts.year ?? 2000) * 100 + (parts.month ?? 1)
    }

    private init(monthIndex: Int) {
        key = (monthIndex / 12) * 100 + monthIndex % 12 + 1
    }

    static var current: Period { Period(containing: Date()) }

    func adding(_ months: Int) -> Period {
        Period(monthIndex: year * 12 + (month - 1) + months)
    }

    var start: Date {
        Calendar.ledger.date(from: DateComponents(year: year, month: month, day: 1)) ?? .distantPast
    }

    /// The first instant after the period.
    var end: Date { adding(1).start }

    func contains(_ date: Date) -> Bool { date >= start && date < end }

    var monthName: String { Calendar.ledger.standaloneMonthSymbols[month - 1] }
    var shortMonthName: String { Calendar.ledger.shortStandaloneMonthSymbols[month - 1] }
    var title: String { "\(monthName) \(String(year))" }
    /// Used in CSV files and file names.
    var isoTitle: String { String(format: "%04d-%02d", year, month) }

    static func < (lhs: Period, rhs: Period) -> Bool { lhs.key < rhs.key }
}

extension Date {
    var dayText: String {
        formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: .current, calendar: .ledger))
    }

    var dayTimeText: String {
        formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: .current, calendar: .ledger))
    }

    /// yyyy-MM-dd in local time, for CSV files.
    var isoDay: String {
        let parts = Calendar.ledger.dateComponents([.year, .month, .day], from: self)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
