import Foundation
import SwiftData

enum AuditAction: String, CaseIterable {
    case batchCreated = "Batch created"
    case batchEdited = "Batch edited"
    case batchArchived = "Batch archived"
    case batchRestored = "Batch restored"
    case placeAdded = "Place added"
    case placeEdited = "Place edited"
    case placeArchived = "Place archived"
    case placeRestored = "Place restored"
    case studentRegistered = "Student registered"
    case studentEdited = "Student edited"
    case studentTransferred = "Student transferred"
    case studentArchived = "Student archived"
    case studentRestored = "Student restored"
    case paymentRecorded = "Payment recorded"
    case paymentReversed = "Payment reversed"
    case backupCreated = "Backup created"
    case backupRestored = "Backup restored"
    case reportExported = "Report exported"
    case securityChanged = "Security changed"
}

struct StudentDraft: Equatable {
    var fullName = ""
    var phone = ""
    var guardianName = ""
    var guardianPhone = ""
    var school = ""
    var notes = ""
    var joinedAt = Date()
    var batchID: UUID?
    var placeID: UUID?

    init() {}

    init(_ student: Student) {
        fullName = student.fullName
        phone = student.phone
        guardianName = student.guardianName
        guardianPhone = student.guardianPhone
        school = student.school
        notes = student.notes
        joinedAt = student.joinedAt
        batchID = student.batchID
        placeID = student.placeID
    }
}

/// Every change to the records goes through here. Each public method validates, writes an audit
/// entry, and saves once; if the save fails, everything it did is rolled back together.
@MainActor
struct Ledger {
    let context: ModelContext
    var now: () -> Date = { Date() }
    var makeReference: () throws -> String = { try ReferenceGenerator.next() }

    init(_ context: ModelContext) {
        self.context = context
    }

    // MARK: Batches and places

    @discardableResult
    func createBatch(name: String, academicYear: String, notes: String, feeMinor: Int = 0,
                     places: [String]) throws -> Batch {
        let name = try Validation.name(name, field: "batch name")
        let year = try Validation.name(academicYear, field: "academic year")
        try ensureBatchIsUnique(name: name, year: year, excluding: nil)

        var placeNames: [String] = []
        for place in places.map(\.trimmed) where !place.isEmpty {
            guard !placeNames.contains(where: { $0.folded == place.folded }) else { throw LedgerError.duplicatePlace }
            placeNames.append(place)
        }

        let batch = Batch(name: name, academicYear: year, feeMinor: feeMinor, notes: notes.trimmed, createdAt: now())
        context.insert(batch)
        for place in placeNames {
            context.insert(ClassPlace(batchID: batch.id, name: place, createdAt: now()))
        }
        audit(.batchCreated, batch.id, "\(name), \(year)",
              placeNames.isEmpty ? "" : "Places: " + placeNames.joined(separator: ", "))
        try save()
        return batch
    }

    func editBatch(_ batch: Batch, name: String, academicYear: String, notes: String, feeMinor: Int? = nil) throws {
        let name = try Validation.name(name, field: "batch name")
        let year = try Validation.name(academicYear, field: "academic year")
        if !batch.isArchived { try ensureBatchIsUnique(name: name, year: year, excluding: batch.id) }

        let changes = Self.changes([
            ("Name", batch.name, name), ("Academic year", batch.academicYear, year), ("Notes", batch.notes, notes.trimmed),
            ("Monthly fee", Self.feeText(batch.feeMinor), Self.feeText(feeMinor ?? batch.feeMinor))
        ])
        guard !changes.isEmpty else { return }
        batch.name = name
        batch.academicYear = year
        batch.notes = notes.trimmed
        if let feeMinor { batch.feeMinor = feeMinor }
        batch.updatedAt = now()
        audit(.batchEdited, batch.id, name, changes)
        try save()
    }

    func archiveBatch(_ batch: Batch, includingStudents: Bool) throws {
        guard !batch.isArchived else { return }
        if includingStudents {
            for student in try activeStudents(batchID: batch.id) { try markArchived(student) }
        }
        batch.isArchived = true
        batch.archivedAt = now()
        batch.updatedAt = now()
        audit(.batchArchived, batch.id, "\(batch.name), \(batch.academicYear)",
              includingStudents ? "Students in the batch were archived too" : "Students were kept active")
        try save()
    }

