import Foundation

extension Calendar {
    /// Gregorian, whatever calendar the phone displays.
    static var ledger: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_GB")
        calendar.timeZone = .current
        return calendar
    }
}

extension Date {
    /// "January 2027", the suggested name for a payment period.
    var monthTitle: String {
        let parts = Calendar.ledger.dateComponents([.year, .month], from: self)
        return "\(Calendar.ledger.standaloneMonthSymbols[(parts.month ?? 1) - 1]) \(String(parts.year ?? 2000))"
    }

    var dayText: String {
        formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: .current, calendar: .ledger))
    }

    /// Safe in a file name, and sorts by date.
    var fileStamp: String {
        let parts = Calendar.ledger.dateComponents([.year, .month, .day, .hour, .minute, .second], from: self)
        return String(format: "%04d-%02d-%02d %02d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
                      parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }
}
