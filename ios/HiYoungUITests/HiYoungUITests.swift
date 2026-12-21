import XCTest

@MainActor
final class HiYoungUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-onboardingDone", "YES"]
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
        XCTAssertEqual(name.label, "新氧豌豆")
        XCTAssertTrue(app.buttons["新氧豌豆"].exists)
    }

    func testEnglishBrandTitle() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-onboardingDone", "YES"]
        app.launch()
        let title = app.buttons["WanDot"]
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        let controls = [app.buttons["drawer.open"], app.buttons["chat.new"], title,
                        app.buttons["Voice input"].firstMatch, app.buttons["More"]]
        for control in controls {
            XCTAssertGreaterThanOrEqual(control.frame.width, 44)
            XCTAssertGreaterThanOrEqual(control.frame.height, 44)
        }
        for (left, right) in zip(controls, controls.dropFirst()) {
            XCTAssertLessThanOrEqual(left.frame.maxX, right.frame.minX)
        }
        XCTAssertEqual(title.frame.midX, app.frame.midX, accuracy: 1)
        capture("EnglishHome", in: app)
        title.tap()
        XCTAssertTrue(app.navigationBars["Usage & Context"].waitForExistence(timeout: 4))
    }

    func testWelcomeOnboarding() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN", "-resetState"]
        app.launch()
        let start = app.buttons["welcome.start"]
        XCTAssertTrue(start.waitForExistence(timeout: 15))
        start.tap()
        let skip = app.buttons["welcome.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 5))
        skip.tap()
        XCTAssertTrue(app.buttons["drawer.open"].waitForExistence(timeout: 10))
    }

    func testAboutDiagnosticsAndSettingsSearch() {
        let app = launch()
        let drawer = app.buttons["drawer.open"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 15))
        drawer.tap()
        XCTAssertTrue(app.buttons["设置"].waitForExistence(timeout: 5))
        app.buttons["设置"].tap()
        XCTAssertTrue(app.navigationBars["设置"].waitForExistence(timeout: 5))

        let aboutRow = app.buttons["settings.about"].firstMatch
        let list = app.collectionViews.firstMatch
        for _ in 0..<5 where !(aboutRow.exists && aboutRow.isHittable) {
            (list.exists ? list : app).swipeUp()
        }
        XCTAssertTrue(aboutRow.waitForExistence(timeout: 5))
        aboutRow.tap()

        XCTAssertTrue(app.descendants(matching: .any)["SoYoung HARNESS"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["新氧豌豆 · SoYoung Harness 手机端"].exists)
        XCTAssertTrue(app.staticTexts["版本 0.1.65"].exists)
        XCTAssertTrue(app.staticTexts["Beta"].exists)
        XCTAssertTrue(app.staticTexts["· 构建 f9bb515"].exists)
        XCTAssertTrue(app.buttons["about.diagnostics"].exists)
        app.buttons["about.diagnostics"].tap()
        XCTAssertTrue(app.buttons["diagnostics.copy"].waitForExistence(timeout: 5))
        app.buttons["完成"].firstMatch.tap()
    }

    func testHomeDrawerAndSettings() {
        let app = launch()
        let drawer = app.buttons["drawer.open"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 15))
        let title = app.buttons["新氧豌豆"]
        XCTAssertEqual(title.frame.midX, app.frame.midX, accuracy: 1)
        XCTAssertEqual(title.frame.height, 44, accuracy: 1)
        XCTAssertEqual(drawer.frame.minX, app.frame.minX + 4, accuracy: 1)
        capture("Home", in: app)
        drawer.tap()
        XCTAssertTrue(app.buttons["drawer.models"].waitForExistence(timeout: 4))
        capture("Menu", in: app)
        let search = app.textFields["historySearch"]
        let settings = app.buttons["设置"]
        XCTAssertLessThanOrEqual(search.frame.maxX, settings.frame.minX)
        search.tap()
        search.typeText("query")
        XCTAssertTrue(app.buttons["清空"].exists)
        app.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["设置"].waitForExistence(timeout: 3))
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
        let field = app.descendants(matching: .any)["composer"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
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
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        XCTAssertTrue(shortcut.waitForExistence(timeout: 10))
        XCTAssertEqual(shortcut.value as? String, "极高")
        shortcut.tap()
        app.buttons["默认"].firstMatch.tap()
        XCTAssertEqual(shortcut.value as? String, "默认")
        let input = app.descendants(matching: .any)["composer"].firstMatch
        input.tap()
        input.typeText("steps-probe")
        app.buttons["send"].tap()
        let answer = app.staticTexts["已收到你的消息，流式联调成功。"].firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 8))
        let details = app.buttons["reply.details"]
        XCTAssertTrue(details.waitForExistence(timeout: 3))
        let copy = app.buttons["复制回复"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 3))
        XCTAssertLessThanOrEqual(answer.frame.maxY, details.frame.minY)
        XCTAssertLessThanOrEqual(details.frame.maxY, copy.frame.minY)
        XCTAssertEqual(answer.frame.minX, details.frame.minX, accuracy: 1)
        let steps = app.descendants(matching: .any).matching(identifier: "reply.step")
        XCTAssertEqual(steps.count, 0)
        capture("CollapsedSteps", in: app)
        details.tap()
        XCTAssertTrue(steps.firstMatch.waitForExistence(timeout: 4))
        XCTAssertEqual(steps.count, 4)
        capture("ExpandedSteps", in: app)
        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(details.waitForExistence(timeout: 3))
    }

    private func checkQuotes(in app: XCUIApplication, input: XCUIElement) {
        let step = app.descendants(matching: .any)["reply.step"].firstMatch
        XCTAssertTrue(app.buttons["重新生成"].firstMatch.waitForExistence(timeout: 4))
        XCTAssertFalse(step.exists)
        XCTAssertFalse(app.buttons["reply.details"].exists)
        XCTAssertFalse(app.staticTexts["模型请求已完成"].exists)
        let notes = app.textFields.matching(identifier: "quote.note")
        let remove = app.buttons.matching(identifier: "quote.remove")
        let reply = app.staticTexts["已收到你的消息，流式联调成功。"]
        reply.swipeLeft()
        XCTAssertTrue(notes.firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["send"].isEnabled)
        remove.firstMatch.tap()
        XCTAssertFalse(notes.firstMatch.exists)

        let message = app.staticTexts["WanDot budget"]
        message.press(forDuration: 0.8)
        app.buttons["选择文字"].firstMatch.tap()
        let text = app.textViews["quote.selection.text"]
        XCTAssertTrue(text.waitForExistence(timeout: 3))
        let add = app.buttons["quote.selection.add"]
        XCTAssertFalse(add.isEnabled)
        text.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 26, dy: 18)).doubleTap()
        XCTAssertTrue(add.isEnabled)
        add.tap()
        XCTAssertTrue(remove.firstMatch.waitForExistence(timeout: 3))
        XCTAssertEqual(remove.firstMatch.value as? String, "WanDot")
        message.swipeLeft()
        XCTAssertEqual(notes.count, 2)
        let first = notes.element(boundBy: 0)
        first.tap()
        first.typeText("how much?")
        XCTAssertEqual(first.value as? String, "how much?")
        input.tap()
        input.typeText("Check both")
        capture("QuoteDraft", in: app)
        app.buttons["send"].tap()
        XCTAssertTrue(app.staticTexts["Check both"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["how much?"].exists)
        XCTAssertFalse(notes.firstMatch.exists)
        XCTAssertTrue(app.buttons["重新生成"].firstMatch.waitForExistence(timeout: 8))
        capture("QuotedReply", in: app)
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
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN","-onboardingDone","YES"]
        app.launchEnvironment["WANDOT_UI_FIXTURE"] = url
        app.launch()
        let button = app.buttons["drawer.open"]
        XCTAssertTrue(button.waitForExistence(timeout: 15))
        button.tap()
        app.buttons["drawer.account"].firstMatch.tap()
        XCTAssertTrue(app.buttons["enterprise.signin"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["企业服务地址"].exists)
        XCTAssertFalse(app.textFields["enterprise.address"].exists)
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
        let composer = app.descendants(matching: .any)["composer"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 6))
        composer.tap()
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
        input.typeText("WanDot budget")
        app.buttons["send"].tap()
        XCTAssertTrue(app.staticTexts["已收到你的消息，流式联调成功。"].waitForExistence(timeout: 8))
        checkAssistantHeader(in: app)
        capture("Reply", in: app)
        checkQuotes(in: app, input: input)
        app.buttons["chat.new"].tap()
        input.tap()
        input.typeText("table-preview")
        app.buttons["send"].tap()
        let first = app.buttons["table.row.0"].firstMatch
        let nextRow = app.buttons["table.row.1"].firstMatch
        XCTAssertTrue(nextRow.waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["重新生成"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(first.label.contains("季度财报"))
        XCTAssertTrue(first.label.contains("持续性"))
        XCTAssertLessThanOrEqual(first.frame.maxX, app.frame.maxX - 16)
        XCTAssertGreaterThanOrEqual(nextRow.frame.minY, first.frame.maxY - 1)
        XCTAssertEqual(nextRow.frame.minX, first.frame.minX, accuracy: 1)
        XCTAssertTrue(app.buttons["reply.checklist"].waitForExistence(timeout: 4))
        let toolbarTop = app.buttons["reply.bookmark"].frame.minY
        for id in ["reply.checklist", "reply.reminder"] {
            let action = app.buttons[id]
            XCTAssertTrue(action.exists)
            XCTAssertLessThanOrEqual(action.frame.maxY, toolbarTop)
        }
        capture("MarkdownTable", in: app)
        app.buttons["reply.sources"].tap()
        XCTAssertTrue(app.navigationBars["查看依据"].waitForExistence(timeout: 4))
        capture("Sources", in: app)
        app.buttons["完成"].firstMatch.tap()
        app.buttons["reply.bookmark"].tap()
        XCTAssertEqual(app.buttons["reply.bookmark"].label, "取消收藏")
        app.buttons["reply.bookmark"].tap()
        app.buttons["reply.checklist"].tap()
        XCTAssertTrue(app.buttons["check.0"].waitForExistence(timeout: 4))
        app.buttons["check.0"].tap()
        capture("Checklist", in: app)
        app.buttons["完成"].firstMatch.tap()
        app.buttons["reply.reminder"].tap()
        XCTAssertTrue(app.buttons["review.confirm"].waitForExistence(timeout: 4))
        capture("ReviewReminder", in: app)
        app.buttons["取消"].firstMatch.tap()
        first.tap()
        XCTAssertTrue(app.buttons["table.quote"].waitForExistence(timeout: 4))
        capture("RowDetail", in: app)
        app.buttons["table.quote"].tap()
        let quoted = app.buttons.matching(identifier: "quote.remove").firstMatch
        XCTAssertTrue(quoted.waitForExistence(timeout: 4))
        XCTAssertTrue((quoted.value as? String)?.contains("季度财报") == true)
        quoted.tap()
        app.buttons["chat.new"].tap()
        input.tap()
        input.typeText("wide-table")
        app.buttons["send"].tap()
        XCTAssertTrue(app.buttons["table.expand"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["重新生成"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["reply.checklist"].exists)
        XCTAssertFalse(app.buttons["reply.sources"].exists)
        app.buttons["table.expand"].tap()
        XCTAssertTrue(app.staticTexts["5%"].firstMatch.waitForExistence(timeout: 4))
        capture("WideTable", in: app)
        app.buttons["完成"].firstMatch.tap()
        app.buttons["table.row.0"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["今年"].firstMatch.waitForExistence(timeout: 4))
        app.buttons["table.quote"].tap()
        XCTAssertTrue(quoted.waitForExistence(timeout: 4))
        XCTAssertTrue((quoted.value as? String)?.contains("5%") == true)
        quoted.tap()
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
