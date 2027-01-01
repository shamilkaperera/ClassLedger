import XCTest

/// Uses the app the way a person would, from first launch to restoring a backup, and saves a
/// picture of each screen to /tmp/screens. Run it only on a fresh simulator.
final class WalkthroughTests: XCTestCase {
    private let app = XCUIApplication()
    private let folder = URL(fileURLWithPath: "/tmp/screens")
    private var count = 0

    override func setUp() {
        continueAfterFailure = false
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func record(_ issue: XCTIssue) {
        picture("FAILED")
        try? "\(issue.compactDescription)\n\n\(app.debugDescription)"
            .write(to: folder.appendingPathComponent("failure.txt"), atomically: true, encoding: .utf8)
        super.record(issue)
    }

    private func picture(_ name: String) {
        count += 1
        Thread.sleep(forTimeInterval: 0.8)
        let image = XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.6)
        try? image?.write(to: folder.appendingPathComponent(String(format: "%02d-%@.jpg", count, name)))
    }

    private func tap(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Missing \(element)", file: file, line: line)
        element.tap()
    }

    /// Touches the screen exactly where the words are, as a finger would.
    private func touch(_ text: String) {
        let element = app.staticTexts[text].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Missing \(text)")
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func button(_ name: String) -> XCUIElement { app.buttons[name].firstMatch }

    private func see(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let match = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
        XCTAssertTrue(match.waitForExistence(timeout: 15), "Not shown: \(text)", file: file, line: line)
    }

    private func type(_ text: String, into field: XCUIElement) {
        tap(field)
        field.typeText(text)
    }

    private func enterPIN(_ pin: String = "493817") {
        for digit in pin { tap(button(String(digit))) }
    }

    private func tab(_ name: String) { tap(app.tabBars.buttons[name].firstMatch) }

    func testWalkthrough() {
        app.launch()
        see("Welcome to ClassLedger")
        picture("setup")
        enterPIN("123456")
        see("too easy")
        enterPIN()
        see("same PIN again")
        enterPIN()
        see("Create your first batch")
        picture("first-open")

        tap(button("New batch"))
        type("2027 Theory", into: app.textFields["Batch name"])
        type("Panala", into: app.textFields["Place name"])
        tap(button("Add place"))
        type("Kuliyapitiya", into: app.textFields.matching(NSPredicate(format: "placeholderValue == 'Place name'")).element(boundBy: 1))
        picture("new-batch")
        tap(button("Save"))

        see("No students yet")
        for (name, place) in [("Nimal Perera", "Panala"), ("Kasuni Silva", "Panala"), ("Ruwan Fernando", "Kuliyapitiya")] {
            tap(button("Add student"))
            type(name, into: app.textFields["Full name"])
            tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Class place'")).firstMatch)
            tap(app.buttons[place].firstMatch)
            if name == "Nimal Perera" { picture("new-student") }
            tap(button("Save"))
            see("Mark \(name) as paid")
        }
        see("0 of 3 paid")
        picture("students")

        // One tap: paid, with a code to copy or share.
        tap(button("Mark Nimal Perera as paid"))
        see("Receipt code")
        picture("receipt")
        tap(button("Copy"))
        see("Copied")
        tap(button("Share"))
        Thread.sleep(forTimeInterval: 3)
        picture("share")
        let close = app.buttons.matching(NSPredicate(format: "label IN {'Close', 'header.closeButton'} OR identifier == 'header.closeButton'")).firstMatch
        if close.exists { close.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08)).tap() }
        tap(button("Done"))
        see("1 of 3 paid")

        // A wrong tick can be taken back.
        tap(button("Mark Kasuni Silva as paid"))
        tap(button("Marked by mistake? Undo"))
        tap(app.alerts.buttons["Mark as unpaid"])
        see("Mark Kasuni Silva as paid")
        see("1 of 3 paid")
        picture("students-one-paid")

        // Filter, search, details, move.
        touch("All batches")
        tap(app.buttons["2027 Theory"].firstMatch)
        touch("All places")
        tap(app.buttons["Kuliyapitiya"].firstMatch)
        see("0 of 1 paid")
        picture("filtered")
        tap(app.staticTexts["Ruwan Fernando"].firstMatch)
        see("CL-0003")
        tap(button("Edit"))
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Class place'")).firstMatch)
        tap(app.buttons["Panala"].firstMatch)
        tap(button("Save"))
        see("Panala")
        picture("student")
        tap(app.navigationBars.buttons["Students"].firstMatch)
        see("No students in this class")

        // A class place opens its own students.
        tab("Batches")
        see("3 students")
        picture("batches")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Panala'")).firstMatch)
        see("1 of 3 paid")

        // A new period makes everyone unpaid and keeps the old receipt.
        tab("Payments")
        see("Nimal Perera")
        picture("payments")
        tap(button("Start new period"))
        picture("start-period")
        tap(app.alerts.buttons["Start"])
        see("No payments yet")
        tab("Students")
        see("0 of 3 paid")
        picture("new-period")
        tap(app.staticTexts["Nimal Perera"].firstMatch)
        see("Receipts")
        XCTAssertFalse(app.staticTexts["No payments yet."].exists, "The earlier receipt must be kept")
        picture("student-history")
        tap(app.navigationBars.buttons["Students"].firstMatch)

        tab("Settings")
        picture("settings")
        tap(button("Create backup"))
        type("backup-pass-1", into: app.secureTextFields.element(boundBy: 0))
        type("backup-pass-1", into: app.secureTextFields.element(boundBy: 1))
        tap(button("Create"))
        see("Backup created and checked")
        picture("backup")
        tap(button("Done"))
        tap(button("Change PIN"))
        see("Enter your current PIN")
        enterPIN()
        see("New PIN")
        tap(button("Cancel"))

        // Leaving with a sheet open must hide everything, sheet included.
        tab("Students")
        tap(button("Add student"))
        type("Half typed", into: app.textFields["Full name"])
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 2)
        app.activate()
        see("Enter your PIN")
        picture("locked-over-sheet")
        enterPIN("000001")
        see("Wrong PIN")
        enterPIN()
        XCTAssertTrue(app.textFields["Full name"].waitForExistence(timeout: 10))
        XCTAssertEqual(app.textFields["Full name"].value as? String, "Half typed")
        tap(button("Cancel"))

        // Records must survive a full restart.
        app.terminate()
        XCUIDevice.shared.appearance = .dark
        app.launch()
        see("Enter your PIN")
        enterPIN()
        see("0 of 3 paid")
        tap(button("Mark Kasuni Silva as paid"))
        see("Receipt code")
        picture("dark-receipt")
        tap(button("Done"))
        picture("dark-students")
    }
}
