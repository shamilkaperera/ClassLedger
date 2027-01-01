import SwiftData
import XCTest
@testable import ClassLedger

@MainActor
final class LedgerTests: XCTestCase {
    private var container: ModelContainer!
    private var ledger: Ledger!

    override func setUp() async throws {
        container = try makeContainer()
        ledger = Ledger(container.mainContext)
        ledger.now = { self.day(2027, 1, 10) }
        try ledger.ensurePeriod()
    }

    private func makeContainer() throws -> ModelContainer {
        try StoreLocation.makeContainer(ModelConfiguration(schema: StoreLocation.schema, isStoredInMemoryOnly: true))
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.ledger.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func assertThrows(_ expected: LedgerError, file: StaticString = #filePath, line: UInt = #line, _ work: () throws -> Void) {
        XCTAssertThrowsError(try work(), file: file, line: line) { XCTAssertEqual($0 as? LedgerError, expected, file: file, line: line) }
    }

    private func makeBatch(_ name: String = "2027 Theory", _ places: [String] = ["Panala", "Kuliyapitiya"]) throws -> (Batch, [ClassPlace]) {
        try ledger.saveBatch(nil, name: name, places: places.map { PlaceDraft(name: $0) })
        let batch = try ledger.all(Batch.self).first { $0.name == name }!
        return (batch, places.compactMap { place in (try? ledger.all(ClassPlace.self))?.first { $0.batchID == batch.id && $0.name == place } })
    }

    private func makeStudent(_ name: String, _ place: ClassPlace) throws -> Student {
        try ledger.saveStudent(nil, StudentDraft(fullName: name, batchID: place.batchID, placeID: place.id))
        return try ledger.all(Student.self).first { $0.fullName == name }!
    }

    private func period() throws -> PayPeriod { try ledger.all(PayPeriod.self).max { $0.startedAt < $1.startedAt }! }

    func testBatchWithPlaces() throws {
        let (batch, places) = try makeBatch()
        XCTAssertEqual(places.count, 2)
        assertThrows(.duplicateBatch) { try ledger.saveBatch(nil, name: " 2027 theory", places: [PlaceDraft(name: "A")]) }
        assertThrows(.noPlaces) { try ledger.saveBatch(nil, name: "New", places: [PlaceDraft(name: " ")]) }
        assertThrows(.duplicatePlace) { try ledger.saveBatch(nil, name: "New", places: [PlaceDraft(name: "A"), PlaceDraft(name: "a")]) }

        try ledger.saveBatch(batch, name: "2027 Revision", places: [
            PlaceDraft(id: places[0].id, name: "Panala Town"), PlaceDraft(name: "Narammala")
        ])
        XCTAssertEqual(batch.name, "2027 Revision")
        XCTAssertEqual(Set(try ledger.all(ClassPlace.self).map(\.name)), ["Panala Town", "Narammala"])
        XCTAssertEqual(try ledger.all(Batch.self).count, 1)
    }

    func testClassesWithStudentsCannotBeDeleted() throws {
        let (batch, places) = try makeBatch()
        let student = try makeStudent("Nimal", places[0])
        assertThrows(.batchHasStudents(1)) { try ledger.deleteBatch(batch) }
        assertThrows(.placeHasStudents("Panala")) {
            try ledger.saveBatch(batch, name: batch.name, places: [PlaceDraft(id: places[1].id, name: "Kuliyapitiya")])
        }
        try ledger.deleteStudent(student)
        try ledger.deleteBatch(batch)
        XCTAssertTrue(try ledger.all(Batch.self).isEmpty)
        XCTAssertTrue(try ledger.all(ClassPlace.self).isEmpty)
    }

    func testStudentRules() throws {
        let (batch, places) = try makeBatch()
        let (_, others) = try makeBatch("2028 Theory", ["Narammala"])
        assertThrows(.emptyName("student name")) { _ = try makeStudent("  ", places[0]) }
        assertThrows(.chooseClass) { try ledger.saveStudent(nil, StudentDraft(fullName: "A", batchID: batch.id)) }
        assertThrows(.chooseClass) { try ledger.saveStudent(nil, StudentDraft(fullName: "A", batchID: batch.id, placeID: others[0].id)) }
        assertThrows(.invalidPhone) {
            try ledger.saveStudent(nil, StudentDraft(fullName: "A", phone: "12x", batchID: batch.id, placeID: places[0].id))
        }
        let student = try makeStudent("Nimal", places[0])
        XCTAssertEqual(student.code, "CL-0001")
        XCTAssertEqual(try makeStudent("Kamal", places[0]).code, "CL-0002")
        try ledger.saveStudent(student, StudentDraft(fullName: "Nimal P", batchID: others[0].batchID, placeID: others[0].id))
        XCTAssertEqual(student.placeID, others[0].id)
        XCTAssertEqual(student.code, "CL-0001")
    }

    func testTickingOnceOnly() throws {
        let student = try makeStudent("Nimal", try makeBatch().1[0])
        let payment = try ledger.markPaid(student, in: period())
        XCTAssertTrue(ReceiptCode.isValid(payment.code))
        XCTAssertEqual(payment.paidAt, day(2027, 1, 10))
        XCTAssertEqual(payment.classText, "2027 Theory, Panala")
        assertThrows(.alreadyPaid) { try ledger.markPaid(student, in: period()) }
        XCTAssertEqual(try ledger.all(Payment.self).count, 1)
    }

    func testUndoKeepsTheRecordAndRetiresTheCode() throws {
        let student = try makeStudent("Nimal", try makeBatch().1[0])
        var codes = ["AAAABBBB", "AAAABBBB", "CCCCDDDD"]
        ledger.makeCode = { codes.removeFirst() }
        let first = try ledger.markPaid(student, in: period())
        try ledger.undo(first)
        assertThrows(.notPaid) { try ledger.undo(first) }
        XCTAssertEqual(try ledger.markPaid(student, in: period()).code, "CCCCDDDD")
        XCTAssertEqual(try ledger.all(Payment.self).count, 2)
    }

    func testNewPeriodResetsStatusAndKeepsHistory() throws {
        let student = try makeStudent("Nimal", try makeBatch().1[0])
        let january = try period()
        XCTAssertEqual(january.name, "January 2027")
        let paid = try ledger.markPaid(student, in: january)
        XCTAssertEqual(try ledger.suggestedPeriodName(), "February 2027")
        assertThrows(.duplicatePeriod) { try ledger.startPeriod(named: "january 2027") }

        ledger.now = { self.day(2027, 2, 1) }
        try ledger.startPeriod(named: "February 2027")
        let february = try period()
        XCTAssertNil(PaidStudents(period: february, payments: try ledger.all(Payment.self))[student.id])
        XCTAssertEqual(PaidStudents(period: january, payments: try ledger.all(Payment.self))[student.id]?.code, paid.code)

        try ledger.removePeriod(february)
        XCTAssertEqual(try period().name, "January 2027")
        assertThrows(.periodInUse) { try ledger.removePeriod(january) }
    }

    func testDeletingAStudentKeepsReceipts() throws {
        let places = try makeBatch().1
        let student = try makeStudent("Nimal", places[0])
        try ledger.markPaid(student, in: period())
        try ledger.deleteStudent(student)
        XCTAssertEqual(try ledger.all(Payment.self).first?.studentName, "Nimal")
        XCTAssertEqual(try makeStudent("Kamal", places[0]).number, 2, "The old ID must not pass to someone else")
    }

    func testBackupAndRestore() async throws {
        let places = try makeBatch().1
        let student = try makeStudent("Nimal", places[0])
        try ledger.undo(ledger.markPaid(student, in: period()))
        let payment = try ledger.markPaid(student, in: period())
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        var service = BackupService(container.mainContext)
        service.folder = folder
        let file = try await service.create(password: "correct horse")
        XCTAssertNil(try Data(contentsOf: file).range(of: Data("Nimal".utf8)), "Names must not be readable in the file")
        do {
            _ = try await service.open(file, password: "wrong horse")
            XCTFail("A wrong password must not open the backup")
        } catch { XCTAssertEqual(error as? BackupError, .cannotOpen) }

        // Into a new phone.
        let fresh = try makeContainer()
        let target = BackupService(fresh.mainContext)
        try Ledger(fresh.mainContext).ensurePeriod()
        try target.restore(try await target.open(file, password: "correct horse"))
        let restored = try target.snapshot()
        XCTAssertEqual(restored.students, [student.record])
        XCTAssertEqual(restored.periods.map(\.name), ["January 2027"])
        XCTAssertTrue(restored.payments.contains(payment.record))
        XCTAssertEqual(restored.payments.count, 2)

        // Over later changes: the backup wins completely.
        _ = try makeStudent("Later", places[1])
        try ledger.saveStudent(student, StudentDraft(fullName: "Changed", batchID: student.batchID, placeID: student.placeID))
        try service.restore(try await service.open(file, password: "correct horse"))
        XCTAssertEqual(try ledger.all(Student.self).map(\.fullName), ["Nimal"])
    }

    func testBrokenBackupIsRefusedWithoutChanges() throws {
        let student = try makeStudent("Nimal", try makeBatch().1[0])
        let payment = try ledger.markPaid(student, in: period())
        let service = BackupService(container.mainContext)
        var twice = try service.snapshot()
        var copy = payment.record
        copy.id = UUID()
        copy.code = "ABCDEFGH"
        twice.payments.append(copy)
        XCTAssertThrowsError(try service.restore(twice), "Paid twice in one period")
        var orphan = try service.snapshot()
        orphan.batches = []
        XCTAssertThrowsError(try service.restore(orphan))
        XCTAssertEqual(try ledger.all(Payment.self).count, 1)
    }
}
