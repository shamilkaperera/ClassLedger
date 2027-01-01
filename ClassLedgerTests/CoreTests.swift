import XCTest
@testable import ClassLedger

final class CoreTests: XCTestCase {
    private let english = Locale(identifier: "en_LK")
    private let german = Locale(identifier: "de_DE")

    func testPeriodArithmetic() {
        XCTAssertNil(Period(key: 202613))
        XCTAssertNil(Period(key: 202600))
        let december = Period(key: 202612)!
        XCTAssertEqual(december.adding(1).key, 202701)
        XCTAssertEqual(december.adding(-12).key, 202512)
        XCTAssertEqual(Period(key: 202701)!.adding(-1).key, 202612)
        XCTAssertEqual(december.title, "December 2026")
        XCTAssertTrue(december.contains(december.start))
        XCTAssertFalse(december.contains(december.end))
        XCTAssertEqual(Period(containing: december.end.addingTimeInterval(-1)), december)
    }

    func testMoneyParsing() {
        func parse(_ text: String, _ currency: String = "LKR") -> Int? { Money.parse(text, currency: currency, locale: english) }
        XCTAssertEqual(parse("2500"), 250_000)
        XCTAssertEqual(parse("2,500.5"), 250_050)
        XCTAssertEqual(parse("1,00,000"), 10_000_000)
        XCTAssertEqual(parse(".50"), nil)
        XCTAssertEqual(parse("0.50"), 50)
        XCTAssertEqual(parse("2500", "JPY"), 2500)
        XCTAssertEqual(parse("1.234", "KWD"), 1234)
        for bad in ["", "0", "-5", "abc", "1.234", "1.2.3", "2,50", "1e5", "99999999999999999999"] { XCTAssertNil(parse(bad), bad) }
        XCTAssertEqual(Money.parse("2.500,50", currency: "EUR", locale: german), 250_050)
        XCTAssertNil(Money.parse("2.5", currency: "EUR", locale: german), "Ambiguous in German, so it must not become 25")
        XCTAssertEqual(Money.plain(250_005, currency: "LKR"), "2500.05")
    }

    func testReferences() throws {
        var seen = Set<String>()
        for _ in 0..<5_000 {
            let reference = try ReferenceGenerator.next()
            XCTAssertTrue(ReferenceGenerator.isValid(reference))
            seen.insert(reference)
        }
        XCTAssertEqual(seen.count, 5_000)
        XCTAssertEqual(ReferenceGenerator.alphabet.count, 32)
        XCTAssertFalse(ReferenceGenerator.isValid("ABCD0000"))
        XCTAssertEqual(ReferenceGenerator.display("ABCDEFGH"), "ABCD EFGH")
    }

    func testStudentSearch() {
        func found(_ query: String) -> Bool {
            StudentSearch.matches(query: query, name: "Nimal Perera", code: "CL-0042", phones: ["+94 77 123 4567"])
        }
        for query in ["", "nimal", "PERERA nim", "cl-0042", "42", "0771234567", "077 123", "1234567"] { XCTAssertTrue(found(query), query) }
        for query in ["kamal", "43", "0719999999", "nimal silva"] { XCTAssertFalse(found(query), query) }
    }

    func testCSVEscaping() {
        XCTAssertEqual(CSV.field("plain"), "plain")
        XCTAssertEqual(CSV.field("a,\"b\""), "\"a,\"\"b\"\"\"")
        XCTAssertEqual(CSV.field("=SUM(A1)"), "'=SUM(A1)")
        XCTAssertEqual(CSV.field("-2+3"), "'-2+3")
        XCTAssertEqual(CSV.field("+94 77 123 4567"), "+94 77 123 4567")
        XCTAssertEqual(CSV.field("line\r\nbreak"), "\"line\r\nbreak\"")
        XCTAssertEqual(Array(CSV.data(header: ["නම"], rows: []).prefix(3)), [0xEF, 0xBB, 0xBF])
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
        XCTAssertEqual(try credentials.verify("493817", kind: .pin), .accepted)
        XCTAssertFalse(store.items.values.contains { String(decoding: $0, as: UTF8.self).contains("493817") })
    }

    func testRepeatedFailuresLockOut() throws {
        try credentials.setPIN("493817")
        for left in [4, 3, 2, 1] { XCTAssertEqual(try credentials.verify("000001", kind: .pin), .rejected(attemptsLeft: left)) }
        XCTAssertEqual(try credentials.verify("000001", kind: .pin), .lockedOut(30))
        XCTAssertEqual(try credentials.verify("493817", kind: .pin), .lockedOut(30), "Even the right PIN has to wait")

        clock += 86_400
        XCTAssertEqual(try credentials.verify("493817", kind: .pin), .lockedOut(30), "Changing the clock must not help")

        uptime += 31
        XCTAssertEqual(try credentials.verify("000001", kind: .pin), .lockedOut(60))
        uptime += 61
        XCTAssertEqual(try credentials.verify("493817", kind: .pin), .accepted)
        XCTAssertEqual(try credentials.verify("000001", kind: .pin), .rejected(attemptsLeft: 4), "Success resets the count")
    }

    func testLockoutSurvivesRestart() throws {
        try credentials.setPIN("493817")
        for _ in 0..<5 { _ = try credentials.verify("000001", kind: .pin) }
        uptime = 5
        XCTAssertEqual(try credentials.lockoutRemaining(), 30)
        clock += 31
        XCTAssertEqual(try credentials.lockoutRemaining(), 0)
    }

    func testPasswordReplacesPIN() throws {
        try credentials.setPIN("493817")
        XCTAssertEqual(try credentials.activeKind(), .pin)
        XCTAssertThrowsError(try credentials.setPassword("short"))
        try credentials.setPassword("a longer password")
        XCTAssertEqual(try credentials.activeKind(), .password)
        XCTAssertEqual(try credentials.verify("a longer password", kind: .password), .accepted)
        try credentials.removePassword()
        XCTAssertEqual(try credentials.activeKind(), .pin)
    }
}
