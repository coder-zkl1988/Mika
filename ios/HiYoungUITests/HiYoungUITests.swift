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

    #if targetEnvironment(simulator)
    func testDeniedMicrophoneKeepsDraft() throws {
        guard ProcessInfo.processInfo.environment["HIYOUNG_TEST_ORIGIN"]?.hasPrefix("http://127.0.0.1:") == true
        else { throw XCTSkip("Requires the disposable simulator with microphone access denied") }
        let app = launch()
        let composer = app.descendants(matching: .any)["composer"].firstMatch
        XCTAssertTrue(composer.waitForExistence(timeout: 15))
        composer.tap()
        composer.typeText("Keep this draft")
        app.buttons["语音输入"].firstMatch.tap()
        let message = app.alerts.staticTexts["请在系统设置中允许新氧豌豆使用麦克风。"]
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        app.alerts.buttons["知道了"].tap()
        XCTAssertEqual(composer.value as? String, "Keep this draft")
        XCTAssertFalse(app.buttons["结束语音"].exists)
    }
    #endif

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

        let search = app.textFields["settings.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 4))
        XCTAssertLessThan(app.buttons["settings.account"].frame.maxY, search.frame.midY)
        XCTAssertLessThan(search.frame.midY, app.buttons["settings.models"].frame.midY)
        capture("SettingsTop", in: app)
        search.tap()
        search.typeText("teach")
        XCTAssertTrue(app.buttons["settings.teach"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["settings.teach"].label.contains("教教豌豆"))
        app.buttons["清空"].firstMatch.tap()
        XCTAssertTrue(app.buttons["settings.models"].waitForExistence(timeout: 4))
        let aboutRow = app.buttons["settings.about"].firstMatch
        let list = app.collectionViews.firstMatch
        for _ in 0..<5 where !(aboutRow.exists && aboutRow.isHittable) {
            (list.exists ? list : app).swipeUp()
        }
        XCTAssertTrue(aboutRow.waitForExistence(timeout: 5))
        capture("SettingsBottom", in: app)
        aboutRow.tap()

        XCTAssertTrue(app.navigationBars["关于新氧豌豆"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["SoYoung HARNESS"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["新氧豌豆 · SoYoung Harness 手机端"].exists)
        XCTAssertTrue(app.staticTexts["版本 0.1.68"].exists)
        XCTAssertTrue(app.staticTexts["Beta"].exists)
        let revision = NSPredicate(format: "label MATCHES %@", "· 构建 [0-9a-f]{7,40}")
        XCTAssertTrue(app.staticTexts.matching(revision).firstMatch.exists)
        XCTAssertTrue(app.buttons["about.diagnostics"].exists)
        app.buttons["about.diagnostics"].tap()
        XCTAssertTrue(app.buttons["diagnostics.copy"].waitForExistence(timeout: 5))
        app.buttons["完成"].firstMatch.tap()
    }

    private func openSetting(_ id: String, in app: XCUIApplication) {
        app.buttons["设置"].tap()
        XCTAssertTrue(app.buttons[id].waitForExistence(timeout: 4))
        app.buttons[id].tap()
    }

    func testSidebarReorderAcrossMore() {
        let app = launch()
        let drawer = app.buttons["drawer.open"]
        XCTAssertTrue(drawer.waitForExistence(timeout: 15))
        drawer.tap()
        let more = app.buttons["drawer.more"]
        more.tap()
        let teach = app.buttons["drawer.teach"]
        XCTAssertTrue(teach.waitForExistence(timeout: 3))
        teach.press(forDuration: 0.65, thenDragTo: more)
        XCTAssertLessThan(teach.frame.midY, more.frame.midY)
        more.tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(drawer.waitForExistence(timeout: 15))
        drawer.tap()
        XCTAssertTrue(teach.waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["drawer.project"].exists)
        teach.press(forDuration: 0.65, thenDragTo: more)
        XCTAssertTrue(teach.waitForNonExistence(timeout: 3))
        more.tap()
        XCTAssertTrue(teach.waitForExistence(timeout: 3))
        teach.tap()
        XCTAssertTrue(app.navigationBars["教教豌豆"].waitForExistence(timeout: 4))
    }

    func testDeviceConnectionRequiresOptIn() {
        let app = launch()
        XCTAssertTrue(app.buttons["drawer.open"].waitForExistence(timeout: 15))
        app.buttons["drawer.open"].tap()
        XCTAssertTrue(app.buttons["drawer.files"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["drawer.channels"].exists)
        capture("DeviceDrawer", in: app)
        app.buttons["设置"].tap()
        let row = app.buttons["settings.devices"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        if !row.isHittable { app.collectionViews.firstMatch.swipeUp() }
        capture("ConnectionSettings", in: app)
        row.tap()
        XCTAssertTrue(app.navigationBars["我的设备"].waitForExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["device.instructions"].label.contains("连接手机"))
        XCTAssertTrue(app.switches["device.enable"].firstMatch.exists)
        XCTAssertFalse(app.buttons["device.mirror"].exists)
        XCTAssertFalse(app.textFields["device.address"].exists)
        capture("DeviceSettings", in: app)
    }

    func testChannelSetupFromSettings() {
        let app = launch()
        XCTAssertTrue(app.buttons["drawer.open"].waitForExistence(timeout: 15))
        app.buttons["drawer.open"].tap()
        XCTAssertTrue(app.buttons["drawer.browser"].waitForExistence(timeout: 4))
        capture("ChannelsDrawer", in: app)
        openSetting("settings.channels", in: app)
        XCTAssertTrue(app.navigationBars["消息渠道"].waitForExistence(timeout: 5))
        for channel in ["wechat", "telegram", "discord", "slack"] {
            XCTAssertTrue(app.buttons["channel." + channel].exists)
        }
        capture("ChannelsList", in: app)
        app.buttons["channel.slack"].tap()
        XCTAssertTrue(app.secureTextFields["channel.token"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.secureTextFields["channel.appToken"].exists)
        XCTAssertFalse(app.buttons["channel.bind"].isEnabled)
        capture("SlackSetup", in: app)
    }

    func testFeishuCloudEntry() {
        let app = launch()
        XCTAssertTrue(app.buttons["drawer.open"].waitForExistence(timeout: 15))
        app.buttons["drawer.open"].tap()
        openSetting("settings.channels", in: app)
        let cloud = app.buttons["channel.feishu.cloud"]
        XCTAssertTrue(cloud.waitForExistence(timeout: 5))
        XCTAssertLessThan(cloud.frame.minY, app.buttons["channel.wechat"].frame.minY)
        capture("ChannelsWithFeishu", in: app)
        cloud.tap()
        XCTAssertTrue(app.staticTexts["请先登录企业账号"].waitForExistence(timeout: 5))
        capture("FeishuSignedOut", in: app)
        app.buttons["feishu.openAccount"].tap()
        XCTAssertTrue(app.buttons["enterprise.signin"].waitForExistence(timeout: 5))
    }

    func testCommunicationSettingsNavigation() {
        let app = launch()
        XCTAssertTrue(app.buttons["drawer.open"].waitForExistence(timeout: 15))
        app.buttons["drawer.open"].tap()
        app.buttons["设置"].tap()
        let row = app.buttons["settings.channels"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        if !row.isHittable { app.collectionViews.firstMatch.swipeUp() }
        row.tap()
        XCTAssertTrue(app.buttons["channel.wechat"].waitForExistence(timeout: 5))
        app.buttons["channel.wechat"].tap()
        XCTAssertTrue(app.buttons["channel.bind"].waitForExistence(timeout: 5))
        capture("WechatSetup", in: app)
        app.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["channel.telegram"].waitForExistence(timeout: 4))
        app.buttons["channel.telegram"].tap()
        XCTAssertTrue(app.secureTextFields["channel.token"].waitForExistence(timeout: 4))
        capture("TelegramSetup", in: app)
        app.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["channel.discord"].waitForExistence(timeout: 4))
        app.buttons["channel.discord"].tap()
        XCTAssertTrue(app.secureTextFields["channel.token"].waitForExistence(timeout: 4))
        capture("DiscordSetup", in: app)
        app.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["channel.wechat"].waitForExistence(timeout: 4))
        app.buttons["BackButton"].firstMatch.tap()
        let browser = app.buttons["settings.browser"]
        if !browser.waitForExistence(timeout: 1) || !browser.isHittable {
            app.collectionViews.containing(.button, identifier: "settings.channels").firstMatch.swipeUp()
        }
        XCTAssertTrue(browser.waitForExistence(timeout: 5))
        browser.tap()
        XCTAssertTrue(app.textFields["web.address"].waitForExistence(timeout: 5))
    }

    func testBrowserFromDrawer() throws {
        guard let url = ProcessInfo.processInfo.environment["HIYOUNG_TEST_ORIGIN"],
              URL(string: url)?.host() == "127.0.0.1" else { throw XCTSkip("Requires loopback fixture") }
        let app = launch()
        XCTAssertTrue(app.buttons["drawer.open"].waitForExistence(timeout: 15))
        app.buttons["drawer.open"].tap()
        app.buttons["drawer.browser"].tap()
        let address = app.textFields["web.address"]
        XCTAssertTrue(address.waitForExistence(timeout: 6))
        capture("BrowserStart", in: app)
        address.tap()
        if app.buttons["清空"].firstMatch.exists { app.buttons["清空"].firstMatch.tap() }
        address.typeText(url + "/browser-fixture")
        app.buttons["web.go"].tap()
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.webViews.staticTexts["Orchids bloom in spring."].firstMatch.waitForExistence(timeout: 15))
        capture("BrowserPage", in: app)
        app.buttons["web.float"].tap()
        XCTAssertTrue(app.buttons["task.expand"].waitForExistence(timeout:5))
        capture("FloatingWeb", in:app)
        app.buttons["task.minimize"].tap()
        XCTAssertTrue(app.buttons["task.restore"].waitForExistence(timeout:4))
        app.buttons["task.restore"].tap()
        app.buttons["task.expand"].tap()
        XCTAssertTrue(app.webViews.staticTexts["Orchids bloom in spring."].firstMatch.waitForExistence(timeout: 6))
        app.buttons["web.ask"].tap()
        XCTAssertTrue(app.textViews["web.question"].firstMatch.waitForExistence(timeout: 4) || app.textFields["web.question"].firstMatch.exists)
        capture("BrowserQuestion", in: app)
        app.buttons["完成"].firstMatch.tap()
        app.buttons["web.tabs"].tap()
        XCTAssertTrue(app.buttons["web.newTab"].waitForExistence(timeout: 4))
        app.buttons["web.newTab"].tap()
        XCTAssertTrue(app.buttons["web.tabs"].waitForExistence(timeout: 4))
        XCTAssertFalse(app.webViews.firstMatch.exists)
    }

    private func openModelActions(in app: XCUIApplication, model: String) {
        XCTAssertFalse(app.buttons["composer.model"].exists)
        XCTAssertFalse(app.buttons["composer.effort"].exists)
        XCTAssertFalse(app.buttons["chat.sync"].exists)
        XCTAssertTrue(app.buttons["composer.pet"].isHittable)
        app.buttons["添加附件"].firstMatch.tap()
        let choice = app.buttons["composer.model"]
        XCTAssertTrue(choice.waitForExistence(timeout: 4))
        XCTAssertTrue(choice.label.contains(model) || (choice.value as? String)?.contains(model) == true, choice.debugDescription)
    }

    func testComposerPetFollowsTheFieldAndDragsWithoutChangingDraft() {
        let app = launch()
        let composer = app.descendants(matching: .any)["composer"].firstMatch
        let pet = app.buttons["composer.pet"]
        XCTAssertTrue(pet.waitForExistence(timeout: 15))
        XCTAssertLessThan(pet.frame.maxY, composer.frame.minY + 1)
        XCTAssertEqual(pet.frame.midX, 14 + (app.frame.width - 28) / 4, accuracy: 2)
        capture("PetHome", in: app)
        let original = pet.frame
        let target = app.coordinate(withNormalizedOffset: CGVector(dx: 0.73, dy: original.midY / app.frame.height))
        pet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 0.2, thenDragTo: target)
        XCTAssertGreaterThan(pet.frame.midX, app.frame.width / 2)
        composer.tap()
        let draft = "One line of text followed by more words to wrap across multiple lines in the composer."
        composer.typeText(draft)
        XCTAssertLessThan(pet.frame.maxY, composer.frame.minY + 1)
        XCTAssertLessThan(pet.frame.midY, original.midY)
        pet.tap()
        XCTAssertEqual(composer.value as? String, draft)
        XCTAssertGreaterThan(pet.frame.midX, app.frame.width / 2)
        capture("PetDraft", in: app)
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
        let saved = app.buttons["drawer.saved"]
        let plans = app.buttons["drawer.plans"]
        let more = app.buttons["drawer.more"]
        XCTAssertTrue(saved.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["drawer.channels"].exists)
        XCTAssertLessThan(app.buttons["drawer.browser"].frame.midY, saved.frame.midY)
        XCTAssertFalse(app.buttons["drawer.history"].exists)
        XCTAssertLessThan(app.buttons["drawer.files"].frame.midY, more.frame.midY)
        XCTAssertFalse(app.buttons["drawer.account"].exists)
        XCTAssertFalse(app.buttons["drawer.models"].exists)
        XCTAssertLessThan(saved.frame.midY, plans.frame.midY)
        XCTAssertLessThan(plans.frame.midY, more.frame.midY)
        XCTAssertTrue(plans.label.contains("定时任务"))
        capture("Menu", in: app)
        more.tap()
        let files = app.buttons["drawer.files"]
        let teach = app.buttons["drawer.teach"]
        XCTAssertTrue(files.waitForExistence(timeout: 3))
        XCTAssertLessThan(files.frame.midY, teach.frame.midY)
        XCTAssertTrue(teach.label.contains("教教豌豆"))
        let project = app.buttons["drawer.project"]
        XCTAssertLessThan(teach.frame.midY, project.frame.midY)
        capture("DrawerMore", in: app)
        project.tap()
        XCTAssertTrue(app.alerts["新建项目"].waitForExistence(timeout: 3))
        app.alerts.buttons["取消"].tap()
        more.tap()
        app.textFields["historySearch"].tap()
        XCTAssertTrue(app.buttons["取消"].firstMatch.waitForExistence(timeout: 3))
        XCTAssertFalse(more.exists)
        app.buttons["取消"].firstMatch.tap()
        XCTAssertTrue(more.waitForExistence(timeout: 3))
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
        openSetting("settings.models", in: app)
        let base = app.textFields["personal.base"]
        XCTAssertTrue(base.waitForExistence(timeout: 5))
        base.tap()
        base.typeText(url + "/v1")
        let model = app.textFields["personal.model"]
        model.tap()
        model.typeText("test-model")
        let profile = app.textFields["personal.profileName"]
        profile.tap()
        // Submit the single-line field before scrolling to the actions below it.
        profile.typeText("Test Lab\n")
        let test = app.buttons["personal.test"]
        if !test.isHittable { app.swipeUp() }
        test.tap()
        let result = app.staticTexts["personal.testResult"]
        XCTAssertTrue(result.waitForExistence(timeout: 8))
        XCTAssertTrue(result.label.contains("连接成功"), result.label)
        capture("ModelProbe", in: app)
        let picker = app.descendants(matching: .any)["personal.effort"].firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 3))
        picker.tap()
        let high = app.buttons["高"].firstMatch
        XCTAssertTrue(high.waitForExistence(timeout: 3))
        high.tap()
        capture("PersonalSettings", in: app)
        let save = app.buttons["保存并使用"]
        if !save.exists || !save.isHittable { app.swipeUp() }
        XCTAssertTrue(save.waitForExistence(timeout: 4))
        save.tap()
        let field = app.descendants(matching: .any)["composer"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let shortcut = app.buttons["composer.effort"]
        capture("PersonalComposer", in: app)
        func checkEffort(_ label: String) {
            openModelActions(in: app, model: "test-model")
            XCTAssertTrue(shortcut.label.contains(label) || (shortcut.value as? String) == label, shortcut.debugDescription)
        }
        checkEffort("高")
        shortcut.tap()
        XCTAssertTrue(app.buttons["极高"].firstMatch.waitForExistence(timeout: 3))
        capture("EffortMenu", in: app)
        app.buttons["极高"].firstMatch.tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        checkEffort("极高")
        shortcut.tap()
        app.buttons["默认"].firstMatch.tap()
        checkEffort("默认")
        app.buttons["composer.model"].tap()
        XCTAssertTrue(app.textFields["personal.model"].waitForExistence(timeout: 5))
        app.buttons["完成"].firstMatch.tap()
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
        try checkBrowserTask(in: app, origin: url)
        input.tap()
        input.typeText("phone-probe-review")
        app.buttons["添加附件"].firstMatch.tap()
        let tools = app.buttons["本机工具"].firstMatch
        XCTAssertTrue(tools.waitForExistence(timeout: 4))
        tools.tap()
        let send = app.buttons["phone.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        capture("PhoneToolsDraft", in: app)
        send.tap()
        let decline = app.buttons["phone.decline"]
        XCTAssertTrue(decline.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["Local review sample"].exists)
        capture("PhoneReview", in: app)
        decline.tap()
        XCTAssertTrue(app.staticTexts["已拒绝本机操作。"].firstMatch.waitForExistence(timeout: 8))
    }

    private func checkBrowserTask(in app: XCUIApplication, origin: String) throws {
        let input = app.descendants(matching: .any)["composer"].firstMatch
        input.tap()
        input.typeText("browser-probe orchid " + origin + "/agent-search")
        app.buttons["send"].tap()
        XCTAssertTrue(app.buttons["task.assist"].waitForExistence(timeout: 10))
        capture("AgentBrowser", in: app)
        XCTAssertTrue(app.staticTexts["已查到兰花编号 731。"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["task.restore"].waitForExistence(timeout: 5))
        app.buttons["task.restore"].tap()
        XCTAssertTrue(app.webViews.staticTexts["Orchid result 731"].firstMatch.waitForExistence(timeout: 6))
        app.buttons["task.close"].tap()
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
        openSetting("settings.account", in: app)
        XCTAssertTrue(app.buttons["enterprise.signin"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.staticTexts["企业服务地址"].exists)
        XCTAssertFalse(app.textFields["enterprise.address"].exists)
        app.buttons["enterprise.signin"].tap()
        let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let consent = system.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Continue", "继续", "繼續"])).firstMatch
        if consent.waitForExistence(timeout: 4) { consent.tap() }
        let handoff = ProcessInfo.processInfo.environment["WAN_MANUAL_AUTH_UI"]
        if handoff == "1" || handoff == "link" {
            let link = app.links["Return to Client"]
            XCTAssertTrue(link.waitForExistence(timeout: 40))
            link.tap()
            if handoff == "link" {
                XCTAssertTrue(app.staticTexts["模拟器测试"].waitForExistence(timeout: 10))
                return
            }
            let input = app.secureTextFields["enterprise.code"]
            XCTAssertTrue(input.waitForExistence(timeout: 5))
            input.tap()
            input.typeText(String(repeating: "a", count: 43))
            app.buttons["enterprise.redeem"].tap()
            XCTAssertTrue(app.staticTexts["模拟器测试"].waitForExistence(timeout: 10))
            return
        }
        // A cold Safari process can take more than 20 seconds on a fresh simulator.
        XCTAssertTrue(app.staticTexts["模拟器测试"].waitForExistence(timeout: 45))
        if ProcessInfo.processInfo.environment["WAN_LOGIN_ONLY"] == "1" { return }
        app.buttons["完成"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        if ProcessInfo.processInfo.environment["WAN_TEST_CLOUD_UI"] == "1" {
            openSetting("settings.devices", in: app)
            let window = app.buttons["devices.window"]
            XCTAssertTrue(window.waitForExistence(timeout: 6))
            window.tap()
            let urlField=app.textFields["window.url"]
            XCTAssertTrue(urlField.waitForExistence(timeout: 5))
            capture("WindowSources",in:app)
            urlField.tap()
            urlField.typeText("https://docs.example.org/\n")
            let open=app.buttons["window.cloud"]
            if !open.isHittable {app.collectionViews.firstMatch.swipeUp()}
            open.tap()
            app.alerts.buttons["打开"].tap()
            let take=app.buttons["window.control"]
            XCTAssertTrue(take.waitForExistence(timeout:15))
            let text=app.buttons["切换正文"]
            XCTAssertTrue(text.waitForExistence(timeout:20))
            capture("WindowCloud",in:app)
            text.tap()
            XCTAssertTrue(app.staticTexts["Orchid Lab"].waitForExistence(timeout:4))
            app.buttons["window.summary"].tap()
            XCTAssertTrue(app.alerts.buttons["总结"].waitForExistence(timeout:4))
            app.alerts.buttons["取消"].tap()
            text.tap()
            take.tap()
            app.alerts.buttons["确认"].tap()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format:"label == %@","交还控制")).firstMatch.waitForExistence(timeout:8))
            app.buttons["task.expand"].tap()
            capture("WindowControl",in:app)
            app.buttons["task.close"].tap()
            XCTAssertTrue(button.waitForExistence(timeout:5))
            button.tap()
        }
        openSetting("settings.channels", in: app)
        XCTAssertTrue(app.buttons["channel.feishu.cloud"].waitForExistence(timeout: 5))
        app.buttons["channel.feishu.cloud"].tap()
        let task = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "汇总本周交付的文件数量")).firstMatch
        XCTAssertTrue(task.waitForExistence(timeout: 10))
        capture("FeishuOverview", in: app)
        task.tap()
        XCTAssertTrue(app.buttons["仅补发结果"].waitForExistence(timeout: 5))
        capture("FeishuDelivery", in: app)
        app.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["消息渠道"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["完成"].waitForExistence(timeout: 5))
        app.buttons["完成"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(app.buttons["drawer.history"].waitForExistence(timeout: 3))
        XCTAssertLessThan(app.buttons["drawer.history"].frame.midY, app.buttons["drawer.browser"].frame.midY)
        capture("SyncedDrawer", in: app)
        openSetting("settings.models", in: app)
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
        capture("EnterpriseComposer", in: app)
        openModelActions(in: app, model: "测试推理")
        capture("EnterpriseModelMenu", in: app)
        app.buttons["composer.effort"].tap()
        XCTAssertTrue(app.buttons["高"].firstMatch.waitForExistence(timeout: 4))
        app.buttons["默认"].firstMatch.tap()
        app.buttons["更多"].firstMatch.tap()
        let sync = app.buttons["chat.sync"]
        XCTAssertTrue(sync.waitForExistence(timeout: 4))
        XCTAssertTrue(sync.label.contains("企业同步"))
        capture("EnterpriseSyncMenu", in: app)
        sync.tap()
        XCTAssertTrue(app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "草稿不会同步")).firstMatch.waitForExistence(timeout: 4))
        app.alerts.buttons["知道了"].tap()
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
        input.typeText("/task")
        app.buttons["send"].tap()
        XCTAssertTrue(app.buttons["新建计划"].waitForExistence(timeout: 6))
        capture("CardMenu", in: app)
        app.buttons["新建计划"].tap()
        let scheduleInput = app.descendants(matching: .any)["dialogue.input"].firstMatch
        XCTAssertTrue(scheduleInput.waitForExistence(timeout: 5))
        scheduleInput.tap()
        scheduleInput.typeText("9")
        app.buttons["dialogue.submit"].tap()
        XCTAssertTrue(app.buttons["09:00"].waitForExistence(timeout: 5))
        capture("CardTime", in: app)
        app.buttons["09:00"].tap()
        XCTAssertTrue(app.buttons["确认启用"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["整理日报"].exists)
        XCTAssertTrue(app.staticTexts["09:00"].exists)
        XCTAssertTrue(app.staticTexts["下次执行 12月22日 · 北京时间"].exists)
        XCTAssertTrue(app.staticTexts["本人飞书私聊"].exists)
        XCTAssertTrue(app.buttons["确认启用"].isHittable)
        capture("ChatPlanPreview", in: app)
        app.buttons["确认启用"].tap()
        XCTAssertTrue(app.staticTexts["计划已启用"].waitForExistence(timeout: 6))
        app.buttons["dialogue.close"].tap()
        input.tap()
        input.typeText("/task review")
        app.buttons["send"].tap()
        XCTAssertTrue(app.buttons["确认执行"].waitForExistence(timeout: 6))
        XCTAssertFalse(app.staticTexts["旧版摘要"].exists)
        capture("CardReview", in: app)
        app.buttons["确认执行"].tap()
        XCTAssertTrue(app.buttons["仅补发结果"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.staticTexts["执行成功"].exists)
        XCTAssertTrue(app.staticTexts["投递失败"].exists)
        XCTAssertTrue(app.buttons["result.txt"].exists)
        capture("CardDeliveryFailure", in: app)
        app.buttons["仅补发结果"].tap()
        XCTAssertTrue(app.staticTexts["已发送至本人飞书私聊"].waitForExistence(timeout: 6))
        let expandResult = app.buttons["dialogue.result.expand"]
        XCTAssertTrue(expandResult.waitForExistence(timeout: 5))
        expandResult.tap()
        capture("CardDelivered", in: app)
        expandResult.tap()
        app.buttons["dialogue.close"].tap()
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
        input.tap()
        input.typeText("I prefer tea")
        app.buttons["send"].tap()
        let undo = app.buttons["memory.undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 10))
        capture("MemoryUpdate", in: app)
        undo.tap()
        XCTAssertTrue(undo.waitForNonExistence(timeout: 4))
        app.buttons["chat.new"].tap()
        input.tap()
        input.typeText("markdown")
        app.buttons["send"].tap()
        let copy = app.buttons["code.copy"]
        XCTAssertTrue(copy.waitForExistence(timeout: 8))
        XCTAssertTrue(app.staticTexts["准备材料"].exists)
        copy.tap()
        capture("Markdown", in: app)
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
        openSetting("settings.account", in: app)
        XCTAssertTrue(app.staticTexts["模拟器测试"].waitForExistence(timeout: 3))
        app.buttons["enterprise.signout"].tap()
        app.alerts.buttons["退出"].tap()
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        button.tap()
        XCTAssertTrue(app.buttons["drawer.saved"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["drawer.history"].exists)
        XCTAssertFalse(desktop.exists)
    }
}
