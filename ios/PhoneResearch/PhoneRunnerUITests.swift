#if MIKA_PHONE_CORE && os(iOS) && !targetEnvironment(simulator)
import XCTest
import UIKit

/// Fixed self-test for the two PC-11 fixtures. This is deliberately not an RPC server.
@MainActor final class PhoneRunnerUITests: XCTestCase {
    private enum Failure: Error { case unsafe, incomplete, targetInactive, sourceStillActive }

    // The selected class/method is part of the pinned native runner's launch contract.
    func testServe() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let value = environment["DSH_PHONE_RUN_ID"], let id = UUID(uuidString: value),
              let key = environment["DSH_PHONE_PUBLIC_KEY"] else {
            throw XCTSkip("An explicit on-device QA session is required.")
        }
        // Validate the per-run key before changing the foreground app.
        let ticket = try StandaloneReceipt.make(id: id, publicKey: key)
        try exercise(id: id, detached: true)
        XCTContext.runActivity(named: StandaloneReceipt.prefix + ticket) { _ in }
        // Give the host time to stop this one test via the native handle. No repeated actions.
        RunLoop.current.run(until: Date().addingTimeInterval(8))
    }

    func testConnectedMarkerControl() throws {
        let board = XCUIApplication(bundleIdentifier: StandaloneReceipt.board)
        board.launchArguments = ["--marker-control"]
        board.launch()
        defer { board.terminate() }
        let label = board.staticTexts["pc11-marker"].firstMatch
        guard board.wait(for: .runningForeground, timeout: 6), label.waitForExistence(timeout: 4),
              label.isHittable, !board.alerts.firstMatch.exists else { throw Failure.unsafe }
        let text = label.label
        guard text.hasPrefix("MIKA "), let expected = Int(text.suffix(6)),
              let image = board.screenshot().image.cgImage else { throw Failure.incomplete }
        XCTAssertEqual(try BoardMarker.read(image), expected)
    }

    func testConnectedBoardControl() throws {
        let challenge = try StandaloneReceipt.Challenge()
        let host = XCUIApplication(bundleIdentifier: StandaloneReceipt.host)
        host.launchArguments = ["--xc-control", challenge.id.uuidString]
        host.launch()
        defer { host.terminate() }
        try exercise(id: challenge.id, detached: false)
        let ticket = try StandaloneReceipt.make(id: challenge.id, publicKey: challenge.publicKey)
        XCTAssertTrue(challenge.accepts(ticket))
    }

    private func exercise(id: UUID, detached: Bool) throws {
        continueAfterFailure = false
        UIDevice.current.isBatteryMonitoringEnabled = true
        let host = XCUIApplication(bundleIdentifier: StandaloneReceipt.host)
        let board = XCUIApplication(bundleIdentifier: StandaloneReceipt.board)
        let deadline = ContinuousClock.now.advanced(by: .seconds(26))
        let nonce = String(Int.random(in: 200000...899999))
        let label = host.staticTexts[StandaloneReceipt.label(id)].firstMatch
        func permitted() -> Bool {
            ContinuousClock.now < deadline && (!detached || UIDevice.current.batteryState == .unplugged)
        }
        func validate() throws {
            guard permitted(), board.state == .runningForeground,
                  board.staticTexts["MIKA  " + nonce].firstMatch.exists,
                  board.secureTextFields.count == 0, !board.alerts.firstMatch.exists else { throw Failure.unsafe }
        }
        func requireState(_ state: String) throws {
            guard board.staticTexts[state].firstMatch.waitForExistence(timeout: 4) else { throw Failure.incomplete }
            try validate()
        }
        guard host.wait(for: .runningForeground, timeout: 5), label.waitForExistence(timeout: 3),
              !host.alerts.firstMatch.exists, permitted() else { throw Failure.unsafe }
        board.launchEnvironment = ["MIKA_QA_NONCE": nonce]
        board.launch()
        var launched = true
        defer { if launched { board.terminate() } }
        guard board.wait(for: .runningForeground, timeout: 5) else { throw Failure.targetInactive }
        try requireState("TAP 0   LIST 0   IDLE")
        // During the launch animation both processes may still be reported as foreground.
        // Require a settled state and a fresh fixture identity before any touch.
        if host.state == .runningForeground { _ = host.wait(for: .runningBackground, timeout: 2) }
        guard [.runningBackground, .runningBackgroundSuspended].contains(host.state) else {
            throw Failure.sourceStillActive
        }
        try validate()
        let button = board.buttons["Test tap"].firstMatch
        guard button.isHittable else { throw Failure.unsafe }
        button.tap()
        try requireState("TAP 1   LIST 0   IDLE")
        let row = board.staticTexts["Row 001"].firstMatch
        guard row.isHittable else { throw Failure.incomplete }
        board.scrollViews.firstMatch.swipeUp()
        try requireState("TAP 1   LIST 1   IDLE")
        guard !row.isHittable else { throw Failure.incomplete }
        let input = board.textFields["Test input"].firstMatch
        guard input.isHittable, input.isEnabled else { throw Failure.unsafe }
        input.tap()
        try requireState("TAP 1   LIST 1   EDIT")
        input.typeText("你好")
        try requireState("TAP 1   LIST 1   MATCH")
        guard board.textFields.firstMatch.value as? String == "你好" else { throw Failure.incomplete }
        board.terminate()
        launched = false
        guard permitted(), host.state != .notRunning else { throw Failure.unsafe }
        host.activate()
        guard host.wait(for: .runningForeground, timeout: 4), label.waitForExistence(timeout: 3), permitted()
        else { throw Failure.incomplete }
    }
}
#endif
