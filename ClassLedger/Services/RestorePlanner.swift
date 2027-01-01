import Foundation

struct BackupPayload: Codable, Equatable, Sendable {
    static let currentSchema = 1

    var schema = BackupPayload.currentSchema
    var createdAt: Date
    var currencyCode: String
    var batches: [BatchRecord]
    var places: [ClassPlaceRecord]
    var students: [StudentRecord]
    var enrollments: [EnrollmentRecord]
    var payments: [PaymentRecord]
    var audit: [AuditEntryRecord]

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(self)
    }

    static func decoded(_ data: Data) throws -> BackupPayload {
        struct Version: Decodable { let schema: Int }
        guard let version = try? JSONDecoder().decode(Version.self, from: data) else {
            throw BackupError.invalidContents("The contents could not be read.")
        }
        guard version.schema <= currentSchema else { throw BackupError.newerVersion }
        guard let payload = try? JSONDecoder().decode(BackupPayload.self, from: data) else {
            throw BackupError.invalidContents("The contents could not be read.")
        }
        try payload.validate()
        return payload
    }

    /// Checks that every record is well formed and every link points at something in the same file.
    func validate() throws {
        func check(_ condition: Bool, _ problem: String) throws {
            if !condition { throw BackupError.invalidContents(problem) }
        }
        func uniqueIDs<T: BackupRecord>(_ records: [T], _ name: String) throws -> Set<UUID> {
            let ids = Set(records.map(\.id))
            try check(ids.count == records.count, "It contains repeated \(name) records.")
            return ids
        }

        let batchIDs = try uniqueIDs(batches, "batch")
        let placeIDs = try uniqueIDs(places, "place")
        let studentIDs = try uniqueIDs(students, "student")
        _ = try uniqueIDs(enrollments, "enrollment")
        _ = try uniqueIDs(payments, "payment")
        _ = try uniqueIDs(audit, "audit")

        func known(_ id: UUID?, in ids: Set<UUID>) -> Bool { id.map(ids.contains) ?? true }

        try check(currencyCode.count == 3, "The currency is missing.")
        try check(batches.allSatisfy { $0.feeMinor >= 0 && $0.feeMinor <= Money.maximumMinor }, "A batch has an invalid fee.")
        try check(places.allSatisfy { batchIDs.contains($0.batchID) }, "A class place has no batch.")
        try check(Set(students.map(\.number)).count == students.count, "Two students share a student ID.")
        try check(students.allSatisfy { $0.number > 0 && !$0.fullName.trimmed.isEmpty }, "A student record is incomplete.")
        try check(students.allSatisfy { known($0.batchID, in: batchIDs) && known($0.placeID, in: placeIDs) },
                  "A student is linked to a missing class.")
        try check(enrollments.allSatisfy {
            studentIDs.contains($0.studentID) && known($0.batchID, in: batchIDs) && known($0.placeID, in: placeIDs)
        }, "An enrollment is linked to a missing record.")
        try check(payments.allSatisfy { studentIDs.contains($0.studentID) }, "A payment has no student.")
        try check(payments.allSatisfy {
            Period(key: $0.periodKey) != nil && $0.amountMinor > 0 && $0.amountMinor <= Money.maximumMinor
                && ReferenceGenerator.isValid($0.reference) && $0.currencyCode == currencyCode
        }, "A payment record is invalid.")
        try check(Set(payments.map(\.reference)).count == payments.count, "Two payments share a reference.")
        let active = payments.filter { !$0.isReversed }
        try check(Set(active.map(PaymentSlot.init)).count == active.count,
                  "A student has two active payments for the same period.")
    }
}

struct PaymentSlot: Hashable {
    let studentID: UUID
    let periodKey: Int

    init(_ payment: PaymentRecord) {
        studentID = payment.studentID
        periodKey = payment.periodKey
    }
}

/// Works out what a restore would do before anything is written.
struct RestorePlan {
    enum ConflictChoice: String, CaseIterable, Identifiable {
        case keepExisting
        case useBackup
        var id: String { rawValue }
    }

    struct Count: Equatable {
        var added = 0
        var unchanged = 0
        var conflicts = 0
    }

    private(set) var batches: [BatchRecord] = []
    private(set) var places: [ClassPlaceRecord] = []
    private(set) var students: [StudentRecord] = []
    private(set) var enrollments: [EnrollmentRecord] = []
    private(set) var payments: [PaymentRecord] = []
    private(set) var audit: [AuditEntryRecord] = []

    private(set) var batchCount = Count()
    private(set) var placeCount = Count()
    private(set) var studentCount = Count()
    private(set) var paymentCount = Count()
    /// Students given a new ID because theirs is already in use here: (name, old code, new code).
    private(set) var renumbered: [(name: String, old: String, new: String)] = []
    /// Backup payments left out because they would break a rule, such as a second payment for a month.
    private(set) var skippedPayments: [PaymentRecord] = []

    /// Records that exist here in a different version from the backup.
    var conflictCount: Int {
        batchCount.conflicts + placeCount.conflicts + studentCount.conflicts + paymentCount.conflicts
    }

    /// Records to write. Empty when the backup holds nothing new.
    var changeCount: Int { batches.count + places.count + students.count + enrollments.count + payments.count }

