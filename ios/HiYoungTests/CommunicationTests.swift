import WebKit
import XCTest

@testable import WanDot

final class CommunicationTests: XCTestCase {
    @MainActor func testSocketModeAckAndDiscordHeartbeat() async throws {
        let origin = try IntegrationTests.fixture()
        let wire = ChannelWire()
        for platform in [MessagePlatform.discord, .slack] {
            let bot = ChannelBinding(platform: platform, token: "unit-only", botID: "123", team: "team", owner: "42", room: "43")
            var parts = try XCTUnwrap(URLComponents(url: origin, resolvingAgainstBaseURL: false))
            parts.scheme = "ws"
            parts.path = "/mock-" + platform.rawValue
            let socket = wire.http.urlSession.webSocketTask(with: try XCTUnwrap(parts.url))
            var ready = false
            var received = [ChannelEvent]()
            do {
                try await wire.receive(bot, socket: socket, ready: { ready = true }, consume: { received.append($0) })
                XCTFail("Expected reconnect request")
            } catch ChannelFailure.disconnected {}
            XCTAssertTrue(ready)
            XCTAssertEqual(received.count, 1)
            XCTAssertTrue(bot.permits(try XCTUnwrap(received.first)))
            XCTAssertEqual(received.first?.text, "clinic")
        }
    }

    func testAddressBarAndUnsafeSchemes() throws {
        let engine = WebEngine.defaults[0]
        XCTAssertEqual(engine.resolve("example.org/news")?.absoluteString, "https://example.org/news")
        XCTAssertEqual(engine.resolve("localhost:8765/path")?.host(), "localhost")
        let query = try XCTUnwrap(engine.resolve("茶 & coffee #1"))
        XCTAssertEqual(URLComponents(url: query, resolvingAgainstBaseURL: false)?.queryItems?.first?.value, "茶 & coffee #1")
        for value in [
            "javascript:alert(1)", "file:///tmp/secret", "https://name:secret@host.test", "data:text/html,test",
            "ftp://example.com", "",
        ] {
            XCTAssertNil(engine.resolve(value), value)
        }
        XCTAssertTrue(WebEngine(name: "Test", template: "https://search.test/?q={query}").valid)
        XCTAssertFalse(WebEngine(name: "Test", template: "https://{query}.test/").valid)
        XCTAssertFalse(WebEngine(name: "Test", template: "http://example.org/{query}").valid)
        XCTAssertFalse(WebEngine(name: "Test", template: "https://example.org/{query}/{query}").valid)
    }

