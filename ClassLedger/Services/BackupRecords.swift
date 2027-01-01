import Foundation

// Plain copies of the database models. They are what goes into a backup file. They need no
// live database, so checking a file never touches the real records.

protocol BackupRecord: Codable, Equatable, Identifiable, Sendable where ID == UUID {}

struct BatchRecord: BackupRecord {
    var id: UUID
    var name: String
    var createdAt: Date
}

extension Batch {
    var record: BatchRecord {
        BatchRecord(
            id: id,
            name: name,
            createdAt: createdAt
        )
    }

    convenience init(_ record: BatchRecord) {
        self.init(name: record.name)
        apply(record)
    }

    func apply(_ record: BatchRecord) {
        id = record.id
        name = record.name
        createdAt = record.createdAt
    }
}

struct ClassPlaceRecord: BackupRecord {
    var id: UUID
    var batchID: UUID
    var name: String
    var createdAt: Date
}

extension ClassPlace {
    var record: ClassPlaceRecord {
        ClassPlaceRecord(
            id: id,
            batchID: batchID,
            name: name,
            createdAt: createdAt
        )
    }

    convenience init(_ record: ClassPlaceRecord) {
        self.init(batchID: record.batchID, name: record.name)
        apply(record)
    }

    func apply(_ record: ClassPlaceRecord) {
        id = record.id
        batchID = record.batchID
        name = record.name
        createdAt = record.createdAt
    }
}

struct StudentRecord: BackupRecord {
    var id: UUID
    var number: Int
    var fullName: String
    var phone: String
    var batchID: UUID
    var placeID: UUID
    var createdAt: Date
}

extension Student {
    var record: StudentRecord {
        StudentRecord(
            id: id,
            number: number,
            fullName: fullName,
            phone: phone,
            batchID: batchID,
            placeID: placeID,
            createdAt: createdAt
        )
    }

    convenience init(_ record: StudentRecord) {
        self.init(number: record.number, fullName: record.fullName, phone: record.phone, batchID: record.batchID, placeID: record.placeID)
        apply(record)
    }

    func apply(_ record: StudentRecord) {
        id = record.id
        number = record.number
        fullName = record.fullName
        phone = record.phone
        batchID = record.batchID
        placeID = record.placeID
        createdAt = record.createdAt
    }
}

struct PayPeriodRecord: BackupRecord {
    var id: UUID
    var name: String
    var startedAt: Date
}

extension PayPeriod {
    var record: PayPeriodRecord {
        PayPeriodRecord(
            id: id,
            name: name,
            startedAt: startedAt
        )
    }

    convenience init(_ record: PayPeriodRecord) {
        self.init(name: record.name)
        apply(record)
    }

    func apply(_ record: PayPeriodRecord) {
        id = record.id
        name = record.name
        startedAt = record.startedAt
    }
}

struct PaymentRecord: BackupRecord {
    var id: UUID
    var code: String
    var studentID: UUID
    var studentNumber: Int
    var studentName: String
    var classText: String
    var periodID: UUID
    var periodName: String
    var paidAt: Date
    var undoneAt: Date?
}

extension Payment {
    var record: PaymentRecord {
        PaymentRecord(
            id: id,
            code: code,
            studentID: studentID,
            studentNumber: studentNumber,
            studentName: studentName,
            classText: classText,
            periodID: periodID,
            periodName: periodName,
            paidAt: paidAt,
            undoneAt: undoneAt
        )
    }

    convenience init(_ record: PaymentRecord) {
        self.init(code: record.code, studentID: record.studentID, studentNumber: record.studentNumber, studentName: record.studentName, classText: record.classText, periodID: record.periodID, periodName: record.periodName, paidAt: record.paidAt)
        apply(record)
    }

    func apply(_ record: PaymentRecord) {
        id = record.id
        code = record.code
        studentID = record.studentID
        studentNumber = record.studentNumber
        studentName = record.studentName
        classText = record.classText
        periodID = record.periodID
        periodName = record.periodName
        paidAt = record.paidAt
        undoneAt = record.undoneAt
    }
}
