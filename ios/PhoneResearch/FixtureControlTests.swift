#if MIKA_PHONE_CORE && os(iOS) && !targetEnvironment(simulator)
import XCTest

/// PC-10 positive control, deliberately independent of PC-09. Only signed test apps may be used.
@MainActor final class FixtureControlTests: XCTestCase {
    private enum TestFailure: Error { case changedTarget }

    private func eligible(_ app: XCUIApplication, token: String) -> Bool {
        app.state == .runningForeground && app.staticTexts["MIKA  " + token].firstMatch.exists
            && app.secureTextFields.count == 0 && !app.alerts.firstMatch.exists
    }

    func testRefusesSensitiveField() {
        continueAfterFailure = false
        let app = XCUIApplication(bundleIdentifier: "com.hiyoung.harness.ios.pc09fixture")
        let token = String(Int.random(in: 200000...499999))
        app.launchEnvironment = ["MIKA_QA_NONCE": token, "MIKA_QA_SECURE": "1"]
        app.launch()
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["MIKA  " + token].firstMatch.waitForExistence(timeout: 8))
        XCTAssertTrue(app.secureTextFields.firstMatch.isEnabled)
        XCTAssertFalse(eligible(app, token: token))
        XCTAssertTrue(app.staticTexts["TAP 0   LIST 0   IDLE"].firstMatch.exists)
    }

    func testCrossAppFixtureXCTestOnly() throws {
        continueAfterFailure = false
        let source = XCUIApplication(bundleIdentifier: "com.hiyoung.harness.ios.pc09origin")
        let destination = XCUIApplication(bundleIdentifier: "com.hiyoung.harness.ios.pc09fixture")
        let a = String(Int.random(in: 200000...499999))
        let b = String(Int.random(in: 500000...899999))
        func launch(_ app: XCUIApplication, _ token: String) {
            app.launchEnvironment["MIKA_QA_NONCE"] = token
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
            XCTAssertTrue(app.staticTexts["MIKA  " + token].firstMatch.waitForExistence(timeout: 6))
        }
        defer { destination.terminate(); source.terminate() }
        launch(source, a)
        XCTAssertTrue(eligible(source, token: a))
        launch(destination, b)
        XCTAssertFalse(eligible(source, token: a))
        XCTAssertFalse(eligible(destination, token: a))
        func validate() throws {
            guard eligible(destination, token: b) else { throw TestFailure.changedTarget }
        }
        try validate()
        let button = destination.buttons["Test tap"].firstMatch
        XCTAssertTrue(button.isHittable)
        button.tap()
        XCTAssertTrue(destination.staticTexts["TAP 1   LIST 0   IDLE"].firstMatch.waitForExistence(timeout: 3))
        try validate()
        let first = destination.staticTexts["Row 001"].firstMatch
        XCTAssertTrue(first.isHittable)
        destination.scrollViews.firstMatch.swipeUp()
        XCTAssertTrue(destination.staticTexts["TAP 1   LIST 1   IDLE"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertFalse(first.isHittable)
        try validate()
        let input = destination.textFields["Test input"].firstMatch
        XCTAssertTrue(input.isHittable && input.isEnabled)
        input.tap()
        XCTAssertTrue(destination.staticTexts["TAP 1   LIST 1   EDIT"].firstMatch.waitForExistence(timeout: 4))
        try validate()
        input.typeText("你好")
        XCTAssertTrue(destination.staticTexts["TAP 1   LIST 1   MATCH"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(destination.textFields.firstMatch.value as? String, "你好")
    }
}
#endif
