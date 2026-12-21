import XCTest
@testable import WanDot

final class HiYoungTests: XCTestCase {
    func testEnterpriseLoginStaysOnBuildOrigin() throws {
        let test = try Server.address("https://harness.sy.soyoung.com")
        let prod = try Server.address("https://harness.soyoung.com")
        let id = UUID().uuidString
        let path = "/desktop-login?auth_id=" + id
        let alias = "https://harness-test.sy.soyoung.com" + path
        XCTAssertEqual(Server.enterprise, test)
        XCTAssertEqual(try Server.loginPage(origin: test, id: id, advertised: alias).absoluteString, test.absoluteString + path)
        XCTAssertEqual(try Server.loginPage(origin: prod, id: id, advertised: prod.absoluteString + path).host(), prod.host())
        XCTAssertThrowsError(try Server.loginPage(origin: prod, id: id, advertised: alias))
        for bad in [alias + "#x", alias + "&auth_id=" + id, alias + "x", prod.absoluteString + path, "https://other.test" + path] {
            XCTAssertThrowsError(try Server.loginPage(origin: test, id: id, advertised: bad))
        }
    }

    func testPersonalEffortWireFormatAndLegacyConfiguration() throws {
        let legacy = Data(#"{"base":"https://example.org/v1","name":"model","key":"","vision":false}"#.utf8)
        var model = try JSONDecoder().decode(PersonalModel.self, from: legacy)
        XCTAssertEqual(model.effort, .automatic)
        var thread = Conversation(title: "选项测试")
        thread.lines = [ChatLine(body: .init(.user, "测试"))]
        let levels = ["", "none", "minimal", "low", "medium", "high", "xhigh", "max"]
        XCTAssertEqual(PersonalEffort.allCases.map(\.rawValue), levels)
        for raw in levels {
            model.effort = try XCTUnwrap(PersonalEffort(rawValue: raw))
            let target = ChatTarget(base: model.base, token: "", model: model.choice, effort: model.effort.parameter)
            let data = try ChatService().payload(thread, target: target, vault: Vault())
            let body = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            if raw.isEmpty { XCTAssertNil(body["reasoning_effort"]) }
            else { XCTAssertEqual(body["reasoning_effort"] as? String, raw) }
            XCTAssertNil(body["reasoning"])
        }
    }

    @MainActor
    func testPersonalEffortIsolationAndRemoval() throws {
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        let keys = Keychain(service: "EffortTests." + Identifier.make())
        defer {
            try? keys.remove("personal")
            try? FileManager.default.removeItem(at: root)
        }
        let app = AppStore(directory: root, keychain: keys)
        try app.configurePersonal(base: "https://EXAMPLE.org:443/v1/", name: " A ", key: "", vision: false, effort: .high)
        try app.configurePersonal(base: "https://example.org/v1", name: "B", key: "", vision: false, effort: .low)
        try app.configurePersonal(base: "https://other.example.org/v1", name: "A", key: "", vision: true, effort: .max)
        app.setPersonalEffort(.xhigh)
        let restored = AppStore(directory: root, keychain: keys)
        restored.start()
        let config = try XCTUnwrap(restored.personal)
        XCTAssertEqual(config.effort, .xhigh)
        XCTAssertTrue(config.vision)
        let first = try Server.address("https://example.org/v1", allowPath: true)
        XCTAssertEqual(config.effortByModel?[PersonalModel.preferenceKey(first, "A")], "high")
        XCTAssertEqual(config.effortByModel?[PersonalModel.preferenceKey(first, "B")], "low")
        restored.setPersonalEffort(.automatic)
        XCTAssertEqual(restored.personal?.effort, .automatic)
        XCTAssertEqual(restored.personal?.effortByModel?.count, 2)
        restored.removePersonal()
        XCTAssertNil(try keys.read(PersonalModel.self, key: "personal"))
    }

    private let remoteID = String(repeating: "a", count: 32)
    private func remote(_ text: String, _ version: Int64 = 1) -> RemoteThread {
        .init(id: remoteID, revision: version, updated: 100, title: "测试",
              messages: [.init(.user, text)], deleted: false)
    }
    private var removed: RemoteThread {
        .init(id: remoteID, revision: 8, updated: 100, title: "", messages: [], deleted: true)
    }

    @MainActor
    func testUnsentDraftSurvivesNavigationAndStaysSeparateFromChat() {
        let app = AppStore()
        let saved = Conversation(title: "已保存的会话")
        app.guest.threads.append(saved)
        app.draft.text = "第一份草稿"
        let fresh = app.currentID
        app.open(saved.id)
        XCTAssertTrue(app.draft.text.isEmpty)
        app.draft.text = "另一份草稿"
        app.newChat()
        XCTAssertEqual(app.currentID, fresh)
        XCTAssertEqual(app.draft.text, "第一份草稿")
        app.open(saved.id)
        XCTAssertEqual(app.draft.text, "另一份草稿")
    }

    func testApplicationNameMatchesLauncherAndSettings() {
        let info = Bundle.main.infoDictionary
        XCTAssertEqual(info?["CFBundleDisplayName"] as? String, "WanDot")
        XCTAssertEqual(info?["CFBundleName"] as? String, "WanDot")
        XCTAssertEqual(Panel.about.title, L10n.text("关于\(AppName.localized)", "關於\(AppName.localized)", "About \(AppName.localized)"))
    }

    func testSidebarGeometry() {
        XCTAssertEqual(SidebarGeometry.width(393), 290.82, accuracy: 0.01)
        XCTAssertEqual(SidebarGeometry.width(430), 304)
        XCTAssertEqual(SidebarGeometry.width(320), 248)
        XCTAssertEqual(SidebarGeometry.width(240), 176)
    }

    func testServerValidation() throws {
        XCTAssertEqual(try Server.address("https://EXAMPLE.org:443/").absoluteString, "https://example.org")
        for url in ["http://example.org", "https://example.org/login", "https://test@example.org", "https://example.org?other", "https://example.org#part", ""] {
            XCTAssertThrowsError(try Server.address(url))
        }
    }

    func testCatalogMapsCapabilitiesAndFiltersUnknownModels() throws {
        let data = Data(#"{"object":"list","data":[{"id":"bad"},{"id":"soyoung:19","display_name":"模型 A","input_modalities":["text","image"],"capabilities":{"streaming":true,"responses":true},"reasoning":{"efforts":[{"effort":"high"},"high","low"]}}]}"#.utf8)
        let models = try HarnessAPI.decodeModels(data)
        XCTAssertEqual(models.count, 1)
        let model = try XCTUnwrap(models.first)
        XCTAssertTrue(model.vision && model.responses && model.streams)
        XCTAssertEqual(model.efforts, ["high","low"])
    }

    func testBrowserValidatesStateIdentityAndPort() throws {
        let good = "GET /dsh/callback?auth_id=a&state=b&identity_ticket=sample HTTP/1.1\r\nHost: 127.0.0.1:8000\r\n\r\n"
        func parse(_ text: String) -> CallbackResult? {
            BrowserLogin.parse(text, port: 8000, authID: "a", state: "b")
        }
        XCTAssertEqual(parse(good), .approved("sample"))
        for (before, after) in [("state=b", "state=x"),("state=b","state=b&state=b"),("auth_id=a","auth_id=c"),
                                ("8000","8001"),("callback","other"),("GET","POST"),("identity_ticket","unknown")] {
            XCTAssertNil(parse(good.replacingOccurrences(of: before, with: after)))
        }
        XCTAssertEqual(parse(good.replacingOccurrences(of: "identity_ticket=sample", with: "error=access_denied")), .denied)
        XCTAssertEqual(try BrowserLogin.nonce().count, 43)
        XCTAssertNotEqual(try BrowserLogin.nonce(), try BrowserLogin.nonce())
    }

    func testDeltaParserExcludesPrivateReasoning() throws {
        var chat = ReplyParser()
        try chat.event(#"{"choices":[{"delta":{"content":"你","reasoning_content":"内部"}}]}"#)
        try chat.event(#"{"choices":[{"delta":{"content":"好"}}],"usage":{"prompt_tokens":2,"completion_tokens":4}}"#)
        try chat.event("[DONE]")
        XCTAssertEqual(try chat.output().text, "你好")
        XCTAssertEqual(chat.usage, TokenUsage(input: 2, output: 4))
        var response = ReplyParser()
        try response.event(#"{"type":"response.output_text.delta","delta":"结果"}"#)
        try response.event(#"{"type":"response.completed","response":{"output":[{"type":"message","content":[{"text":"结果"}]}]}}"#)
        XCTAssertEqual(try response.output().text, "结果")
        XCTAssertTrue(response.finished)
        XCTAssertThrowsError(try response.event(#"{"type":"response.failed"}"#))
    }

    func testOnlyVisibleFieldsAreSent() throws {
        var thread = Conversation(remote: remote("工作"))
        thread.pinned = true
        thread.model = "本机模型"
        let body = try JSONEncoder().encode(HistoryChange(thread))
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String:Any])
        XCTAssertEqual(Set(fields.keys), ["id","base","deleted","title","messages"])
        let row = try XCTUnwrap((fields["messages"] as? [[String:Any]])?.first)
        XCTAssertEqual(Set(row.keys), ["role","files","text"])
    }

    func testPendingEditForksWithoutLosingEitherVersion() throws {
        var local = Conversation(remote: remote("同步前"))
        local.lines.append(ChatLine(body: .init(.user, "本机新增")))
        local.touch()
        var lib = Library(threads: [local])
        _ = try lib.merge(remote("电脑新增", 2))
        XCTAssertEqual(lib.threads.count, 2)
        XCTAssertEqual(lib.threads.first?.id, local.id)
        XCTAssertTrue(lib.threads[0].pending)
        XCTAssertNotEqual(lib.threads[0].remoteID, remoteID)
        XCTAssertEqual(lib.threads[0].messages.last?.text, "本机新增")
        XCTAssertEqual(lib.threads[1].messages.first?.text, "电脑新增")
    }

    func testAcknowledgementDoesNotClearLaterEdits() {
        let sent = Conversation(remote: remote("原始消息"))
        var changed = sent
        changed.lines.append(ChatLine(body: .init(.assistant, "新回复")))
        changed.touch()
        var lib = Library(threads: [changed])
        _ = lib.acknowledge(sent, saved: remote("原始消息", 4))
        XCTAssertEqual(lib.threads[0].revision, 4)
        XCTAssertTrue(lib.threads[0].pending)
    }

    func testRemoteDeleteRetainsLocalOriginButPurgesReplica() throws {
        var original = Conversation(remote: remote("本地"))
        original.isOriginal = true
        original.removing = true
        let request = try HistoryChange(original)
        XCTAssertTrue(request.deleted)
        XCTAssertEqual(request.messages, [])
        XCTAssertEqual(request.title, "")
        var lib = Library(threads:[original])
        XCTAssertNil(try lib.merge(removed))
        XCTAssertNil(lib.threads.first?.remoteID)
        XCTAssertEqual(lib.threads.first?.messages.first?.text, "本地")
        let replica = Conversation(remote: remote("仅云端"))
        lib.threads = [replica]
        XCTAssertEqual(try lib.merge(removed), replica.id)
        XCTAssertTrue(lib.threads.isEmpty)
    }

    func testRemovalWhileOfflineLeavesOriginalAndQueuesNoPrivateContent() throws {
        var original = Conversation(remote: remote("保留本机记录"))
        original.isOriginal = true
        var lib = Library(threads:[original])
        XCTAssertNil(lib.requestRemoval(original.id))
        XCTAssertEqual(lib.pendingCount, 1)
        XCTAssertNil(lib.threads.first?.remoteID)
        XCTAssertEqual(lib.threads.first?.messages, original.messages)
        let tombstone = try XCTUnwrap(lib.threads.last)
        XCTAssertTrue(tombstone.removing)
        XCTAssertEqual(tombstone.messages, [])
        XCTAssertEqual(tombstone.title, "")
        _ = try lib.merge(removed)
        XCTAssertEqual(lib.pendingCount, 0)
        XCTAssertEqual(lib.threads.count, 1)
    }

    func testRemoteRewritePreservesOriginalAndUsesSeparateLocalID() throws {
        var native = Conversation(remote: remote("原始内容"))
        native.isOriginal = true
        var lib = Library(threads:[native])
        _ = try lib.merge(remote("另一端重写", 2))
        XCTAssertEqual(lib.threads.count, 2)
        XCTAssertNil(lib.threads[0].remoteID)
        XCTAssertEqual(lib.threads[0].messages, native.messages)
        XCTAssertNotEqual(lib.threads[1].id, native.id)
    }

    func testHistoryRejectsBadPagingAndUnsafeAttachments() throws {
        XCTAssertThrowsError(try HistoryPage(items: [remote("A",2), remote("B",1)], next: 1, more: false).validate(after: 0))
        XCTAssertThrowsError(try HistoryPage(items: [], next: 0, more: true).validate(after: 0))
        XCTAssertThrowsError(try HistoryPage(items: [remote("消息")], next: 3, more: false).validate(after: 0))
        let digest = String(repeating:"c",count:64)
        for name in ["..","a/b","a\\b","\n",""] {
            XCTAssertThrowsError(try Attachment(name: name, size: 4, sha256: digest).validate())
        }
        XCTAssertThrowsError(try Attachment(name: "大文件", size: 209_715_201, sha256: digest).validate())
        try Attachment(name: "上限", size: 209_715_200, sha256: digest).validate()
    }

    func testPrivateAndEnterpriseLibrariesStaySeparateOffline() async throws {
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        defer { try? FileManager.default.removeItem(at: root) }
        let personal = Vault(root: root), a = Vault(root: root, owner: "a"), b = Vault(root: root, owner: "b")
        try personal.save(Library(threads:[Conversation(title:"旧对话")]))
        let thread = Conversation(remote: remote("手机上离线查看"))
        try a.save(Library(cursor: 7, threads: [thread]))
        XCTAssertEqual(try a.load().threads.first?.messages.first?.text, "手机上离线查看")
        XCTAssertEqual(try personal.load().threads.first?.title, "旧对话")
        XCTAssertTrue(try b.load().threads.isEmpty)
        let file = root.appending(path: "测试.txt")
        try Data("离线原件".utf8).write(to: file)
        let item = try await a.store(file, as: file.lastPathComponent, in: thread.id)
        XCTAssertTrue(a.available(item, in: thread.id))
        XCTAssertFalse(b.available(item, in: thread.id))
        let saved = try await a.validFile(item, in: thread.id)
        XCTAssertEqual(try Data(contentsOf:saved), try Data(contentsOf:file))
        let altered = Attachment(name: item.name, size: item.size, sha256: String(repeating:"f",count:64))
        do {
            _ = try await a.store(file, as: item.name, in: thread.id, expected: altered)
            XCTFail("Digest mismatch must not be accepted")
        } catch { XCTAssertEqual(error as? HiError, .corruptFile) }
        a.eraseFiles(thread.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath:file.path))
    }
}
