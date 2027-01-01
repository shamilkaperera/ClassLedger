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
        see("Recent payments")
        picture("dashboard-empty")

        tab("Batches")
        tap(button("New batch"))
        type("Physics Theory", into: app.textFields["Batch name"])
        type("Kandy", into: app.textFields["Place name"])
        picture("new-batch")
        tap(button("Create"))
        see("Physics Theory")
        picture("batches")

        tab("Students")
        tap(button("Add student"))
        type("Nimal Perera", into: app.textFields["Full name"])
        type("0771234567", into: app.textFields["Phone"])
        picture("new-student")
        tap(button("Register"))
        see("CL-0001")
        picture("registered")
        tap(button("Done"))
        see("Unpaid")
        picture("students")
        tap(app.staticTexts["Nimal Perera"].firstMatch)
        see("Payment history")
        picture("student")

        tap(button("More"))
        tap(button("Transfer"))
        see("Past payments and reports stay")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Batch,'")).firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Physics Theory'")).firstMatch)
        picture("transfer")
        tap(app.navigationBars["Transfer"].buttons["Transfer"])
        tap(app.alerts.buttons["Transfer"])
        see("Physics Theory, Kandy")

        tap(button("Record payment"))
        type("2500", into: app.textFields["Amount"])
        picture("record-payment")
        app.swipeUp()
        tap(button("Review payment"))
        see("Check the details")
        picture("review")
        tap(button("Confirm payment"))
        see("Payment saved")
        picture("receipt")
        tap(button("Copy"))
        see("Copied")
        tap(button("Done"))

        // The same month again must be refused.
        tap(button("Record payment"))
        see("Already paid")
        picture("already-paid")
        tap(button("Cancel"))

        tab("Dashboard")
        see("Nimal Perera")
        picture("dashboard")
        tap(button("Reports"))
        see("Fees for")
        picture("reports")

        tab("Payments")
        tap(app.staticTexts["Nimal Perera"].firstMatch)
        tap(button("Reverse payment"))
        let reason = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue BEGINSWITH 'Why is'")).firstMatch
        type("Entered by mistake", into: reason)
        picture("reversal")
        tap(button("Reverse"))
        tap(app.alerts.buttons["Reverse payment"])
        see("Confirm it's you")
        enterPIN()
        see("Reversed on")
        picture("reversed")

        tab("Settings")
        picture("settings")
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Activity log'")).firstMatch)
        see("Payment reversed")
        picture("activity-log")
        tap(app.navigationBars.buttons["Settings"].firstMatch)
        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Security'")).firstMatch)
        see("Change PIN")
        picture("security")
        tap(app.navigationBars.buttons["Settings"].firstMatch)

        tap(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Backup'")).firstMatch)
        tap(button("Create backup"))
        type("backup-pass-1", into: app.secureTextFields.element(boundBy: 0))
        type("backup-pass-1", into: app.secureTextFields.element(boundBy: 1))
        tap(app.buttons.matching(identifier: "Create backup").allElementsBoundByIndex.last ?? button("Create backup"))
        see("created and verified")
        picture("backup-created")
        tap(button("Done"))
        tap(app.cells.buttons["More"].firstMatch)
        tap(button("Restore"))
        type("backup-pass-1", into: app.secureTextFields.firstMatch)
        tap(button("Check backup"))
        see("Integrity check passed")
        see("Nothing to restore")
        picture("restore-check")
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
        tap(button("Discard changes"))

        // Records must survive a full restart.
        app.terminate()
        XCUIDevice.shared.appearance = .dark
        app.launch()
        see("Enter your PIN")
        picture("dark-locked")
        enterPIN()
        see("Nimal Perera")
        picture("dark-dashboard")
        tab("Payments")
        see("Reversed")
        picture("dark-payments")
    }
}
