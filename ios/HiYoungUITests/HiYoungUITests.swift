import XCTest

@MainActor
final class HiYoungUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        return app
    }

    private func capture(_ name: String, in app: XCUIApplication) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func checkAssistantHeader(in app: XCUIApplication) {
        let name = app.staticTexts["message.assistant.name"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        XCTAssertEqual(name.label, "豌豆")
        XCTAssertTrue(app.buttons["iYoung"].exists)
    }

    func testHomeDrawerAndSettings() {
        let app = launch()
        let drawer = app.buttons["drawer.open"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 15))
        capture("Home", in: app)
        drawer.tap()
        XCTAssertTrue(app.buttons["drawer.models"].waitForExistence(timeout: 4))
        capture("Menu", in: app)
        let logo = app.descendants(matching: .any)["SoYoung HARNESS"].firstMatch
        XCTAssertTrue(logo.waitForExistence(timeout: 3))
        let newChat = app.buttons["drawer.new"]
        XCTAssertTrue(newChat.waitForExistence(timeout: 3))
        XCTAssertLessThan(logo.frame.maxX, newChat.frame.minX)
        newChat.tap()
        XCTAssertTrue(drawer.waitForExistence(timeout: 3))
        drawer.tap()
        XCTAssertTrue(app.buttons["设置"].waitForExistence(timeout: 3))
        app.buttons["设置"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 3))
        app.buttons["完成"].tap()
        XCTAssertTrue(drawer.waitForExistence(timeout: 3))
    }

    func testPersonalEffortInSettingsAndComposer() throws {
        guard let url = ProcessInfo.processInfo.environment["HIYOUNG_TEST_ORIGIN"],
              let origin = URL(string: url), origin.scheme == "http", origin.host() == "127.0.0.1",
              origin.port != nil else { throw XCTSkip("Requires disposable simulator") }
        let app = launch()
        let drawer = app.buttons["drawer.open"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 12))
        drawer.tap()
        app.buttons["drawer.models"].tap()
        let base = app.textFields["personal.base"]
        XCTAssertTrue(base.waitForExistence(timeout: 5))
        base.tap()
        base.typeText(url + "/v1")
        let model = app.textFields["personal.model"]
        model.tap()
        model.typeText("test-model")
        let picker = app.descendants(matching: .any)["personal.effort"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 3))
        picker.tap()
        app.buttons["高"].firstMatch.tap()
        capture("PersonalSettings", in: app)
        app.buttons["保存并使用"].tap()
        let shortcut = app.buttons["composer.effort"]
        XCTAssertTrue(shortcut.waitForExistence(timeout: 5))
        XCTAssertEqual(shortcut.value as? String, "高")
        capture("PersonalComposer", in: app)
        shortcut.tap()
        XCTAssertTrue(app.buttons["极高"].firstMatch.waitForExistence(timeout: 3))
        capture("EffortMenu", in: app)
        app.buttons["极高"].firstMatch.tap()
        XCTAssertEqual(shortcut.value as? String, "极高")
        app.terminate()
        app.launch()
        XCTAssertTrue(shortcut.waitForExistence(timeout: 10))
        XCTAssertEqual(shortcut.value as? String, "极高")
        shortcut.tap()
        app.buttons["默认"].firstMatch.tap()
        XCTAssertEqual(shortcut.value as? String, "默认")
    }

    func testEnterpriseConversationAndDownload() throws {
        guard let url = ProcessInfo.processInfo.environment["HIYOUNG_TEST_ORIGIN"] else {
            throw XCTSkip("Requires Testing/harness_fixture.py")
        }
        guard let endpoint = URL(string: url), endpoint.host() == "127.0.0.1",
              endpoint.scheme == "http", endpoint.port != nil, endpoint.user == nil, endpoint.password == nil,
              endpoint.path().isEmpty, endpoint.query() == nil, endpoint.fragment() == nil else {
            throw XCTSkip("Requires the loopback fixture and a disposable simulator")
        }
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN","-harnessOrigin",url]
        app.launch()
        let button = app.buttons["drawer.open"]
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        button.tap()
        app.buttons["drawer.account"].firstMatch.tap()
        XCTAssertTrue(app.buttons["enterprise.signin"].waitForExistence(timeout: 3))
        app.buttons["enterprise.signin"].tap()
        XCTAssertTrue(app.staticTexts["模拟器测试"].waitForExistence(timeout: 20))
        app.buttons["完成"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        app.buttons["drawer.models"].tap()
        let secondModel = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "测试推理")).firstMatch
        XCTAssertTrue(secondModel.waitForExistence(timeout: 7))
        secondModel.tap()
        let chosen = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND value == %@", "测试推理", "已选择")).firstMatch
        XCTAssertTrue(chosen.waitForExistence(timeout: 4))
        capture("Models", in: app)
        app.buttons["完成"].tap()
        button.tap()
        let desktop = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "来自电脑的会话")).firstMatch
        XCTAssertTrue(desktop.waitForExistence(timeout: 8))
        desktop.tap()
        let file = app.buttons.matching(NSPredicate(format:"label CONTAINS %@", "联调记录.txt")).firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: 6))
        checkAssistantHeader(in: app)
        XCTAssertTrue(app.staticTexts["会议记录已整理"].exists)
        capture("Desktop", in: app)
        file.tap()
        XCTAssertTrue(app.navigationBars["联调记录.txt"].waitForExistence(timeout: 8))
        app.buttons["完成"].firstMatch.tap()
        // A cold start must keep the enterprise identity, chosen model, and downloaded original.
        app.terminate()
        app.launch()
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        XCTAssertTrue(secondModel.waitForExistence(timeout: 6))
        button.tap()
        XCTAssertTrue(desktop.waitForExistence(timeout: 4))
        desktop.tap()
        XCTAssertTrue(file.waitForExistence(timeout: 4))
        let cached = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "联调记录.txt", "预览")).firstMatch
        XCTAssertTrue(cached.waitForExistence(timeout: 4))
        app.buttons["chat.new"].tap()
        let input = app.descendants(matching: .any)["composer"].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 3))
        input.tap()
        input.typeText("iYoung")
        app.buttons["send"].tap()
        XCTAssertTrue(app.staticTexts["已收到你的消息，流式联调成功。"].waitForExistence(timeout: 8))
        checkAssistantHeader(in: app)
        capture("Reply", in: app)
        app.buttons["chat.new"].tap()
        input.tap()
        input.typeText("cards")
        app.buttons["send"].tap()
        let pick = app.buttons["a2ui-option-1"].firstMatch
        XCTAssertTrue(pick.waitForExistence(timeout: 8))
        let submit = app.buttons["a2ui-send"].firstMatch
        XCTAssertTrue(submit.waitForExistence(timeout: 4))
        pick.tap()
        capture("Choice", in: app)
        submit.tap()
        XCTAssertTrue(app.staticTexts["按这个时间起草邀请吗？"].waitForExistence(timeout: 9))
        let confirm = app.buttons.matching(identifier: "a2ui-option-1").allElementsBoundByIndex.last
        try XCTUnwrap(confirm).tap()
        capture("Confirmation", in: app)
        submit.tap()
        XCTAssertTrue(app.staticTexts["本周新增客户"].waitForExistence(timeout: 9))
        XCTAssertTrue(app.staticTexts["周报整理进度"].exists)
        capture("Report", in: app)
        button.tap()
        app.buttons["drawer.account"].tap()
        XCTAssertTrue(app.staticTexts["模拟器测试"].waitForExistence(timeout: 3))
        app.buttons["enterprise.signout"].tap()
        app.alerts.buttons["退出"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(app.buttons["drawer.account"].waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["drawer.account"].label.contains("登录企业账号"))
        XCTAssertFalse(desktop.exists)
    }
}
