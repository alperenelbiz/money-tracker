import XCTest

/// The finance screens with a finance export loaded, saved to
/// `$SCREENSHOT_DIR`. Names nothing from the data. Skipped unless set:
///
///     TEST_RUNNER_SCREENSHOT_DIR=/tmp/shots TEST_RUNNER_FINANCE_FILE=$PWD/exports/finance-export.json \
///       xcodebuild test ... -only-testing:MoneyTrackerUITests/FinanceScreenshotTests
final class FinanceScreenshotTests: XCTestCase {
    func testCaptureFinanceScreens() throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["SCREENSHOT_DIR"], let file = env["FINANCE_FILE"] else {
            throw XCTSkip("SCREENSHOT_DIR and FINANCE_FILE not set")
        }
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-importFinanceFile", file]
        app.launch()

        func shot(_ name: String) {
            sleep(1)
            let data = XCUIScreen.main.screenshot().pngRepresentation
            try? data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("finance-\(name).png"))
        }

        XCTAssertTrue(app.buttons["add-entry"].waitForExistence(timeout: 10))
        shot("0-entries")
        app.swipeUp()
        shot("0b-entries-scrolled")
        app.buttons["Aylık tablo"].tap()
        shot("1-table")
        // The month before: today's may have just begun.
        app.buttons["Önceki ay"].tap()
        shot("1a-table-last-month")
        app.swipeUp()
        shot("1b-table-scrolled")
        let group = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'group-'")).firstMatch
        if group.isHittable {
            group.tap()
            shot("1c-table-group-open")
        }
        app.buttons["Özet"].tap()
        shot("3-summary")
        for index in 1...3 {
            app.swipeUp()
            shot("3\(["", "b", "c", "d"][index])-summary-year")
        }
        app.buttons["add-entry"].tap()
        shot("4-form")
        app.textFields["amount-field"].typeText("250")
        app.textFields["note-field"].tap()
        shot("4b-form-suggestions")
    }
}
