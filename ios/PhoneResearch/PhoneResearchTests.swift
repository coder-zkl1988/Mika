import XCTest
import Vision

/// Mac-driven test runner for our own UI only. No account, pairing data or external application.
@MainActor final class PhoneResearchTests: XCTestCase {
    func testReadAndEditOwnDraftWithoutSending() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-onboardingDone", "YES"]
        app.launch()
        let composer = app.descendants(matching: .any)["composer"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 15))
        let digits = String(Int.random(in: 2100...9899))
        let text = "Mika " + digits
        composer.tap()
        composer.typeText(text)
        app.buttons["Add attachment"].firstMatch.tap()
        app.buttons["iPhone tools"].firstMatch.tap()
        let field = app.descendants(matching: .any)["phone.request"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, text)
        XCTAssertEqual(app.state, .runningForeground)
        // Read fresh pixels from the synthetic field only. Do not persist the screen or OCR output.
        let frame = field.screenshot().image
        let image = try XCTUnwrap(frame.cgImage)
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["en-US"]
        request.usesLanguageCorrection = false
        try VNImageRequestHandler(cgImage: image).perform([request])
        XCTAssertTrue(request.results?.contains { $0.topCandidates(1).first?.string.contains(digits) == true } == true,
                      "The current draft number must be visible in freshly captured pixels")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        XCTAssertEqual(composer.value as? String, text)
    }

    func testChineseDraftAndCancel() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-onboardingDone", "YES"]
        app.launch()
        let composer = app.descendants(matching: .any)["composer"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 15))
        let text = "豌豆测试 731"
        composer.tap()
        composer.typeText(text)
        XCTAssertEqual(composer.value as? String, text)
        app.buttons["添加附件"].firstMatch.tap()
        app.buttons["本机工具"].firstMatch.tap()
        let field = app.descendants(matching: .any)["phone.request"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, text)
        field.tap()
        field.typeText(" 456")
        XCTAssertTrue((field.value as? String)?.contains("456") == true)
        app.buttons["取消"].firstMatch.tap()
        XCTAssertTrue(composer.waitForExistence(timeout: 5))
        XCTAssertEqual(composer.value as? String, text)
    }

    #if targetEnvironment(simulator)
    // Uses the same disposable loopback service as the main iOS test suite.
    func testSystemEditorsCancelWithoutSendingOrSaving() throws {
        guard let origin = ProcessInfo.processInfo.environment["HIYOUNG_TEST_ORIGIN"],
              URL(string: origin)?.host() == "127.0.0.1" else { throw XCTSkip("Requires loopback fixture") }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-onboardingDone", "YES"]
        app.launch()
        let drawer = app.buttons["drawer.open"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 12))
        drawer.tap()
        app.buttons["设置"].tap()
        app.buttons["settings.models"].tap()
        let base = app.textFields["personal.base"]
        XCTAssertTrue(base.waitForExistence(timeout: 5))
        base.tap()
        base.typeText(origin + "/v1")
        let model = app.textFields["personal.model"]
        model.tap()
        model.typeText("test-model")
        let profile = app.textFields["personal.profileName"]
        profile.tap()
        profile.typeText("Phone Lab\n")
        let save = app.buttons["保存并使用"]
        if !save.isHittable { app.swipeUp() }
        save.tap()
        for action in ["calendar", "share"] {
            let composer = app.descendants(matching: .any)["composer"].firstMatch
            XCTAssertTrue(composer.waitForExistence(timeout: 5))
            composer.tap()
            composer.typeText("phone-probe-" + action)
            app.buttons["添加附件"].firstMatch.tap()
            app.buttons["本机工具"].firstMatch.tap()
            let send = app.buttons["phone.send"]
            XCTAssertTrue(send.waitForExistence(timeout: 5))
            send.tap()
            let confirm = app.buttons["phone.confirm"]
            XCTAssertTrue(confirm.waitForExistence(timeout: 10))
            confirm.tap()
            let cancel = app.buttons.matching(NSPredicate(format: "label IN %@", ["取消", "关闭", "Cancel", "Close"])).firstMatch
            XCTAssertTrue(cancel.waitForExistence(timeout: 6), app.debugDescription)
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = "PhoneSystem-" + action
            image.lifetime = .keepAlways
            add(image)
            cancel.tap()
            let answer = app.staticTexts["已拒绝本机操作。"].firstMatch
            XCTAssertTrue(answer.waitForExistence(timeout: 10))
            app.buttons["chat.new"].tap()
        }
    }
    #endif
}
