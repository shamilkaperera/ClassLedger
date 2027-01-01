import XCTest
@testable import ClassLedger

final class CoreTests: XCTestCase {
    func testMonthTitle() {
        let date = Calendar.ledger.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23))!
        XCTAssertEqual(date.monthTitle, "December 2026")
        XCTAssertEqual(date.addingTimeInterval(7_200).monthTitle, "January 2027")
    }

    func testReceiptCodes() throws {
        var seen = Set<String>()
        for _ in 0..<5_000 {
            let code = try ReceiptCode.next()
            XCTAssertTrue(ReceiptCode.isValid(code))
            seen.insert(code)
        }
        XCTAssertEqual(seen.count, 5_000)
        XCTAssertEqual(ReceiptCode.alphabet.count, 32)
        XCTAssertFalse(ReceiptCode.isValid("ABCD0000"))
        XCTAssertEqual(ReceiptCode.display("ABCDEFGH"), "ABCD-EFGH")
    }

    func testStudentSearch() {
        func found(_ query: String) -> Bool {
            StudentSearch.matches(query: query, name: "Nimal Perera", code: "CL-0042", phone: "+94 77 123 4567")
        }
        for query in ["", "nimal", "PERERA nim", "cl-0042", "42", "0771234567", "077 123", "1234567"] { XCTAssertTrue(found(query), query) }
        for query in ["kamal", "43", "0719999999", "nimal silva"] { XCTAssertFalse(found(query), query) }
    }

    func testKeyDerivationMatchesPublishedVector() throws {
        let key = try KeyDerivation.key(secret: "password", salt: Data("salt".utf8), iterations: 4096)
        XCTAssertEqual(key.map { String(format: "%02x", $0) }.joined(),
                       "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a")
    }

    func testAnyChangedByteIsDetected() throws {
        let plain = Data("student records".utf8)
        let sealed = try BackupCipher.seal(plain, password: "long enough", iterations: 1_000)
        XCTAssertEqual(try BackupCipher.open(sealed, password: "long enough"), plain)
        XCTAssertThrowsError(try BackupCipher.open(sealed, password: "long enougH"))
        for index in sealed.indices where !(5...8).contains(index) {
            var damaged = sealed
            damaged[index] ^= 1
            XCTAssertThrowsError(try BackupCipher.open(damaged, password: "long enough"), "byte \(index)")
        }
        XCTAssertThrowsError(try BackupCipher.open(sealed.dropLast(), password: "long enough"))
        XCTAssertThrowsError(try BackupCipher.open(Data("hello".utf8), password: "long enough"))
        XCTAssertThrowsError(try BackupCipher.seal(plain, password: "short"))
    }
}

final class CredentialTests: XCTestCase {
    private final class MemoryStore: SecretStore {
        var items: [String: Data] = [:]
        func read(_ key: String) throws -> Data? { items[key] }
        func write(_ data: Data, for key: String) throws { items[key] = data }
        func delete(_ key: String) throws { items[key] = nil }
    }

    private var store = MemoryStore()
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private var uptime: TimeInterval = 1_000
    private var credentials: Credentials {
        Credentials(store: store, iterations: 1_000, now: { self.clock }, uptime: { self.uptime })
    }

    override func setUp() {
        store = MemoryStore()
        uptime = 1_000
    }

    func testPINRules() {
        for weak in ["111111", "123456", "654321"] {
            XCTAssertThrowsError(try Credentials.validate(pin: weak)) { XCTAssertEqual($0 as? CredentialError, .weakPIN) }
        }
        for invalid in ["12345", "1234567", "12a456", ""] {
            XCTAssertThrowsError(try Credentials.validate(pin: invalid)) { XCTAssertEqual($0 as? CredentialError, .invalidPIN) }
        }
        XCTAssertNoThrow(try Credentials.validate(pin: "493817"))
    }

    func testPINIsStoredOnlyAsAHash() throws {
        try credentials.setPIN("493817")
        XCTAssertEqual(try credentials.verify("493817"), .accepted)
        XCTAssertFalse(store.items.values.contains { String(decoding: $0, as: UTF8.self).contains("493817") })
    }

    func testRepeatedFailuresLockOut() throws {
        try credentials.setPIN("493817")
        for left in [4, 3, 2, 1] { XCTAssertEqual(try credentials.verify("000001"), .rejected(attemptsLeft: left)) }
        XCTAssertEqual(try credentials.verify("000001"), .lockedOut(30))
        XCTAssertEqual(try credentials.verify("493817"), .lockedOut(30), "Even the right PIN has to wait")

        clock += 86_400
        XCTAssertEqual(try credentials.verify("493817"), .lockedOut(30), "Changing the clock must not help")

        uptime += 31
        XCTAssertEqual(try credentials.verify("000001"), .lockedOut(60))
        uptime += 61
        XCTAssertEqual(try credentials.verify("493817"), .accepted)
        XCTAssertEqual(try credentials.verify("000001"), .rejected(attemptsLeft: 4), "Success resets the count")
    }

    func testLockoutSurvivesRestart() throws {
        try credentials.setPIN("493817")
        for _ in 0..<5 { _ = try credentials.verify("000001") }
        uptime = 5
        XCTAssertEqual(try credentials.lockoutRemaining(), 30)
        clock += 31
        XCTAssertEqual(try credentials.lockoutRemaining(), 0)
    }
}
