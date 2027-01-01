import Foundation
import SwiftData

// Records link to each other by permanent UUID only, never by name.
//
// Uniqueness is checked in `Ledger` instead of with `@Attribute(.unique)`: SwiftData handles a
// unique collision by silently overwriting the older row, which must never happen to a payment.

@Model
final class Batch {
    var id: UUID
    var name: String
    var academicYear: String
    /// The full monthly fee. Ticking a student as paid records exactly this amount.
    var feeMinor: Int
    var notes: String
    var isArchived: Bool
    var archivedAt: Date?
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(), name: String, academicYear: String, feeMinor: Int = 0, notes: String = "",
         createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.academicYear = academicYear
        self.feeMinor = feeMinor
        self.notes = notes
        self.isArchived = false
        self.archivedAt = nil
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }
}

@Model
final class ClassPlace {
    var id: UUID
    var batchID: UUID
    var name: String
    var schedule: String
    var isArchived: Bool
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(), batchID: UUID, name: String, schedule: String = "", createdAt: Date = Date()) {
        self.id = id
        self.batchID = batchID
        self.name = name
        self.schedule = schedule
        self.isArchived = false
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }
}

@Model
final class Student {
    var id: UUID
    /// Never reused, even after archiving.
    var number: Int
    var fullName: String
    var phone: String
    var guardianName: String
    var guardianPhone: String
    var school: String
    var notes: String
    var batchID: UUID?
    var placeID: UUID?
    var joinedAt: Date
    var isArchived: Bool
    var archivedAt: Date?
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(), number: Int, fullName: String, phone: String = "", guardianName: String = "",
         guardianPhone: String = "", school: String = "", notes: String = "", batchID: UUID? = nil,
         placeID: UUID? = nil, joinedAt: Date = Date(), createdAt: Date = Date()) {
        self.id = id
        self.number = number
        self.fullName = fullName
        self.phone = phone
        self.guardianName = guardianName
        self.guardianPhone = guardianPhone
        self.school = school
        self.notes = notes
        self.batchID = batchID
        self.placeID = placeID
        self.joinedAt = joinedAt
        self.isArchived = false
        self.archivedAt = nil
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    var code: String { StudentCode.text(number) }
}

enum StudentCode {
    static func text(_ number: Int) -> String { String(format: "CL-%04d", number) }
}

/// One stretch of time a student spent in a batch and place. Transfers close one and open the
/// next, so past months always report the class the student was in at the time.
@Model
final class Enrollment {
    var id: UUID
    var studentID: UUID
    var batchID: UUID?
    var placeID: UUID?
    var batchName: String
    var placeName: String
    var academicYear: String
    var startedAt: Date
    var endedAt: Date?
    var note: String

    init(id: UUID = UUID(), studentID: UUID, batchID: UUID?, placeID: UUID?, batchName: String, placeName: String,
         academicYear: String, startedAt: Date, endedAt: Date? = nil, note: String = "") {
        self.id = id
        self.studentID = studentID
        self.batchID = batchID
        self.placeID = placeID
        self.batchName = batchName
        self.placeName = placeName
        self.academicYear = academicYear
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.note = note
    }

    /// True if this was the student's class when the period closed.
    func covers(_ period: Period) -> Bool {
        guard startedAt < period.end else { return false }
        guard let endedAt else { return true }
        return endedAt >= period.end
    }
}

/// Payments are never edited or deleted. Mistakes are reversed, with a reason.
/// Names are copied in so a receipt always reads as it did on the day.
@Model
final class Payment {
    var id: UUID
    var reference: String
    var studentID: UUID
    var studentCode: String
    var studentName: String
    var periodKey: Int
    var amountMinor: Int
    var currencyCode: String
    var paidAt: Date
    var recordedAt: Date
    var note: String
    var batchID: UUID?
    var batchName: String
    var placeID: UUID?
    var placeName: String
    var academicYear: String
    var isReversed: Bool
    var reversedAt: Date?
    var reversalReason: String

    init(id: UUID = UUID(), reference: String, studentID: UUID, studentCode: String, studentName: String,
         periodKey: Int, amountMinor: Int, currencyCode: String, paidAt: Date, recordedAt: Date, note: String,
         batchID: UUID?, batchName: String, placeID: UUID?, placeName: String, academicYear: String) {
        self.id = id
        self.reference = reference
        self.studentID = studentID
        self.studentCode = studentCode
        self.studentName = studentName
        self.periodKey = periodKey
        self.amountMinor = amountMinor
        self.currencyCode = currencyCode
        self.paidAt = paidAt
        self.recordedAt = recordedAt
        self.note = note
        self.batchID = batchID
        self.batchName = batchName
        self.placeID = placeID
        self.placeName = placeName
        self.academicYear = academicYear
        self.isReversed = false
        self.reversedAt = nil
        self.reversalReason = ""
    }

    var periodTitle: String { Period(key: periodKey)?.title ?? String(periodKey) }
    var amountText: String { Money.format(amountMinor, currency: currencyCode) }
}

@Model
final class AuditEntry {
    var id: UUID
    var timestamp: Date
    var action: String
    var entityID: UUID?
    var summary: String
    var detail: String

    init(id: UUID = UUID(), timestamp: Date, action: String, entityID: UUID?, summary: String, detail: String) {
        self.id = id
        self.timestamp = timestamp
        self.action = action
        self.entityID = entityID
        self.summary = summary
        self.detail = detail
    }
}

enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] {
        [Batch.self, ClassPlace.self, Student.self, Enrollment.self, Payment.self, AuditEntry.self]
    }
}
