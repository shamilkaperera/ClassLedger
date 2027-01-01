import Foundation

// Plain copies of the database models. They are what goes into a backup file, and what the
// restore planner compares, so neither needs a live database.

protocol BackupRecord: Codable, Equatable, Identifiable, Sendable where ID == UUID {}

struct BatchRecord: BackupRecord {
    var id: UUID
    var name: String
    var academicYear: String
    var feeMinor: Int
    var notes: String
    var isArchived: Bool
    var archivedAt: Date?
    var createdAt: Date
    var updatedAt: Date
}

extension Batch {
    var record: BatchRecord {
        BatchRecord(
            id: id,
            name: name,
            academicYear: academicYear,
            feeMinor: feeMinor,
            notes: notes,
            isArchived: isArchived,
            archivedAt: archivedAt,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    convenience init(_ record: BatchRecord) {
        self.init(name: record.name, academicYear: record.academicYear)
        apply(record)
    }

    func apply(_ record: BatchRecord) {
        id = record.id
        name = record.name
        academicYear = record.academicYear
        feeMinor = record.feeMinor
        notes = record.notes
        isArchived = record.isArchived
        archivedAt = record.archivedAt
        createdAt = record.createdAt
        updatedAt = record.updatedAt
    }
}

struct ClassPlaceRecord: BackupRecord {
    var id: UUID
    var batchID: UUID
    var name: String
    var schedule: String
    var isArchived: Bool
    var createdAt: Date
    var updatedAt: Date
}

extension ClassPlace {
    var record: ClassPlaceRecord {
        ClassPlaceRecord(
            id: id,
            batchID: batchID,
            name: name,
            schedule: schedule,
            isArchived: isArchived,
            createdAt: createdAt,
            updatedAt: updatedAt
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
        schedule = record.schedule
        isArchived = record.isArchived
        createdAt = record.createdAt
        updatedAt = record.updatedAt
    }
}

struct StudentRecord: BackupRecord {
    var id: UUID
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
}

extension Student {
    var record: StudentRecord {
        StudentRecord(
            id: id,
            number: number,
            fullName: fullName,
            phone: phone,
            guardianName: guardianName,
            guardianPhone: guardianPhone,
            school: school,
            notes: notes,
            batchID: batchID,
            placeID: placeID,
            joinedAt: joinedAt,
            isArchived: isArchived,
            archivedAt: archivedAt,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    convenience init(_ record: StudentRecord) {
        self.init(number: record.number, fullName: record.fullName)
        apply(record)
    }

    func apply(_ record: StudentRecord) {
        id = record.id
        number = record.number
        fullName = record.fullName
        phone = record.phone
        guardianName = record.guardianName
        guardianPhone = record.guardianPhone
        school = record.school
        notes = record.notes
        batchID = record.batchID
        placeID = record.placeID
        joinedAt = record.joinedAt
        isArchived = record.isArchived
        archivedAt = record.archivedAt
        createdAt = record.createdAt
        updatedAt = record.updatedAt
    }
}

struct EnrollmentRecord: BackupRecord {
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
}

extension Enrollment {
    var record: EnrollmentRecord {
        EnrollmentRecord(
            id: id,
            studentID: studentID,
            batchID: batchID,
            placeID: placeID,
            batchName: batchName,
            placeName: placeName,
            academicYear: academicYear,
            startedAt: startedAt,
            endedAt: endedAt,
            note: note
        )
    }

    convenience init(_ record: EnrollmentRecord) {
        self.init(studentID: record.studentID, batchID: record.batchID, placeID: record.placeID, batchName: record.batchName, placeName: record.placeName, academicYear: record.academicYear, startedAt: record.startedAt)
        apply(record)
    }

    func apply(_ record: EnrollmentRecord) {
        id = record.id
        studentID = record.studentID
        batchID = record.batchID
        placeID = record.placeID
        batchName = record.batchName
        placeName = record.placeName
        academicYear = record.academicYear
        startedAt = record.startedAt
        endedAt = record.endedAt
        note = record.note
    }
}

struct PaymentRecord: BackupRecord {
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
}

extension Payment {
    var record: PaymentRecord {
        PaymentRecord(
            id: id,
            reference: reference,
            studentID: studentID,
            studentCode: studentCode,
            studentName: studentName,
            periodKey: periodKey,
            amountMinor: amountMinor,
            currencyCode: currencyCode,
            paidAt: paidAt,
            recordedAt: recordedAt,
            note: note,
            batchID: batchID,
            batchName: batchName,
            placeID: placeID,
            placeName: placeName,
            academicYear: academicYear,
            isReversed: isReversed,
            reversedAt: reversedAt,
            reversalReason: reversalReason
        )
    }

    convenience init(_ record: PaymentRecord) {
        self.init(reference: record.reference, studentID: record.studentID, studentCode: record.studentCode, studentName: record.studentName, periodKey: record.periodKey, amountMinor: record.amountMinor, currencyCode: record.currencyCode, paidAt: record.paidAt, recordedAt: record.recordedAt, note: record.note, batchID: record.batchID, batchName: record.batchName, placeID: record.placeID, placeName: record.placeName, academicYear: record.academicYear)
        apply(record)
    }

    func apply(_ record: PaymentRecord) {
        id = record.id
        reference = record.reference
        studentID = record.studentID
        studentCode = record.studentCode
        studentName = record.studentName
        periodKey = record.periodKey
        amountMinor = record.amountMinor
        currencyCode = record.currencyCode
        paidAt = record.paidAt
        recordedAt = record.recordedAt
        note = record.note
        batchID = record.batchID
        batchName = record.batchName
        placeID = record.placeID
        placeName = record.placeName
        academicYear = record.academicYear
        isReversed = record.isReversed
        reversedAt = record.reversedAt
        reversalReason = record.reversalReason
    }
}

struct AuditEntryRecord: BackupRecord {
    var id: UUID
    var timestamp: Date
    var action: String
    var entityID: UUID?
    var summary: String
    var detail: String
}

extension AuditEntry {
    var record: AuditEntryRecord {
        AuditEntryRecord(
            id: id,
            timestamp: timestamp,
            action: action,
            entityID: entityID,
            summary: summary,
            detail: detail
        )
    }

    convenience init(_ record: AuditEntryRecord) {
        self.init(timestamp: record.timestamp, action: record.action, entityID: record.entityID, summary: record.summary, detail: record.detail)
        apply(record)
    }

    func apply(_ record: AuditEntryRecord) {
        id = record.id
        timestamp = record.timestamp
        action = record.action
        entityID = record.entityID
        summary = record.summary
        detail = record.detail
    }
}