    func restoreBatch(_ batch: Batch) throws {
        guard batch.isArchived else { return }
        try ensureBatchIsUnique(name: batch.name, year: batch.academicYear, excluding: batch.id)
        batch.isArchived = false
        batch.archivedAt = nil
        batch.updatedAt = now()
        audit(.batchRestored, batch.id, "\(batch.name), \(batch.academicYear)")
        try save()
    }

    @discardableResult
    func addPlace(to batch: Batch, name: String, schedule: String) throws -> ClassPlace {
        guard !batch.isArchived else { throw LedgerError.batchArchived }
        let name = try Validation.name(name, field: "place name")
        try ensurePlaceIsUnique(name: name, batchID: batch.id, excluding: nil)
        let place = ClassPlace(batchID: batch.id, name: name, schedule: schedule.trimmed, createdAt: now())
        context.insert(place)
        audit(.placeAdded, place.id, "\(name) in \(batch.name)")
        try save()
        return place
    }

    func editPlace(_ place: ClassPlace, name: String, schedule: String) throws {
        let name = try Validation.name(name, field: "place name")
        try ensurePlaceIsUnique(name: name, batchID: place.batchID, excluding: place.id)
        let changes = Self.changes([("Name", place.name, name), ("Schedule", place.schedule, schedule.trimmed)])
        guard !changes.isEmpty else { return }
        place.name = name
        place.schedule = schedule.trimmed
        place.updatedAt = now()
        audit(.placeEdited, place.id, name, changes)
        try save()
    }

    func archivePlace(_ place: ClassPlace) throws {
        guard !place.isArchived else { return }
        let count = try activeStudents(batchID: place.batchID).filter { $0.placeID == place.id }.count
        guard count == 0 else { throw LedgerError.placeHasStudents(count) }
        place.isArchived = true
        place.updatedAt = now()
        audit(.placeArchived, place.id, place.name)
        try save()
    }

    func restorePlace(_ place: ClassPlace) throws {
        guard place.isArchived else { return }
        try ensurePlaceIsUnique(name: place.name, batchID: place.batchID, excluding: place.id)
        place.isArchived = false
        place.updatedAt = now()
        audit(.placeRestored, place.id, place.name)
        try save()
    }

    // MARK: Students

    @discardableResult
    func registerStudent(_ draft: StudentDraft) throws -> Student {
        let clean = try validated(draft)
        let (batch, place) = try destination(batchID: clean.batchID, placeID: clean.placeID)
        let student = Student(
            number: try nextStudentNumber(), fullName: clean.fullName, phone: clean.phone,
            guardianName: clean.guardianName, guardianPhone: clean.guardianPhone, school: clean.school,
            notes: clean.notes, batchID: batch?.id, placeID: place?.id, joinedAt: clean.joinedAt, createdAt: now()
        )
        context.insert(student)
        openEnrollment(student, batch: batch, place: place, from: clean.joinedAt, note: "Registered")
        audit(.studentRegistered, student.id, "\(student.code) \(student.fullName)")
        try save()
        return student
    }

    /// Edits personal details. Batch and place change only through `transfer`, which keeps history.
    func editStudent(_ student: Student, _ draft: StudentDraft) throws {
        let clean = try validated(draft)
        let changes = Self.changes([
            ("Name", student.fullName, clean.fullName), ("Phone", student.phone, clean.phone),
            ("Guardian", student.guardianName, clean.guardianName),
            ("Guardian phone", student.guardianPhone, clean.guardianPhone),
            ("School", student.school, clean.school), ("Notes", student.notes, clean.notes),
            ("Joined", student.joinedAt.isoDay, clean.joinedAt.isoDay)
        ])
        guard !changes.isEmpty else { return }

        if student.joinedAt.isoDay != clean.joinedAt.isoDay {
            let first = try enrollments(of: student.id).first
            if let first {
                if let end = first.endedAt, clean.joinedAt > end {
                    first.startedAt = end
                } else {
                    first.startedAt = clean.joinedAt
                }
            }
            student.joinedAt = clean.joinedAt
        }
        student.fullName = clean.fullName
        student.phone = clean.phone
        student.guardianName = clean.guardianName
        student.guardianPhone = clean.guardianPhone
        student.school = clean.school
        student.notes = clean.notes
        student.updatedAt = now()
        audit(.studentEdited, student.id, "\(student.code) \(student.fullName)", changes)
        try save()
    }

