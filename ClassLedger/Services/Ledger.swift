import Foundation
import SwiftData

struct StudentDraft: Equatable {
    var fullName = ""
    var phone = ""
    var batchID: UUID?
    var placeID: UUID?
}

struct PlaceDraft: Identifiable, Equatable {
    /// The same ID as the saved place, if there is one.
    var id = UUID()
    var name = ""
}

/// Every change to the records goes through here. Each method checks everything first and saves
/// once; if the save fails, everything it did is rolled back together.
@MainActor
struct Ledger {
    let context: ModelContext
    var now: () -> Date = { Date() }
    var makeCode: () throws -> String = { try ReceiptCode.next() }

    init(_ context: ModelContext) { self.context = context }

    // MARK: Batches

    /// Creates a batch, or updates one together with its class places.
    func saveBatch(_ batch: Batch?, name: String, places: [PlaceDraft]) throws {
        let name = try Validation.name(name, field: "batch name")
        guard try !all(Batch.self).contains(where: { $0.id != batch?.id && $0.name.folded == name.folded }) else {
            throw LedgerError.duplicateBatch
        }
        let drafts = places.map { PlaceDraft(id: $0.id, name: $0.name.trimmed) }.filter { !$0.name.isEmpty }
        guard !drafts.isEmpty else { throw LedgerError.noPlaces }
        guard Set(drafts.map(\.name.folded)).count == drafts.count else { throw LedgerError.duplicatePlace }

        let existing = try all(ClassPlace.self).filter { $0.batchID == batch?.id }
        let removed = existing.filter { place in !drafts.contains { $0.id == place.id } }
        let students = try all(Student.self)
        for place in removed where students.contains(where: { $0.placeID == place.id }) {
            throw LedgerError.placeHasStudents(place.name)
        }

        let target = batch ?? Batch(name: name, createdAt: now())
        if batch == nil { context.insert(target) }
        target.name = name
        removed.forEach(context.delete)
        for draft in drafts {
            if let place = existing.first(where: { $0.id == draft.id }) {
                place.name = draft.name
            } else {
                context.insert(ClassPlace(id: draft.id, batchID: target.id, name: draft.name, createdAt: now()))
            }
        }
        try save()
    }

    func deleteBatch(_ batch: Batch) throws {
        let count = try all(Student.self).filter { $0.batchID == batch.id }.count
        guard count == 0 else { throw LedgerError.batchHasStudents(count) }
        try all(ClassPlace.self).filter { $0.batchID == batch.id }.forEach(context.delete)
        context.delete(batch)
        try save()
    }

    // MARK: Students

    /// Registers a student, or updates one. Moving is simply choosing another batch or place.
    func saveStudent(_ student: Student?, _ draft: StudentDraft) throws {
        let name = try Validation.name(draft.fullName, field: "student name")
        let phone = try Validation.phone(draft.phone)
        guard let batchID = draft.batchID, let placeID = draft.placeID,
              try all(ClassPlace.self).contains(where: { $0.id == placeID && $0.batchID == batchID }) else {
            throw LedgerError.chooseClass
        }
        if let student {
            student.fullName = name
            student.phone = phone
            student.batchID = batchID
            student.placeID = placeID
        } else {
            // Receipts are included so a deleted student's ID is not given to someone else.
            let used = try all(Student.self).map(\.number) + all(Payment.self).map(\.studentNumber)
            context.insert(Student(number: (used.max() ?? 0) + 1, fullName: name, phone: phone,
                                   batchID: batchID, placeID: placeID, createdAt: now()))
        }
        try save()
    }

    /// The student's receipts are kept.
    func deleteStudent(_ student: Student) throws {
        context.delete(student)
        try save()
    }

    // MARK: Payments

    @discardableResult
    func markPaid(_ student: Student, in period: PayPeriod) throws -> Payment {
        let payments = try all(Payment.self)
        guard !payments.contains(where: {
            $0.studentID == student.id && $0.periodID == period.id && $0.undoneAt == nil
        }) else { throw LedgerError.alreadyPaid }

        // Undone payments count too: a code is never used twice.
        let used = Set(payments.map(\.code))
        var code = try makeCode()
        var tries = 1
        while used.contains(code) {
            guard tries < 50 else { throw LedgerError.randomUnavailable }
            code = try makeCode()
            tries += 1
        }

        let batch = try all(Batch.self).first { $0.id == student.batchID }?.name ?? ""
        let place = try all(ClassPlace.self).first { $0.id == student.placeID }?.name ?? ""
        let payment = Payment(code: code, studentID: student.id, studentNumber: student.number,
                              studentName: student.fullName, classText: "\(batch), \(place)",
                              periodID: period.id, periodName: period.name, paidAt: now())
        context.insert(payment)
        try save()
        return payment
    }

    func undo(_ payment: Payment) throws {
        guard payment.undoneAt == nil else { throw LedgerError.notPaid }
        payment.undoneAt = now()
        try save()
    }

    // MARK: Periods

    /// The app always has a period. The first is named after the current month.
    func ensurePeriod() throws {
        guard try all(PayPeriod.self).isEmpty else { return }
        context.insert(PayPeriod(name: now().monthTitle, startedAt: now()))
        try save()
    }

    /// This month, or the next month that has not been used yet.
    func suggestedPeriodName() throws -> String {
        let used = Set(try all(PayPeriod.self).map(\.name.folded))
        for offset in 0..<120 {
            let date = Calendar.ledger.date(byAdding: .month, value: offset, to: now()) ?? now()
            if !used.contains(date.monthTitle.folded) { return date.monthTitle }
        }
        return ""
    }

    func startPeriod(named name: String) throws {
        let name = try Validation.name(name, field: "period name")
        guard try !all(PayPeriod.self).contains(where: { $0.name.folded == name.folded }) else {
            throw LedgerError.duplicatePeriod
        }
        context.insert(PayPeriod(name: name, startedAt: now()))
        try save()
    }

    /// For a period started by mistake. Only possible while nothing has been recorded in it.
    func removePeriod(_ period: PayPeriod) throws {
        let isOnly = try all(PayPeriod.self).count < 2
        guard !isOnly, try !all(Payment.self).contains(where: { $0.periodID == period.id }) else {
            throw LedgerError.periodInUse
        }
        context.delete(period)
        try save()
    }

    // MARK: Shared

    func all<T: PersistentModel>(_ type: T.Type) throws -> [T] {
        do { return try context.fetch(FetchDescriptor<T>()) } catch { throw LedgerError.readFailed }
    }

    func save() throws {
        do {
            try context.save()
        } catch {
            context.rollback()
            throw LedgerError.saveFailed
        }
    }
}