    @MainActor func testBrowserHistoryTabsAndOwnerSeparation() async throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let browser = WebBrowser(directory: root, owner: "one")
        let page = WebLink(title: "Example", url: URL(string: "https://example.org/")!)
        browser.library.record(page)
        browser.library.record(page)
        browser.library.bookmarks = [page]
        browser.library.favorites = [page]
        browser.current?.link = page
        browser.syncTabs()
        let other = WebBrowser(directory: root, owner: "two")
        XCTAssertTrue(other.library.history.isEmpty)
        XCTAssertNotEqual(browser.library.storeID, other.library.storeID)
        let restored = WebBrowser(directory: root, owner: "one")
        XCTAssertEqual(restored.library.storeID, browser.library.storeID)
        XCTAssertEqual(restored.library.history.count, 1)
        XCTAssertEqual(restored.current?.link?.url, page.url)
        restored.newTab()
        XCTAssertEqual(restored.tabs.count, 2)
        let withBlank = WebBrowser(directory: root, owner: "one")
        XCTAssertEqual(withBlank.tabs.count, 2)
        XCTAssertEqual(withBlank.current?.id, restored.current?.id)
        XCTAssertNil(withBlank.current?.link)
        restored.close(try XCTUnwrap(restored.current))
        XCTAssertEqual(restored.current?.link?.url, page.url)
        await restored.clear(siteData: true)
        XCTAssertTrue(restored.library.history.isEmpty)
        XCTAssertNil(restored.current?.link)
        XCTAssertEqual(restored.library.bookmarks.first, page)
        XCTAssertEqual(restored.library.favorites.first, page)
    }

    @MainActor func testLiveWebKitExtractionDownloadAndModel() async throws {
        let origin = try IntegrationTests.fixture()
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = AppStore(directory: root, keychain: Keychain(service: UUID().uuidString))
        try app.guestVault.prepare()
        app.personal = PersonalModel(base: origin.appending(path: "v1"), name: "web-test", key: "", vision: false)
        let browser = app.webBrowser
        browser.visible = true
        let tab = try XCTUnwrap(browser.current)
        tab.load(origin.appending(path: "browser-fixture"))
        for _ in 0..<300 where browser.library.history.first?.title != "Orchid Lab" {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(tab.link?.title, "Orchid Lab")
        let content = try await tab.text(selectionOnly: false)
        XCTAssertTrue(content.contains("Orchids bloom"))
        XCTAssertFalse(content.contains("hidden-input"))
        let web = try XCTUnwrap(tab.web)
        _ = try await web.evaluateJavaScript("window.getSelection().selectAllChildren(document.querySelector('#answer'))")
        let selection = try await tab.text(selectionOnly: true)
        XCTAssertEqual(selection, "Orchids bloom in spring.")
        let proposed = try await tab.propose("search for orchid", using: app)
        XCTAssertEqual(proposed.control.label, "Search flowers")
        let before = try await web.evaluateJavaScript("document.querySelector('input[type=search]').value") as? String
        XCTAssertEqual(before, "")
        try await tab.perform(proposed)
        let after = try await web.evaluateJavaScript("document.querySelector('input[type=search]').value") as? String
        XCTAssertEqual(after, "orchid")
        do {
            try await tab.perform(proposed)
            XCTFail("Replayed page action")
        } catch HiError.interrupted {}
        app.draft.text = "draft preserved"
        let result = try await app.answerExternal(title: "Orchid Lab", text: selection, threadID: nil)
        XCTAssertTrue(result.text.contains("流式联调成功"))
        XCTAssertEqual(app.conversation(result.id)?.lines.count, 2)
        XCTAssertEqual(app.draft.text, "draft preserved")
        _ = try await web.evaluateJavaScript("document.querySelector('a').click()")
        for _ in 0..<150 where browser.library.downloads.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        let entry = try XCTUnwrap(browser.library.downloads.first)
        XCTAssertEqual(try Data(contentsOf: browser.localFile(entry)), Data("orchid".utf8))
        XCTAssertEqual(browser.lastDownload?.id, entry.id)
        browser.deleteDownload(entry)
        XCTAssertTrue(browser.library.downloads.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: browser.localFile(entry).path))
        tab.question = "private draft"
        _ = try await web.evaluateJavaScript("history.pushState({}, '', '/browser-next')")
        for _ in 0..<40 where tab.link?.url.lastPathComponent != "browser-next" { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(tab.link?.url.lastPathComponent, "browser-next")
        XCTAssertTrue(tab.question.isEmpty)
        browser.suspend()
    }

    func testOwnerAndMentionPolicy() throws {
        var bot = ChannelBinding(platform: .telegram, token: "unused", botID: "12", name: "Assistant", owner: "45", room: "45")
        let raw: ChannelJSON = [
            "update_id": 123, "message": ["chat": ["type": "group", "id": -1], "from": ["id": 45], "text": "@Assistant hello"],
        ]
        var event = try XCTUnwrap(ChannelEvent.parse(raw, bot: bot))
        XCTAssertEqual(event.text, "hello")
        XCTAssertFalse(bot.permits(event))
        bot.groups = true
        XCTAssertTrue(bot.permits(event))
        event.sender = "46"
        XCTAssertFalse(bot.permits(event))
        bot.guests = true
        XCTAssertTrue(bot.permits(event))
        event.mentioned = false
        XCTAssertFalse(bot.permits(event))
        event.group = false
        event.room = "45"
        XCTAssertFalse(bot.permits(event))
        event.sender = "45"
        XCTAssertTrue(bot.permits(event))
        bot.enabled = false
        XCTAssertFalse(bot.permits(event))
    }

    func testPairingCommandsMustBePrivateAndExact() {
        var bot = ChannelBinding(platform: .telegram, token: "unused", name: "Assistant")
        var event = ChannelEvent(id: "1", sender: "42", room: "42", text: "/start@Assistant ABC23")
        XCTAssertTrue(event.matches("ABC23", bot: bot))
        XCTAssertFalse(event.matches("", bot: bot))
        event.text = "/start@other ABC23"
        XCTAssertFalse(event.matches("ABC23", bot: bot))
        event.text = "!pair ABC23"
        XCTAssertFalse(event.matches("ABC23", bot: bot))
        bot.platform = .discord
        XCTAssertTrue(event.matches("ABC23", bot: bot))
        event.group = true
        XCTAssertFalse(event.matches("ABC23", bot: bot))
        event.text = "/stop"
        XCTAssertTrue(event.isStop)
    }

    func testSocketAndWeChatEnvelopes() throws {
        var bot = ChannelBinding(platform: .slack, token: "unused", botID: "U1", team: "T1")
        let payload: ChannelJSON = [
            "team_id": "T1", "event": ["type": "app_mention", "channel": "C3", "user": "U4", "text": "<@U1> hello", "ts": "42.2"],
        ]
        let slack = try XCTUnwrap(ChannelEvent.parse(payload, bot: bot))
        XCTAssertTrue(slack.group && slack.mentioned)
        XCTAssertEqual(slack.topic, "42.2")
        bot.team = "T2"
        XCTAssertNil(ChannelEvent.parse(payload, bot: bot))
        bot.platform = .discord
        bot.botID = "2"
        let raw: ChannelJSON = ["id": "44", "channel_id": "33", "guild_id": "22", "author": ["id": "11"], "content": "<@!2> hi"]
        let discord = try XCTUnwrap(ChannelEvent.parse(raw, bot: bot))
        XCTAssertTrue(discord.group && discord.mentioned)
        XCTAssertEqual(discord.text, "hi")
        bot.platform = .wechat
        var wechat: ChannelJSON = [
            "message_id": 42, "from_user_id": "abc", "message_type": 1, "context_token": "context",
            "item_list": [["type": 1, "text_item": ["text": "Hello"]]],
        ]
        let message = try XCTUnwrap(ChannelEvent.parse(wechat, bot: bot))
        XCTAssertEqual(message.id, "42")
        XCTAssertEqual(message.text, "Hello")
        XCTAssertEqual(message.context, "context")
        wechat["group_id"] = "other"
        XCTAssertNil(ChannelEvent.parse(wechat, bot: bot))
    }

    func testMediaAndCredentialDestinations() {
        XCTAssertTrue(ChannelWire.trusted(URL(string: "https://files.slack.com/some")!, domains: ["files.slack.com"]))
        for url in [
            "http://files.slack.com/a", "https://files.slack.com.bad.invalid/", "https://files.slack.com@evil.invalid/",
            "https://files.slack.com:8080/",
        ] {
            XCTAssertFalse(ChannelWire.trusted(URL(string: url)!, domains: ["files.slack.com"]))
        }
        XCTAssertThrowsError(try ChannelWire.imageBytes(Data("not an image".utf8), key: nil))
        XCTAssertEqual(
            ChannelWire.wechatImage(["aeskey": "broken", "media": ["full_url": "https://cdn.weixin.qq.com/a"]]).location, "")
    }
}
