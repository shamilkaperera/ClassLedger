import SwiftData
import XCTest
@testable import ClassLedger

@MainActor
final class LedgerTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext { container.mainContext }
    private var ledger: Ledger!

    override func setUp() async throws {
        container = try StoreLocation.makeContainer(ModelConfiguration(schema: StoreLocation.schema, isStoredInMemoryOnly: true))
        ledger = Ledger(container.mainContext)
    }

    private func all<T: PersistentModel>(_ type: T.Type) throws -> [T] { try context.fetch(FetchDescriptor<T>()) }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.ledger.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func makeBatch(_ name: String = "Physics", places: [String] = ["Kandy", "Galle"]) throws -> (Batch, [ClassPlace]) {
        let batch = try ledger.createBatch(name: name, academicYear: "2027", notes: "", places: places)
        let id = batch.id
        return (batch, try all(ClassPlace.self).filter { $0.batchID == id }.sorted { $0.name < $1.name })
    }

    private func makeStudent(_ name: String = "Nimal Perera", batch: Batch? = nil, place: ClassPlace? = nil,
                             joined: Date? = nil, phone: String = "") throws -> Student {
        var draft = StudentDraft()
        draft.fullName = name
        draft.phone = phone
        draft.batchID = batch?.id
        draft.placeID = place?.id
        draft.joinedAt = joined ?? day(2026, 1, 5)
        return try ledger.registerStudent(draft)
    }

    @discardableResult
    private func pay(_ student: Student, _ key: Int, _ amount: Int = 250_000, on date: Date? = nil) throws -> Payment {
        try ledger.recordPayment(student: student, period: Period(key: key)!, amountMinor: amount, currency: "LKR",
                                 paidAt: date ?? day(2026, 6, 1), note: "")
    }

    private func report(_ key: Int) throws -> PeriodReport {
        PeriodReport(period: Period(key: key)!, students: try all(Student.self), enrollments: try all(Enrollment.self),
                     payments: try all(Payment.self), batches: try all(Batch.self), places: try all(ClassPlace.self))
    }

    private func assertThrows(_ expected: LedgerError, file: StaticString = #filePath, line: UInt = #line, _ work: () throws -> Void) {
        XCTAssertThrowsError(try work(), file: file, line: line) { XCTAssertEqual($0 as? LedgerError, expected, file: file, line: line) }
    }

    // MARK: Batches

    func testBatchRules() throws {
        let (batch, places) = try makeBatch()
        XCTAssertEqual(places.map(\.name), ["Galle", "Kandy"])
        assertThrows(.duplicateBatch) { try ledger.createBatch(name: " physics ", academicYear: "2027", notes: "", places: []) }
        assertThrows(.duplicatePlace) { try ledger.addPlace(to: batch, name: "KANDY", schedule: "") }
        assertThrows(.emptyName("batch name")) { try ledger.createBatch(name: "  ", academicYear: "2027", notes: "", places: []) }
        _ = try ledger.createBatch(name: "Physics", academicYear: "2028", notes: "", places: [])
        XCTAssertEqual(try all(Batch.self).count, 2)
    }

    func testPlaceWithStudentsCannotBeArchived() throws {
        let (batch, places) = try makeBatch()
        let student = try makeStudent(batch: batch, place: places[0])
        assertThrows(.placeHasStudents(1)) { try ledger.archivePlace(places[0]) }
        try ledger.transfer([student], toBatch: batch.id, place: places[1].id, note: "")
        try ledger.archivePlace(places[0])
        XCTAssertTrue(places[0].isArchived)
    }

    func testArchivingBatchWithStudents() throws {
        let (batch, places) = try makeBatch()
        let student = try makeStudent(batch: batch, place: places[0])
        try ledger.archiveBatch(batch, includingStudents: true)
        XCTAssertTrue(student.isArchived)
        try ledger.restoreStudent(student)
        XCTAssertNil(student.batchID, "A restored student must not land in an archived batch")
        assertThrows(.batchArchived) { try ledger.transfer([student], toBatch: batch.id, place: nil, note: "") }
    }

    // MARK: Students

    func testStudentIDsAreNeverReused() throws {
        let first = try makeStudent("A")
        let second = try makeStudent("B")
        XCTAssertEqual([first.code, second.code], ["CL-0001", "CL-0002"])
        try ledger.archiveStudent(second)
        XCTAssertEqual(try makeStudent("C").code, "CL-0003")
    }

    func testRejectsBadStudentDetails() throws {
        assertThrows(.emptyName("student name")) { _ = try makeStudent("  ") }
        assertThrows(.invalidPhone) { _ = try makeStudent("A", phone: "12ab") }
        XCTAssertTrue(try all(Student.self).isEmpty)
    }

    func testSimilarStudentWarning() throws {
        _ = try makeStudent("Nimal Perera", phone: "077 123 4567")
        var draft = StudentDraft()
        draft.fullName = "nimal perera"
        draft.phone = "0771234567"
        XCTAssertNotNil(try ledger.similarStudent(to: draft))
        draft.phone = "0719999999"
        XCTAssertNil(try ledger.similarStudent(to: draft))
    }

    func testTransferKeepsHistory() throws {
        let (physics, physicsPlaces) = try makeBatch()
        let (maths, mathsPlaces) = try makeBatch("Maths", places: ["Matara"])
        let student = try makeStudent(batch: physics, place: physicsPlaces[0])
        ledger.now = { self.day(2026, 3, 10) }
        try pay(student, 202602, on: day(2026, 2, 3))
        XCTAssertEqual(try ledger.transfer([student], toBatch: maths.id, place: mathsPlaces[0].id, note: "Moved"), 1)
        try ledger.editBatch(physics, name: "Physics Renamed", academicYear: "2027", notes: "")

        let history = try ledger.enrollments(of: student.id)
        XCTAssertEqual(history.map(\.batchName), ["Physics", "Maths"])
        XCTAssertNotNil(history[0].endedAt)
        XCTAssertNil(history[1].endedAt)
        XCTAssertEqual(try report(202601).unpaid.first?.batchID, physics.id)
        XCTAssertEqual(try report(202602).paid.first?.batchID, physics.id)
        XCTAssertEqual(try report(202603).unpaid.first?.batchID, maths.id)

        // A late payment for January belongs to the class the student was in then.
        let late = try pay(student, 202601, on: day(2026, 3, 9))
        XCTAssertEqual(late.batchName, "Physics")
        XCTAssertEqual(late.batchID, physics.id)
        assertThrows(.nothingToTransfer) { try ledger.transfer([student], toBatch: maths.id, place: mathsPlaces[0].id, note: "") }
    }

    func testArchivingKeepsPaymentsAndPastMonths() throws {
        let student = try makeStudent()
        ledger.now = { self.day(2026, 4, 15) }
        try pay(student, 202601, on: day(2026, 1, 20))
        try ledger.archiveStudent(student)
        XCTAssertEqual(try all(Payment.self).count, 1)
        XCTAssertEqual(try report(202601).paid.count, 1)
        XCTAssertEqual(try report(202602).unpaid.count, 1, "February was owed before archiving")
        XCTAssertEqual(try report(202604).rows.count, 0)
        ledger.now = { self.day(2026, 6, 15) }
        try ledger.restoreStudent(student)
        XCTAssertEqual(try report(202605).rows.count, 0, "Nothing is owed for months spent archived")
        XCTAssertEqual(try report(202606).unpaid.count, 1)
    }

    func testJoinDateControlsFirstPeriod() throws {
        let student = try makeStudent(joined: day(2026, 3, 31))
        XCTAssertTrue(try report(202602).rows.isEmpty)
        XCTAssertEqual(try report(202603).unpaid.count, 1)
        var draft = StudentDraft(student)
        draft.joinedAt = day(2026, 2, 1)
        try ledger.editStudent(student, draft)
        XCTAssertEqual(try report(202602).unpaid.count, 1)
    }

    // MARK: Payments

    func testDuplicatePaymentIsRejected() throws {
        let student = try makeStudent()
        let payment = try pay(student, 202601)
        assertThrows(.alreadyPaid(period: "January 2026", reference: payment.reference)) { try pay(student, 202601) }
        try pay(student, 202602)
        try pay(makeStudent("Other"), 202601)
        XCTAssertEqual(try all(Payment.self).count, 3)
    }

    func testReversalKeepsRecordAndFreesPeriod() throws {
        let student = try makeStudent()
        let payment = try pay(student, 202601)
        assertThrows(.reasonTooShort) { try ledger.reversePayment(payment, reason: " no ") }
        try ledger.reversePayment(payment, reason: "Wrong student")
        assertThrows(.alreadyReversed) { try ledger.reversePayment(payment, reason: "Wrong student") }
        XCTAssertEqual(try report(202601).feesMinor, 0)
        try pay(student, 202601, 300_000)
        XCTAssertEqual(try all(Payment.self).count, 2)
        XCTAssertEqual(try report(202601).feesMinor, 300_000)
    }

    func testReferenceCollisionsAreRetried() throws {
        let student = try makeStudent()
        var queue = ["AAAABBBB", "AAAABBBB", "AAAABBBB", "CCCCDDDD"]
        ledger.makeReference = { queue.removeFirst() }
        let first = try pay(student, 202601)
        try ledger.reversePayment(first, reason: "Testing reuse")
        XCTAssertEqual(try pay(student, 202601).reference, "CCCCDDDD", "A reversed payment's reference is never reused")
        ledger.makeReference = { "AAAABBBB" }
        assertThrows(.referenceUnavailable) { try pay(student, 202602) }
        XCTAssertEqual(try all(Payment.self).count, 2)
    }

    func testTickingUsesTheBatchFee() throws {
        let student = try makeStudent()
        let january = Period(key: 202601)!
        assertThrows(.noClass("Nimal Perera")) { try ledger.markPaid(student, period: january, currency: "LKR") }
        let (batch, places) = try makeBatch()
        try ledger.transfer([student], toBatch: batch.id, place: places[0].id, note: "")
        assertThrows(.noFee("Physics")) { try ledger.markPaid(student, period: january, currency: "LKR") }

        try ledger.editBatch(batch, name: "Physics", academicYear: "2027", notes: "", feeMinor: 250_000)
        let other = try makeStudent("Kamal", batch: batch, place: places[0])
        let payment = try ledger.markPaid(other, period: january, currency: "LKR")
        XCTAssertEqual(payment.amountMinor, 250_000)
        assertThrows(.alreadyPaid(period: "January 2026", reference: payment.reference)) {
            try ledger.markPaid(other, period: january, currency: "LKR")
        }
        try ledger.undoTick(payment)
        XCTAssertEqual(try report(202601).paid.count, 0)
        try ledger.editBatch(batch, name: "Physics", academicYear: "2027", notes: "", feeMinor: 300_000)
        XCTAssertEqual(try ledger.markPaid(other, period: january, currency: "LKR").amountMinor, 300_000)
        XCTAssertEqual(payment.amountMinor, 250_000, "A new fee must not change old payments")
    }

    func testPaymentValidation() throws {
        let student = try makeStudent()
        assertThrows(.invalidAmount) { try pay(student, 202601, 0) }
        assertThrows(.futurePaymentDate) { try pay(student, 202601, on: Date().addingTimeInterval(86_400)) }
        XCTAssertTrue(try all(Payment.self).isEmpty)
    }

    func testReportTotals() throws {
        let (batch, places) = try makeBatch()
        let a = try makeStudent("A", batch: batch, place: places[0])
        let b = try makeStudent("B", batch: batch, place: places[1])
        _ = try makeStudent("C", batch: batch, place: places[1])
        try pay(a, 202601, 200_000, on: day(2026, 1, 9))
        try pay(b, 202601, 150_050, on: day(2026, 2, 2))
        let january = try report(202601)
        XCTAssertEqual(january.feesMinor, 350_050)
        XCTAssertEqual(january.receivedMinor, 200_000)
        XCTAssertEqual(try report(202602).receivedMinor, 150_050)
        XCTAssertEqual(january.batches.count, 1)
        XCTAssertEqual(january.batches[0].collectedMinor, 350_050)
        XCTAssertEqual(january.batches[0].places.map(\.unpaid), [0, 1])
        let csv = String(decoding: ReportCSV.batches(january, currency: "LKR"), as: UTF8.self)
        XCTAssertTrue(csv.contains("2026-01,Physics,2027,Kandy,2,1,1,1500.50,LKR"))
    }

    func testEveryChangeIsAudited() throws {
        let (batch, places) = try makeBatch()
        let student = try makeStudent(batch: batch, place: places[0])
        try ledger.reversePayment(pay(student, 202601), reason: "Entered twice")
        try ledger.archiveStudent(student)
        let actions = Set(try all(AuditEntry.self).map(\.action))
        for action in [AuditAction.batchCreated, .studentRegistered, .paymentRecorded, .paymentReversed, .studentArchived] {
            XCTAssertTrue(actions.contains(action.rawValue), action.rawValue)
        }
    }

    // MARK: Backup

    func testBackupRestoresIntoAnEmptyApp() async throws {
        let (batch, places) = try makeBatch()
        let student = try makeStudent(batch: batch, place: places[0])
        let payment = try pay(student, 202601)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }

        var service = BackupService(context)
        service.folder = folder
        let before = try service.snapshot(currency: "LKR")
        let file = try await service.create(password: "correct horse", currency: "LKR")
        XCTAssertEqual(service.list().count, 1)
        XCTAssertNil(try Data(contentsOf: file.url).range(of: Data("Nimal".utf8)), "Names must not be readable in the file")

        do {
            _ = try await service.open(file.url, password: "wrong horse")
            XCTFail("A wrong password must not open the backup")
        } catch { XCTAssertEqual(error as? BackupError, .cannotOpen) }

        let empty = try StoreLocation.makeContainer(ModelConfiguration(schema: StoreLocation.schema, isStoredInMemoryOnly: true))
        let target = BackupService(empty.mainContext)
        let payload = try await target.open(file.url, password: "correct horse")
        try target.apply(try target.plan(payload, currency: "LKR", choice: .keepExisting), from: payload)
        let after = try target.snapshot(currency: "LKR")
        XCTAssertEqual(Set(after.students.map(\.id)), Set(before.students.map(\.id)))
        XCTAssertEqual(after.payments, before.payments)
        XCTAssertEqual(after.payments.first?.reference, payment.reference)
        XCTAssertEqual(after.enrollments, before.enrollments)

        let again = try target.plan(payload, currency: "LKR", choice: .useBackup)
        XCTAssertEqual(again.changeCount, 0, "Restoring twice must change nothing")
        XCTAssertEqual(again.conflictCount, 0)
    }

    func testRestoreNeverOverwritesUnlessChosen() throws {
        let student = try makeStudent("Original")
        let service = BackupService(context)
        let backup = try service.snapshot(currency: "LKR")
        var draft = StudentDraft(student)
        draft.fullName = "Edited later"
        try ledger.editStudent(student, draft)

        let keep = try service.plan(backup, currency: "LKR", choice: .keepExisting)
        XCTAssertEqual(keep.conflictCount, 1)
        try service.apply(keep, from: backup)
        XCTAssertEqual(student.fullName, "Edited later")
        try service.apply(try service.plan(backup, currency: "LKR", choice: .useBackup), from: backup)
        XCTAssertEqual(student.fullName, "Original")
    }

    func testRestoreDoesNotUndoReversalOrDuplicateAPeriod() throws {
        let student = try makeStudent()
        let payment = try pay(student, 202601)
        let service = BackupService(context)
        let backup = try service.snapshot(currency: "LKR")
        try ledger.reversePayment(payment, reason: "Wrong amount")
        try pay(student, 202601, 999_00)
        let plan = try service.plan(backup, currency: "LKR", choice: .useBackup)
        XCTAssertEqual(plan.skippedPayments.count, 1)
        try service.apply(plan, from: backup)
        XCTAssertTrue(payment.isReversed)
        XCTAssertEqual(try all(Payment.self).filter { !$0.isReversed }.count, 1)
    }

    func testRestoreRenumbersClashingStudentIDs() throws {
        let here = try makeStudent("Here")
        let other = try StoreLocation.makeContainer(ModelConfiguration(schema: StoreLocation.schema, isStoredInMemoryOnly: true))
        let otherLedger = Ledger(other.mainContext)
        var draft = StudentDraft()
        draft.fullName = "There"
        draft.joinedAt = day(2026, 1, 1)
        let there = try otherLedger.registerStudent(draft)
        try otherLedger.recordPayment(student: there, period: Period(key: 202601)!, amountMinor: 100, currency: "LKR",
                                      paidAt: day(2026, 1, 2), note: "")
        let backup = try BackupService(other.mainContext).snapshot(currency: "LKR")
        let service = BackupService(context)
        let plan = try service.plan(backup, currency: "LKR", choice: .keepExisting)
        XCTAssertEqual(plan.renumbered.first?.new, "CL-0002")
        try service.apply(plan, from: backup)
        XCTAssertEqual(here.number, 1)
        XCTAssertEqual(Set(try all(Student.self).map(\.number)), [1, 2])
        XCTAssertEqual(try all(Payment.self).first?.studentCode, "CL-0002")
        XCTAssertNoThrow(try service.snapshot(currency: "LKR").validate())
    }

    func testRestoreLeavesOneOpenEnrollment() throws {
        let (batch, places) = try makeBatch()
        let student = try makeStudent(batch: batch, place: places[0])
        let service = BackupService(context)
        let backup = try service.snapshot(currency: "LKR")
        try ledger.transfer([student], toBatch: batch.id, place: places[1].id, note: "")
        try service.apply(try service.plan(backup, currency: "LKR", choice: .useBackup), from: backup)
        XCTAssertEqual(student.placeID, places[0].id)
        let open = try ledger.enrollments(of: student.id).filter { $0.endedAt == nil }
        XCTAssertEqual(open.map(\.placeID), [places[0].id])
    }

    func testBrokenBackupContentsAreRejected() throws {
        let student = try makeStudent()
        try pay(student, 202601)
        var payload = try BackupService(context).snapshot(currency: "LKR")
        XCTAssertNoThrow(try payload.validate())
        payload.students = []
        XCTAssertThrowsError(try payload.validate())
    }
}