    init(existing: BackupPayload, incoming: BackupPayload, choice: ConflictChoice) throws {
        if !existing.payments.isEmpty, existing.currencyCode != incoming.currencyCode {
            throw BackupError.currencyMismatch(backup: incoming.currencyCode, current: existing.currencyCode)
        }
        let replace = choice == .useBackup

        (batches, batchCount) = Self.merge(existing.batches, incoming.batches, replace: replace)
        (places, placeCount) = Self.merge(existing.places, incoming.places, replace: replace)
        planStudents(existing, incoming, replace: replace)
        planPayments(existing, incoming, replace: replace)
        planEnrollments(existing, incoming, replace: replace)
        audit = Self.merge(existing.audit, incoming.audit, replace: false).0
    }

    private static func merge<T: BackupRecord>(_ existing: [T], _ incoming: [T], replace: Bool) -> ([T], Count) {
        let current = Dictionary(existing.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var writes: [T] = []
        var count = Count()
        for record in incoming {
            switch current[record.id] {
            case nil:
                count.added += 1
                writes.append(record)
            case record:
                count.unchanged += 1
            default:
                count.conflicts += 1
                if replace { writes.append(record) }
            }
        }
        return (writes, count)
    }

    private mutating func planStudents(_ existing: BackupPayload, _ incoming: BackupPayload, replace: Bool) {
        let (writes, count) = Self.merge(existing.students, incoming.students, replace: replace)
        studentCount = count
        let current = Dictionary(existing.students.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var used = Set(existing.students.map(\.number))
        var next = max(used.max() ?? 0, incoming.students.map(\.number).max() ?? 0) + 1

        students = writes.map { record in
            var record = record
            if let here = current[record.id] {
                record.number = here.number
            } else if used.contains(record.number) {
                renumbered.append((record.fullName, StudentCode.text(record.number), StudentCode.text(next)))
                record.number = next
                next += 1
            }
            used.insert(record.number)
            return record
        }
    }

    private mutating func planPayments(_ existing: BackupPayload, _ incoming: BackupPayload, replace: Bool) {
        let newNumbers = Dictionary(students.map { ($0.id, $0.number) }, uniquingKeysWith: { first, _ in first })
        let addedStudents = Set(students.map(\.id)).subtracting(existing.students.map(\.id))
        let adjusted = incoming.payments.map { payment -> PaymentRecord in
            var payment = payment
            if addedStudents.contains(payment.studentID), let number = newNumbers[payment.studentID] {
                payment.studentCode = StudentCode.text(number)
            }
            return payment
        }
        let (writes, count) = Self.merge(existing.payments, adjusted, replace: replace)
        paymentCount = count

        var final = Dictionary(existing.payments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var slots = Dictionary(existing.payments.filter { !$0.isReversed }.map { (PaymentSlot($0), $0.id) },
                               uniquingKeysWith: { first, _ in first })
        var references = Dictionary(existing.payments.map { ($0.reference, $0.id) }, uniquingKeysWith: { first, _ in first })

        // Reversed payments first: they can free a month that an active payment then takes.
        for payment in writes.filter(\.isReversed) + writes.filter({ !$0.isReversed }) {
            let here = final[payment.id]
            let slot = PaymentSlot(payment)
            let referenceTaken = references[payment.reference].map { $0 != payment.id } ?? false
            let slotTaken = !payment.isReversed && (slots[slot].map { $0 != payment.id } ?? false)
            // A reversal made on this phone is never undone by an older backup.
            let undoesReversal = here?.isReversed == true && !payment.isReversed
            if referenceTaken || slotTaken || undoesReversal {
                skippedPayments.append(payment)
                continue
            }
            if let here {
                references[here.reference] = nil
                if slots[PaymentSlot(here)] == here.id { slots[PaymentSlot(here)] = nil }
            }
            final[payment.id] = payment
            references[payment.reference] = payment.id
            if !payment.isReversed { slots[slot] = payment.id }
            payments.append(payment)
        }
    }

    /// Each active student must end up with exactly one open enrollment, matching their class.
    private mutating func planEnrollments(_ existing: BackupPayload, _ incoming: BackupPayload, replace: Bool) {
        let (writes, _) = Self.merge(existing.enrollments, incoming.enrollments, replace: replace)
        let existingIDs = Set(existing.enrollments.map(\.id))
        var final = Dictionary(existing.enrollments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var changed = Set(writes.map(\.id))
        for record in writes { final[record.id] = record }

        let studentByID = Dictionary((existing.students + students).map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        let open = Dictionary(grouping: final.values.filter { $0.endedAt == nil }, by: \.studentID)
        for (studentID, records) in open {
            guard let student = studentByID[studentID] else { continue }
            if student.isArchived {
                for var record in records {
                    record.endedAt = max(student.archivedAt ?? record.startedAt, record.startedAt)
                    final[record.id] = record
                    changed.insert(record.id)
                }
            } else if records.count > 1 {
                let ranked = records.sorted { lhs, rhs in
                    func rank(_ record: EnrollmentRecord) -> (Int, Int, Date) {
                        (record.batchID == student.batchID && record.placeID == student.placeID ? 1 : 0,
                         existingIDs.contains(record.id) ? 1 : 0, record.startedAt)
                    }
                    return rank(lhs) > rank(rhs)
                }
                for var record in ranked.dropFirst() {
                    record.endedAt = max(ranked[0].startedAt, record.startedAt)
                    final[record.id] = record
                    changed.insert(record.id)
                }
            }
        }
        enrollments = changed.compactMap { final[$0] }
    }
}
