import XCTest
import WebKit
@testable import WanDot

final class BrowserAgentTests: XCTestCase {
    func testDestinationRequiresUserInputAndPublicHTTPS() throws {
        let engine = WebEngine.defaults[0]
        let prompt = "打开百度，搜索北京天气"
        XCTAssertEqual(BrowserAgent.destination("https://www.baidu.com/", prompt: prompt, engine: engine)?.host(), "www.baidu.com")
        XCTAssertNotNil(BrowserAgent.destination("北京天气", prompt: prompt, engine: engine))
        XCTAssertNil(BrowserAgent.destination("unexpected", prompt: prompt, engine: engine))
        for url in ["http://example.org/", "https://127.0.0.1/", "https://192.168.0.1/", "https://foo.local/", "https://example.org:8443/", "file:///tmp/file", "https://user@example.org/"] {
            XCTAssertNil(BrowserAgent.destination(url, prompt: url, engine: engine), url)
        }
    }

    func testResponsesToolParsing() throws {
        var parser = ReplyParser()
        try parser.event(#"{"type":"response.completed","response":{"output":[{"type":"function_call","call_id":"call1","name":"web_browser","arguments":"{}"}]}}"#)
        XCTAssertEqual(parser.orderedToolCalls, [ParsedToolCall(id: "call1", name: BrowserAgent.name, arguments: "{}")])
        XCTAssertEqual(BrowserAgent.definition(responses: true)["name"] as? String, BrowserAgent.name)
    }

    @MainActor func testChatOpensSearchesAnswersAndMinimizes() async throws {
        let origin = try IntegrationTests.fixture()
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        defer { try? FileManager.default.removeItem(at: root) }
        let app = AppStore(directory: root, keychain: Keychain(service: UUID().uuidString))
        try app.guestVault.prepare()
        app.communicationActive = true
        app.personal = PersonalModel(base: origin.appending(path: "v1"), name: "test-model", key: "", vision: false)
        let browser = app.webBrowser
        let original = browser.current
        browser.visible = true
        app.draft.text = "browser-probe orchid " + origin.absoluteString + "/agent-search"
        app.send(learn: false)
        await app.replyTask?.value
        XCTAssertNil(app.lastReplyError)
        XCTAssertEqual(app.current?.lines.last?.body.text, "已查到兰花编号 731。")
        XCTAssertEqual(app.current?.lines.count, 2)
        XCTAssertEqual(browser.tabs.count, 2)
        XCTAssertTrue(browser.tabs.first === original)
        XCTAssertEqual(browser.current?.link?.url.path(), "/agent-results")
        XCTAssertTrue(app.taskStage.minimized)
        XCTAssertNil(app.taskStage.agent)
        let completed = browser.current
        app.draft.text = "browser-probe orchid " + origin.absoluteString + "/agent-search"
        app.send(learn: false)
        await app.replyTask?.value
        XCTAssertEqual(app.current?.lines.last?.body.text, "已查到兰花编号 731。")
        XCTAssertTrue(browser.current !== completed)
        XCTAssertTrue(app.taskStage.minimized)
    }

    @MainActor func testUserControlCancelsLateActions() async throws {
        let origin = try IntegrationTests.fixture()
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        defer { try? FileManager.default.removeItem(at: root) }
        let app = AppStore(directory: root, keychain: Keychain(service: UUID().uuidString))
        app.communicationActive = true
        app.generatingID = app.currentID
        app.webBrowser.visible = true
        let url = origin.appending(path: "agent-search").absoluteString
        let agent = BrowserAgent(app: app, job: app.sendGeneration, thread: app.currentID, prompt: "orchid " + url)
        let result = try await agent.call(#"{"action":"open","value":"\#(url)"}"#)
        let page = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(result.text.utf8)) as? [String: Any])
        let id = try XCTUnwrap(page["snapshot"] as? String)
        let controls = try XCTUnwrap(page["controls"] as? [[String: Any]])
        XCTAssertEqual(controls.compactMap { $0["label"] as? String }, ["Search flowers", "Search"])
        app.stopReply()
        let late = try await agent.call(#"{"action":"fill","index":0,"snapshot":"\#(id)","value":"orchid"}"#)
        XCTAssertTrue(late.isError)
        XCTAssertTrue(app.taskStage.visible)
        XCTAssertFalse(app.taskStage.minimized)
        let value = try await app.webBrowser.current?.web?.evaluateJavaScript("document.querySelector('input').value")
        XCTAssertEqual(value as? String, "")
    }
}