    /// Returns the number of students that actually moved.
    @discardableResult
    func transfer(_ students: [Student], toBatch batchID: UUID?, place placeID: UUID?, note: String) throws -> Int {
        let (batch, place) = try destination(batchID: batchID, placeID: placeID)
        let moving = students.filter { $0.batchID != batch?.id || $0.placeID != place?.id }
        guard !moving.isEmpty else { throw LedgerError.nothingToTransfer }
        guard !moving.contains(where: \.isArchived) else { throw LedgerError.studentArchived }

        for student in moving {
            let origin = try className(batchID: student.batchID, placeID: student.placeID)
            // A student who has not started yet begins directly in the new class.
            let start = max(now(), student.joinedAt)
            try closeEnrollments(student, at: start)
            student.batchID = batch?.id
            student.placeID = place?.id
            student.updatedAt = now()
            openEnrollment(student, batch: batch, place: place, from: start, note: note.trimmed)
            let target = try className(batchID: batch?.id, placeID: place?.id)
            audit(.studentTransferred, student.id, "\(student.code) \(student.fullName)",
                  "\(origin) → \(target)" + (note.trimmed.isEmpty ? "" : "\nNote: \(note.trimmed)"))
        }
        try save()
        return moving.count
    }

    func archiveStudent(_ student: Student) throws {
        guard !student.isArchived else { return }
        try markArchived(student)
        try save()
    }

    func restoreStudent(_ student: Student) throws {
        guard student.isArchived else { return }
        let batch = try student.batchID.flatMap { try find(Batch.self, $0) }.flatMap { $0.isArchived ? nil : $0 }
        let place = try batch == nil ? nil : student.placeID
            .flatMap { try find(ClassPlace.self, $0) }.flatMap { $0.isArchived ? nil : $0 }
        student.isArchived = false
        student.archivedAt = nil
        student.batchID = batch?.id
        student.placeID = place?.id
        student.updatedAt = now()
        openEnrollment(student, batch: batch, place: place, from: max(now(), student.joinedAt), note: "Restored")
        audit(.studentRestored, student.id, "\(student.code) \(student.fullName)")
        try save()
    }

    /// An existing student with the same name and phone, used to warn before registering twice.
    func similarStudent(to draft: StudentDraft) throws -> Student? {
        let name = draft.fullName.folded
        let phones = Set([draft.phone.digitsOnly, draft.guardianPhone.digitsOnly].filter { !$0.isEmpty })
        return try fetch(FetchDescriptor<Student>()).first { student in
            guard student.fullName.folded == name else { return false }
            let existing = Set([student.phone.digitsOnly, student.guardianPhone.digitsOnly].filter { !$0.isEmpty })
            return phones.isEmpty || existing.isEmpty || !phones.isDisjoint(with: existing)
        }
    }

    // MARK: Payments

