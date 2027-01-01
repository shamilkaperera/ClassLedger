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
    var createdAt: Date

    init(id: UUID = UUID(), name: String, createdAt: Date = Date()) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
    }
}

@Model
final class ClassPlace {
    var id: UUID
    var batchID: UUID
    var name: String
    var createdAt: Date

    init(id: UUID = UUID(), batchID: UUID, name: String, createdAt: Date = Date()) {
        self.id = id
        self.batchID = batchID
        self.name = name
        self.createdAt = createdAt
    }
}

@Model
final class Student {
    var id: UUID
    var number: Int
    var fullName: String
    var phone: String
    var batchID: UUID
    var placeID: UUID
    var createdAt: Date

    init(id: UUID = UUID(), number: Int, fullName: String, phone: String, batchID: UUID, placeID: UUID,
         createdAt: Date = Date()) {
        self.id = id
        self.number = number
        self.fullName = fullName
        self.phone = phone
        self.batchID = batchID
        self.placeID = placeID
        self.createdAt = createdAt
    }

    var code: String { StudentCode.text(number) }
}

enum StudentCode {
    static func text(_ number: Int) -> String { String(format: "CL-%04d", number) }
}

/// Starting a new period makes every student unpaid again. Earlier periods keep their payments.
@Model
final class PayPeriod {
    var id: UUID
    var name: String
    var startedAt: Date

    init(id: UUID = UUID(), name: String, startedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.startedAt = startedAt
    }
}

/// Names are copied in, so a receipt still reads correctly after a student is moved or deleted.
@Model
final class Payment {
    var id: UUID
    var code: String
    var studentID: UUID
    var studentNumber: Int
    var studentName: String
    /// Batch and place. Not called `className`, which Apple's storage classes already use.
    var classText: String
    var periodID: UUID
    var periodName: String
    var paidAt: Date
    /// Set when a tick is undone. The record stays, and its code is never used again.
    var undoneAt: Date?

    init(id: UUID = UUID(), code: String, studentID: UUID, studentNumber: Int, studentName: String, classText: String,
         periodID: UUID, periodName: String, paidAt: Date) {
        self.id = id
        self.code = code
        self.studentID = studentID
        self.studentNumber = studentNumber
        self.studentName = studentName
        self.classText = classText
        self.periodID = periodID
        self.periodName = periodName
        self.paidAt = paidAt
        self.undoneAt = nil
    }

    var displayCode: String { ReceiptCode.display(code) }
    var shareText: String {
        "Payment received\n\(studentName)\n\(periodName)\nReceipt code: \(displayCode)"
    }
}

enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] {
        [Batch.self, ClassPlace.self, Student.self, PayPeriod.self, Payment.self]
    }
}
