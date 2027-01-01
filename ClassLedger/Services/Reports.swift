import Foundation

/// One student's position for one period.
struct StudentStatus: Identifiable {
    let student: Student
    let enrollment: Enrollment?
    let payment: Payment?

    var id: UUID { student.id }
    var isPaid: Bool { payment != nil }
    var batchID: UUID? { payment.map(\.batchID) ?? enrollment?.batchID }
    var placeID: UUID? { payment.map(\.placeID) ?? enrollment?.placeID }
}

struct ClassTotal: Identifiable {
    let id: String
    let name: String
    let detail: String
    let paid: Int
    let unpaid: Int
    let collectedMinor: Int
    var places: [ClassTotal] = []

    var expected: Int { paid + unpaid }
}

struct PeriodReport {
    let period: Period
    let rows: [StudentStatus]
    /// Payments for this period, whenever the money arrived.
    let feesMinor: Int
    /// Money that arrived during this month, whichever period it was for.
    let receivedMinor: Int
    let batches: [ClassTotal]

    var paid: [StudentStatus] { rows.filter(\.isPaid) }
    var unpaid: [StudentStatus] { rows.filter { !$0.isPaid } }

    init(period: Period, students: [Student], enrollments: [Enrollment], payments: [Payment],
         batches: [Batch], places: [ClassPlace]) {
        self.period = period
        let active = payments.filter { !$0.isReversed }
        let forPeriod = Dictionary(active.filter { $0.periodKey == period.key }.map { ($0.studentID, $0) },
                                   uniquingKeysWith: { first, _ in first })
        let covering = Dictionary(enrollments.filter { $0.covers(period) }.map { ($0.studentID, $0) },
                                  uniquingKeysWith: { $0.startedAt > $1.startedAt ? $0 : $1 })
        rows = students.compactMap { student in
            let payment = forPeriod[student.id]
            let enrollment = covering[student.id]
            guard payment != nil || enrollment != nil else { return nil }
            return StudentStatus(student: student, enrollment: enrollment, payment: payment)
        }
        .sorted { $0.student.fullName.localizedStandardCompare($1.student.fullName) == .orderedAscending }

        feesMinor = forPeriod.values.reduce(0) { $0 + $1.amountMinor }
        receivedMinor = active.filter { period.contains($0.paidAt) }.reduce(0) { $0 + $1.amountMinor }

        let batchByID = Dictionary(batches.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let placeByID = Dictionary(places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        func total(id: String, name: String, detail: String, _ rows: [StudentStatus]) -> ClassTotal {
            let paidRows = rows.filter(\.isPaid)
            return ClassTotal(id: id, name: name, detail: detail, paid: paidRows.count,
                              unpaid: rows.count - paidRows.count,
                              collectedMinor: paidRows.reduce(0) { $0 + ($1.payment?.amountMinor ?? 0) })
        }

        self.batches = Dictionary(grouping: rows, by: \.batchID).map { batchID, rows in
            let batch = batchID.flatMap { batchByID[$0] }
            var result = total(id: batchID?.uuidString ?? "none", name: batch?.name ?? "Unassigned",
                               detail: batch?.academicYear ?? "", rows)
            result.places = Dictionary(grouping: rows, by: \.placeID).map { placeID, rows in
                total(id: "\(result.id)-\(placeID?.uuidString ?? "none")",
                      name: placeID.flatMap { placeByID[$0]?.name } ?? "No place", detail: "", rows)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            return result
        }
        .sorted { ($0.name, $0.detail, $0.id) < ($1.name, $1.detail, $1.id) }
    }
}

enum ReportCSV {
    private static func classNames(_ row: StudentStatus) -> [String] {
        [row.payment?.batchName ?? row.enrollment?.batchName ?? "",
         row.payment?.placeName ?? row.enrollment?.placeName ?? ""]
    }

    static func payments(_ payments: [Payment]) -> Data {
        CSV.data(
            header: ["Reference", "Status", "Student ID", "Student", "Period", "Amount", "Currency", "Payment date",
                     "Batch", "Academic year", "Place", "Note", "Reversed on", "Reversal reason"],
            rows: payments.sorted { $0.paidAt < $1.paidAt }.map {
                [$0.reference, $0.isReversed ? "Reversed" : "Paid", $0.studentCode, $0.studentName,
                 Period(key: $0.periodKey)?.isoTitle ?? "", Money.plain($0.amountMinor, currency: $0.currencyCode),
                 $0.currencyCode, $0.paidAt.isoDay, $0.batchName, $0.academicYear, $0.placeName, $0.note,
                 $0.reversedAt?.isoDay ?? "", $0.reversalReason]
            }
        )
    }

    static func students(_ report: PeriodReport, rows: [StudentStatus]) -> Data {
        CSV.data(
            header: ["Period", "Student ID", "Student", "Phone", "Guardian", "Guardian phone", "Batch", "Place",
                     "Status", "Amount", "Payment date", "Reference"],
            rows: rows.map { row in
                [report.period.isoTitle, row.student.code, row.student.fullName, row.student.phone,
                 row.student.guardianName, row.student.guardianPhone] + classNames(row) +
                [row.isPaid ? "Paid" : "Unpaid",
                 row.payment.map { Money.plain($0.amountMinor, currency: $0.currencyCode) } ?? "",
                 row.payment?.paidAt.isoDay ?? "", row.payment?.reference ?? ""]
            }
        )
    }

    static func batches(_ report: PeriodReport, currency: String) -> Data {
        var rows: [[String]] = []
        for batch in report.batches {
            for place in batch.places {
                rows.append([report.period.isoTitle, batch.name, batch.detail, place.name, String(place.expected),
                             String(place.paid), String(place.unpaid),
                             Money.plain(place.collectedMinor, currency: currency), currency])
            }
        }
        return CSV.data(header: ["Period", "Batch", "Academic year", "Place", "Students", "Paid", "Unpaid",
                                 "Collected", "Currency"], rows: rows)
    }
}