    func activePayment(studentID: UUID, period: Period) throws -> Payment? {
        let key = period.key
        return try fetch(FetchDescriptor<Payment>(predicate: #Predicate {
            $0.studentID == studentID && $0.periodKey == key && !$0.isReversed
        })).first
    }

    @discardableResult
    func recordPayment(student: Student, period: Period, amountMinor: Int, currency: String,
                       paidAt: Date, note: String) throws -> Payment {
        guard amountMinor > 0, amountMinor <= Money.maximumMinor else { throw LedgerError.invalidAmount }
        guard Period(key: period.key) != nil else { throw LedgerError.invalidPeriod }
        guard paidAt <= now() else { throw LedgerError.futurePaymentDate }
        if let existing = try activePayment(studentID: student.id, period: period) {
            throw LedgerError.alreadyPaid(period: period.title, reference: existing.reference)
        }

        // The class is taken from the period being paid for, so late payments land in the right batch.
        let enrollment = try enrollment(of: student, for: period)
        let batch = try enrollment?.batchID.flatMap { try find(Batch.self, $0) }
        let place = try enrollment?.placeID.flatMap { try find(ClassPlace.self, $0) }
        let isOpen = enrollment?.endedAt == nil

        let payment = Payment(
            reference: try uniqueReference(), studentID: student.id, studentCode: student.code,
            studentName: student.fullName, periodKey: period.key, amountMinor: amountMinor, currencyCode: currency,
            paidAt: paidAt, recordedAt: now(), note: note.trimmed,
            batchID: enrollment?.batchID, batchName: (isOpen ? batch?.name : nil) ?? enrollment?.batchName ?? "",
            placeID: enrollment?.placeID, placeName: (isOpen ? place?.name : nil) ?? enrollment?.placeName ?? "",
            academicYear: (isOpen ? batch?.academicYear : nil) ?? enrollment?.academicYear ?? ""
        )
        context.insert(payment)
        audit(.paymentRecorded, payment.id, "\(payment.reference), \(student.code) \(student.fullName)",
              "\(payment.amountText) for \(period.title)")
        try save()
        return payment
    }

    /// Marks a month as fully paid, today, at the batch's monthly fee.
    @discardableResult
    func markPaid(_ student: Student, period: Period, currency: String) throws -> Payment {
        guard let batchID = try enrollment(of: student, for: period)?.batchID, let batch = try find(Batch.self, batchID) else {
            throw LedgerError.noClass(student.fullName)
        }
        guard batch.feeMinor > 0 else { throw LedgerError.noFee(batch.name) }
        return try recordPayment(student: student, period: period, amountMinor: batch.feeMinor, currency: currency,
                                 paidAt: now(), note: "")
    }

    /// Takes back a tick made by mistake. It is kept in the history as a reversal.
    func undoTick(_ payment: Payment) throws {
        try reversePayment(payment, reason: "Ticked by mistake")
    }

    func reversePayment(_ payment: Payment, reason: String) throws {
        guard !payment.isReversed else { throw LedgerError.alreadyReversed }
        let reason = reason.trimmed
        guard reason.count >= 5 else { throw LedgerError.reasonTooShort }
        payment.isReversed = true
        payment.reversedAt = now()
        payment.reversalReason = reason
        audit(.paymentReversed, payment.id, "\(payment.reference), \(payment.studentCode) \(payment.studentName)",
              "\(payment.amountText) for \(payment.periodTitle)\nReason: \(reason)")
        try save()
    }

    func hasPayments() throws -> Bool {
        try fetch(FetchDescriptor<Payment>()).isEmpty == false
    }

    // MARK: Audit

    func log(_ action: AuditAction, _ summary: String, detail: String = "") throws {
        audit(action, nil, summary, detail)
        try save()
    }

    // MARK: Shared lookups

    func enrollments(of studentID: UUID) throws -> [Enrollment] {
        try fetch(FetchDescriptor<Enrollment>(predicate: #Predicate { $0.studentID == studentID }))
            .sorted { $0.startedAt < $1.startedAt }
    }

    /// The student's class for a month. Months before the student had any batch count toward the first one joined.
    private func enrollment(of student: Student, for period: Period) throws -> Enrollment? {
        let history = try enrollments(of: student.id)
        let covering = history.last { $0.covers(period) }
        if let covering, covering.batchID != nil { return covering }
        return history.first { $0.batchID != nil && $0.startedAt >= (covering?.startedAt ?? .distantPast) }
            ?? history.last { $0.batchID != nil } ?? covering ?? history.last
    }

    func className(batchID: UUID?, placeID: UUID?) throws -> String {
        guard let batchID, let batch = try find(Batch.self, batchID) else { return "Unassigned" }
        guard let placeID, let place = try find(ClassPlace.self, placeID) else { return batch.name }
        return "\(batch.name), \(place.name)"
    }

    func save() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw LedgerError.saveFailed
        }
    }

    // MARK: Private

    private func fetch<T: PersistentModel>(_ descriptor: FetchDescriptor<T>) throws -> [T] {
        do { return try context.fetch(descriptor) } catch { throw LedgerError.readFailed }
    }

    private func find(_ type: Batch.Type, _ id: UUID) throws -> Batch? {
        try fetch(FetchDescriptor<Batch>(predicate: #Predicate { $0.id == id })).first
    }

    private func find(_ type: ClassPlace.Type, _ id: UUID) throws -> ClassPlace? {
        try fetch(FetchDescriptor<ClassPlace>(predicate: #Predicate { $0.id == id })).first
    }

    private func activeStudents(batchID: UUID) throws -> [Student] {
        try fetch(FetchDescriptor<Student>()).filter { $0.batchID == batchID && !$0.isArchived }
    }

    private func nextStudentNumber() throws -> Int {
        (try fetch(FetchDescriptor<Student>()).map(\.number).max() ?? 0) + 1
    }

    private func uniqueReference() throws -> String {
        for _ in 0..<50 {
            let candidate = try makeReference()
            // Reversed payments count too: a reference is never used twice.
            let clash = try fetch(FetchDescriptor<Payment>(predicate: #Predicate { $0.reference == candidate }))
            if clash.isEmpty { return candidate }
        }
        throw LedgerError.referenceUnavailable
    }

    private func validated(_ draft: StudentDraft) throws -> StudentDraft {
        var clean = draft
        clean.fullName = try Validation.name(draft.fullName, field: "student name")
        clean.phone = try Validation.phone(draft.phone)
        clean.guardianPhone = try Validation.phone(draft.guardianPhone)
        clean.guardianName = draft.guardianName.trimmed
        clean.school = draft.school.trimmed
        clean.notes = draft.notes.trimmed
        return clean
    }

    private func destination(batchID: UUID?, placeID: UUID?) throws -> (Batch?, ClassPlace?) {
        guard let batchID else { return (nil, nil) }
        guard let batch = try find(Batch.self, batchID) else { throw LedgerError.notFound("batch") }
        guard !batch.isArchived else { throw LedgerError.batchArchived }
        guard let placeID else { return (batch, nil) }
        guard let place = try find(ClassPlace.self, placeID), place.batchID == batch.id, !place.isArchived else {
            throw LedgerError.notFound("class place")
        }
        return (batch, place)
    }

    private func markArchived(_ student: Student) throws {
        try closeEnrollments(student, at: now())
        student.isArchived = true
        student.archivedAt = now()
        student.updatedAt = now()
        audit(.studentArchived, student.id, "\(student.code) \(student.fullName)")
    }

    private func openEnrollment(_ student: Student, batch: Batch?, place: ClassPlace?, from date: Date, note: String) {
        context.insert(Enrollment(
            studentID: student.id, batchID: batch?.id, placeID: place?.id, batchName: batch?.name ?? "",
            placeName: place?.name ?? "", academicYear: batch?.academicYear ?? "", startedAt: date, note: note
        ))
    }

    private func closeEnrollments(_ student: Student, at date: Date) throws {
        for enrollment in try enrollments(of: student.id) where enrollment.endedAt == nil {
            // Keep the names as they were on the last day, in case the batch was renamed meanwhile.
            if let id = enrollment.batchID, let batch = try find(Batch.self, id) {
                enrollment.batchName = batch.name
                enrollment.academicYear = batch.academicYear
            }
            if let id = enrollment.placeID, let place = try find(ClassPlace.self, id) {
                enrollment.placeName = place.name
            }
            enrollment.endedAt = max(date, enrollment.startedAt)
        }
    }

    private func ensureBatchIsUnique(name: String, year: String, excluding id: UUID?) throws {
        let clash = try fetch(FetchDescriptor<Batch>()).contains {
            $0.id != id && !$0.isArchived && $0.name.folded == name.folded && $0.academicYear.folded == year.folded
        }
        if clash { throw LedgerError.duplicateBatch }
    }

    private func ensurePlaceIsUnique(name: String, batchID: UUID, excluding id: UUID?) throws {
        let clash = try fetch(FetchDescriptor<ClassPlace>()).contains {
            $0.id != id && $0.batchID == batchID && !$0.isArchived && $0.name.folded == name.folded
        }
        if clash { throw LedgerError.duplicatePlace }
    }

    private func audit(_ action: AuditAction, _ id: UUID?, _ summary: String, _ detail: String = "") {
        context.insert(AuditEntry(timestamp: now(), action: action.rawValue, entityID: id, summary: summary, detail: detail))
    }

    private static func feeText(_ minor: Int) -> String { minor == 0 ? "" : Money.plain(minor, currency: AppSettings.storedCurrency) }

    private static func changes(_ fields: [(String, String, String)]) -> String {
        fields.filter { $0.1 != $0.2 }
            .map { "\($0.0): \($0.1.isEmpty ? "empty" : $0.1) → \($0.2.isEmpty ? "empty" : $0.2)" }
            .joined(separator: "\n")
    }
}
