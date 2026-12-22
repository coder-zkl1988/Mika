import Foundation
import XCTest
@testable import WanDot

/// Fail every request within this one URLSession, leaving the simulator's network untouched.
private final class OfflineTransport: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() { client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet)) }
    override func stopLoading() {}
}

/// Set HIYOUNG_TEST_ORIGIN to the local, ephemeral server in Testing/harness_fixture.py.
final class IntegrationTests: XCTestCase {
    @MainActor
    func testDialogueOnlyRoutesExplicitUserCommands() {
        for command in ["每天早上九点整理日报", "飞书任务 整理周报", "我的计划", "异常任务", "每周一 09:30 发布摘要"] {
            XCTAssertTrue(TaskDialogue.matches(command), command)
        }
        for message in ["确认执行", "今天九点开会吗", "请解释飞书任务", "每天九点上班吗？", "飞书任务怎么用", "云端任务\n示例", "大家说我的任务"] {
            XCTAssertFalse(TaskDialogue.matches(message), message)
        }
    }

    @MainActor
    func testFeishuCloudAuthenticatedEndpoints() async throws {
        let api = HarnessAPI()
        let session = try await Self.signIn(api, port: 49738)
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        let app = AppStore(directory: root, keychain: Keychain(service: "FeishuTests." + Identifier.make()),
                           api: api, enterpriseOrigin: session.origin)
        defer { app.leave(revoke: false); try? FileManager.default.removeItem(at: root) }
        app.session = session
        let account: FeishuAccount = try await app.feishu("me")
        XCTAssertTrue(account.bound)
        let tasks: FeishuList<FeishuRecord> = try await app.feishu("tasks")
        let row = try XCTUnwrap(tasks.items.first)
        XCTAssertEqual(row.execution, "succeeded")
        XCTAssertEqual(row.delivery?.can_retry, true)
        let bytes = try await app.feishuFile(row.id, file: XCTUnwrap(row.files?.first))
        XCTAssertEqual(bytes, Data("fixture report".utf8))
        let plan: FeishuRecord = try await app.feishu("plans/preview", body: [
            "text": "weekly", "frequency": "weekly", "zone": "Asia/Shanghai"
        ])
        XCTAssertEqual(plan.state, "draft")
        XCTAssertEqual(plan.preview_id, "v1")
    }

    static func fixture() throws -> URL {
        guard let text = ProcessInfo.processInfo.environment["HIYOUNG_TEST_ORIGIN"],
              let origin = try? Server.address(text), origin.host() == "127.0.0.1" else {
            throw XCTSkip("Requires the simulator loopback fixture")
        }
        return origin
    }

    static func signIn(_ api: HarnessAPI, port: Int = 49677) async throws -> EnterpriseSession {
        let origin = try Self.fixture()
        let verifier = try BrowserLogin.nonce()
        let state = try BrowserLogin.nonce()
        let auth = try await api.authorize(origin: origin, redirect: "http://127.0.0.1:\(port)/dsh/callback",
                                           verifier: verifier, state: state)
        let (_, response) = try await api.http.urlSession.data(from: auth.url)
        let redirect = try XCTUnwrap((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location"))
        let params = try XCTUnwrap(URLComponents(string: redirect)?.queryItems)
        XCTAssertEqual(params.first { $0.name == "state" }?.value, state)
        let ticket = try XCTUnwrap(params.first { $0.name == "identity_ticket" }?.value)
        return try await api.exchange(origin: origin, auth: auth, ticket: ticket, verifier: verifier)
    }

    func testProgressSeparatesActionableWorkFromTransportRetries() {
        var p = ReplyProgress()
        p.record(.start(.attachments))
        XCTAssertEqual(p.activity, .attachments)
        p.record(.finish(.done))
        p.record(.start(.model))
        XCTAssertNil(p.activity)
        XCTAssertFalse(p.hasDetails)
        p.record(.start(.attachments)) // credential refresh replays the request
        XCTAssertEqual(p.steps.map(\.status), [.done, .failed, .running])
        XCTAssertEqual(p.currentSteps.count, 1)
        XCTAssertFalse(p.hasDetails)
        p.record(.finish(.done))
        p.record(.start(.tool("web_search")))
        XCTAssertTrue(p.hasDetails)
        XCTAssertEqual(p.activity, .search)
        p.record(.finish(.done))
        p.record(.start(.tool("unknown_private_id")))
        XCTAssertEqual(p.activity, .processing)
        p.record(.finish(.stopped))
        XCTAssertNil(p.activity)
    }

    @MainActor
    func testUnavailableAttachmentIdentifiesTheFileBeforeRequestingModel() async throws {
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        defer { try? FileManager.default.removeItem(at: root) }
        let app = AppStore(directory: root)
        app.personal = PersonalModel(base: try Self.fixture().appending(path: "v1"), name: "test-model", key: "", vision: false)
        let url = URL.temporaryDirectory.appending(path: Identifier.make() + ".txt")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("sample".utf8).write(to: url)
        app.importFiles([url])
        await app.importTask?.value
        let file = try XCTUnwrap(app.draft.files.first)
        app.guestVault.remove(file, in: app.currentID)
        app.draft.text = "请核对"
        app.send()
        await app.replyTask?.value
        XCTAssertTrue(app.lastReplyError?.contains(file.name) == true)
        XCTAssertEqual(app.replyProgress.steps.map(\.status), [.failed])
        XCTAssertFalse(app.replyProgress.hasDetails)
    }

    @MainActor
    func testPersonalEffortSendAndRetryWithServerDefault() async throws {
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        let keys = Keychain(service: "PersonalTests." + Identifier.make())
        defer {
            try? keys.remove("personal")
            try? FileManager.default.removeItem(at: root)
        }
        let app = AppStore(directory: root, keychain: keys)
        app.start()
        let base = try Self.fixture().appending(path: "v1")
        try app.configurePersonal(base: base.absoluteString, name: "effort-probe", key: "", vision: false, effort: .high)
        app.draft.text = "first"
        app.send()
        await app.replyTask?.value
        XCTAssertNil(app.lastReplyError)
        XCTAssertEqual(app.current?.lines.count, 2)
        app.draft.text = "retry"
        app.send()
        await app.replyTask?.value
        XCTAssertTrue(app.lastReplyError?.contains("默认") == true)
        XCTAssertFalse(app.lastReplyError?.contains("HTTP") == true)
        XCTAssertEqual(app.replyProgress.steps.map(\.status), [.failed])
        XCTAssertEqual(app.current?.lines.count, 3)
        app.setPersonalEffort(.automatic)
        app.retry()
        await app.replyTask?.value
        XCTAssertNil(app.lastReplyError)
        XCTAssertEqual(app.current?.lines.count, 4)
    }

    @MainActor
    func testQuotedSendTracksToolsWithoutSavingToolData() async throws {
        let origin = try Self.fixture()
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        defer { try? FileManager.default.removeItem(at: root) }
        let app = AppStore(directory: root)
        app.personal = PersonalModel(base: origin.appending(path: "v1"), name: "tool-probe", key: "", vision: false)
        let server = MCPServerConfig(name: "Fixture", url: origin.appending(path: "tool-probe-mcp").absoluteString)
        app.workspace.mcpServers = [server]
        await app.testMCPServer(server.id)
        XCTAssertEqual(app.boundMCPTools().count, 2)
        let file = URL.temporaryDirectory.appending(path: Identifier.make() + ".txt")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("local excerpt".utf8).write(to: file)
        app.importFiles([file])
        await app.importTask?.value
        XCTAssertEqual(app.draft.files.count, 1)
        app.draft.quote("预算", from: .assistant)
        app.draft.quotes[0].note = "how much?"
        app.draft.quote("附件:/workspace/inbox/quoted.txt(1 B)", from: .assistant)
        app.draft.text = "请核对"
        app.send()
        await app.replyTask?.value
        XCTAssertNil(app.lastReplyError)
        XCTAssertEqual(app.current?.title, "请核对")
        XCTAssertTrue(app.draft.quotes.isEmpty)
        XCTAssertEqual(app.replyProgress.steps.map(\.kind), [.attachments, .model, .tool("lookup"), .tool("missing"), .model])
        XCTAssertEqual(app.replyProgress.steps.map(\.status), [.done, .done, .done, .failed, .done])
        XCTAssertTrue(app.replyProgress.hasDetails)
        XCTAssertNil(app.replyProgress.activity)
        let saved = try XCTUnwrap(app.guestVault.load().threads.first)
        XCTAssertEqual(saved.messages.count, 2)
        XCTAssertEqual(saved.files.count, 1)
        XCTAssertEqual(saved.messages.first?.text, "> [Quoting your earlier reply]\n> 1. 预算\n>    批注：how much?\n> 2. 附件:/workspace/inbox/quoted.txt(1 B)\n\n请核对")
        XCTAssertEqual(saved.messages.last?.text, "已收到你的消息，流式联调成功。")
    }

    @MainActor
    func testStoppingStreamFreezesProgressAndRetryStartsFresh() async throws {
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        defer { try? FileManager.default.removeItem(at: root) }
        let app = AppStore(directory: root)
        app.personal = PersonalModel(base: try Self.fixture().appending(path: "v1"), name: "stop-probe", key: "", vision: false)
        app.draft.text = "请核对"
        app.send()
        let old = try XCTUnwrap(app.replyTask)
        for _ in 0..<200 where app.streaming.isEmpty && app.generatingID != nil {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertFalse(app.streaming.isEmpty)
        XCTAssertEqual(app.replyProgress.steps.map(\.status), [.running])
        app.stopReply()
        XCTAssertEqual(app.replyProgress.steps.map(\.status), [.stopped])
        XCTAssertEqual(app.lastReplyError, L10n.text("已停止生成", "已停止產生", "Stopped generating"))
        XCTAssertFalse(app.replyProgress.hasDetails)
        XCTAssertTrue(app.streaming.isEmpty)
        XCTAssertNil(app.generatingID)
        XCTAssertEqual(app.current?.messages, [.init(.user, "请核对")])
        app.personal = PersonalModel(base: try Self.fixture().appending(path: "v1"), name: "test-model", key: "", vision: false)
        app.retry()
        await old.value
        await app.replyTask?.value
        XCTAssertNil(app.lastReplyError)
        XCTAssertEqual(app.replyProgress.steps.map(\.status), [.done])
        XCTAssertEqual(app.current?.messages, [.init(.user, "请核对"), .init(.assistant, "已收到你的消息，流式联调成功。")])
    }

    func testCatalogRefreshAndBothStreamingProtocols() async throws {
        let api = HarnessAPI()
        let initial = try await Self.signIn(api)
        let session = try await api.refresh(initial)
        XCTAssertEqual(session.owner, initial.owner)
        let list = try await api.models(session)
        XCTAssertEqual(list.map(\.responses), [false,true])
        var thread = Conversation(title: "聊天请求", cloud: true)
        thread.lines = [ChatLine(body: .init(.user,"你好"))]
        for model in list {
            let target = ChatTarget(base: Server.api(session.origin), token:session.access, model:model, effort:"high")
            let output = try await ChatService().reply(to:thread, target:target, vault: Vault(owner:initial.owner)) { _ in }
            XCTAssertEqual(output.text, "已收到你的消息，流式联调成功。")
            XCTAssertEqual(output.usage, TokenUsage(input:12, output:9))
        }
        try await api.logout(session)
    }

    func testFileRoundTripPageConflictDeletionAndOfflineRetention() async throws {
        let api = HarnessAPI()
        let session = try await Self.signIn(api)
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        let phone = Vault(root: root, owner:"phone")
        let computer = Vault(root: root, owner:"computer")
        defer { try? FileManager.default.removeItem(at: root) }
        try phone.prepare()
        var local = Conversation(title:"双端附件", cloud:true)
        let source = root.appending(path:"会议记录.txt")
        let bytes = Data("原创附件内容".utf8)
        try bytes.write(to:source)
        let file = try await phone.store(source, as: source.lastPathComponent, in: local.id)
        let quotes = [ChatQuote(from: .assistant, text: "预算", note: "how much?"),
                      ChatQuote(from: .assistant, text: "附件:/workspace/inbox/quoted.txt(1 B)")]
        local.lines = [ChatLine(body:.init(.user, ChatQuote.compose(quotes, words: "请核对"), files:[file]))]
        guard case .missing(let need) = try await api.send(local, session:session) else {
            return XCTFail("Expected missing file handshake")
        }
        XCTAssertEqual(need, [file.sha256])
        try await api.upload(file, thread:local, vault:phone, session:session)
        guard case .saved(let saved) = try await api.send(local, session:session) else { return XCTFail("Could not save") }
        var lib = Library(threads:[local])
        _ = lib.acknowledge(local, saved:saved)
        var other = Library()
        while true {
            let page = try await api.history(session, after:other.cursor)
            for item in page.items { _ = try other.merge(item) }
            other.cursor = page.next
            if !page.more { break }
        }
        let replica = try XCTUnwrap(other.threads.first { $0.remoteID == saved.id })
        XCTAssertEqual(replica.messages, local.messages)
        XCTAssertEqual(replica.files, [file])
        let parsed = ChatQuote.parse(try XCTUnwrap(replica.messages.first).text)
        XCTAssertEqual(parsed.words, "请核对")
        XCTAssertEqual(parsed.items.map(\.text), quotes.map(\.text))
        XCTAssertEqual(parsed.items.map(\.note), ["how much?", ""])
        try await api.download(file, remote:saved.id, local:replica.id, vault:computer, session:session)
        let cached = try await computer.validFile(file, in:replica.id)
        XCTAssertEqual(try Data(contentsOf:cached),bytes)
        let exported = root.appending(path:"另存.txt")
        try FileManager.default.copyItem(at:cached,to:exported)
        var revised = replica
        revised.lines.append(ChatLine(body:.init(.assistant,"来自另一台设备")))
        guard case .saved = try await api.send(revised, session:session) else { return XCTFail("Expected revision") }
        var conflict = lib.threads[0]
        conflict.title = "另一处并发编辑"
        conflict.touch()
        guard case .conflict(let latest) = try await api.send(conflict, session:session) else { return XCTFail("Expected conflict") }
        XCTAssertEqual(latest.messages.count, 2)
        var removal = Conversation(remote:latest)
        removal.removing = true
        guard case .saved(let deleted) = try await api.send(removal, session:session) else { return XCTFail("Expected tombstone") }
        _ = try lib.merge(deleted)
        XCTAssertNil(lib.threads[0].remoteID)
        XCTAssertTrue(phone.available(file,in:local.id))
        let purged = try XCTUnwrap(try other.merge(deleted))
        computer.eraseFiles(purged)
        XCTAssertFalse(computer.available(file, in:replica.id))
        XCTAssertEqual(try Data(contentsOf:exported),bytes)
        do {
            try await api.download(file, remote:saved.id, local:replica.id, vault:computer, session:session)
            XCTFail("Deleted cloud file was downloadable")
        } catch { XCTAssertEqual(error as? HiError, .server(404)) }
        try await api.logout(session)
    }

    @MainActor
    func testOfflineColdStartAndPendingRemovalSurviveUntilReconnect() async throws {
        let service = HarnessAPI()
        let account = try await Self.signIn(service)
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        let keys = Keychain(service: "HiYoungTests." + Identifier.make())
        defer {
            try? keys.remove("enterprise")
            try? FileManager.default.removeItem(at: root)
        }
        let vault = Vault(root: root, owner: account.owner)
        try vault.prepare()
        let path = root.appending(path: "离线附件.txt")
        try Data("在飞行模式下查看".utf8).write(to: path)
        var original = Conversation(title: "在手机上创建", cloud: true)
        let file = try await vault.store(path, as: path.lastPathComponent, in: original.id)
        original.lines = [ChatLine(body: .init(.user, "本机记录", files: [file]))]
        try await service.upload(file, thread: original, vault: vault, session: account)
        guard case .saved(let remote) = try await service.send(original, session: account) else { return XCTFail("Expected saved") }
        var data = Library(threads: [original])
        _ = data.acknowledge(original, saved: remote)
        try vault.save(data)
        try keys.write(account, key: "enterprise")
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [OfflineTransport.self]
        let unreachable = HarnessAPI(http: HTTPClient(configuration: configuration))
        let otherBuild = AppStore(directory: root, keychain: keys, api: unreachable)
        otherBuild.start()
        XCTAssertNil(otherBuild.session)
        XCTAssertTrue(otherBuild.all.isEmpty)
        let offline = AppStore(directory: root, keychain: keys, api: unreachable, enterpriseOrigin: account.origin)
        offline.start()
        await offline.loadingTask?.value
        await offline.syncTask?.value
        XCTAssertNotNil(offline.syncError)
        let cached = try XCTUnwrap(offline.all.first)
        offline.open(cached.id)
        XCTAssertEqual(offline.current?.messages, original.messages)
        offline.preview(file, id: cached.id)
        await offline.fileTasks[cached.id + file.sha256]?.value
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(offline.showPreview)), Data("在飞行模式下查看".utf8))
        offline.clearPreview()
        offline.removeCloud(cached)
        await offline.syncTask?.value
        XCTAssertNotNil(offline.syncError)
        XCTAssertEqual(offline.enterprise.pendingCount, 1)
        XCTAssertEqual(offline.current?.messages, original.messages)
        XCTAssertNil(offline.current?.remoteID)
        XCTAssertTrue(vault.available(file, in: cached.id))
        let restored = AppStore(directory: root, keychain: keys, api: service, enterpriseOrigin: account.origin)
        restored.start()
        await restored.loadingTask?.value
        await restored.syncTask?.value
        XCTAssertNil(restored.syncError)
        XCTAssertEqual(restored.enterprise.pendingCount, 0)
        XCTAssertNil(restored.conversation(original.id)?.remoteID)
        XCTAssertEqual(restored.conversation(original.id)?.lines, original.lines)
        XCTAssertTrue(vault.available(file, in: original.id))
        let changes = try await service.history(account, after: remote.revision)
        XCTAssertTrue(changes.items.contains { $0.id == remote.id && $0.deleted })
        restored.leave(revoke: false)
        try await service.logout(account)
    }

    func testOriginalExactlyAtLimitRoundTripsAndOneExtraByteIsRejected() async throws {
        let api = HarnessAPI()
        let session = try await Self.signIn(api)
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        defer { try? FileManager.default.removeItem(at: root) }
        let src = Vault(root: root, owner: "source")
        let dest = Vault(root: root, owner: "download")
        try src.prepare()
        let path = root.appending(path: "原件.bin")
        try Data("WanDot".utf8).write(to: path)
        let handle = try FileHandle(forWritingTo: path)
        defer { try? handle.close() }
        try handle.truncate(atOffset: UInt64(Attachment.maxSize) + 1)
        var thread = Conversation(title: "200 MB 原件", cloud: true)
        do {
            _ = try await src.store(path, as: path.lastPathComponent, in: thread.id)
            XCTFail("The oversized file should not be imported")
        } catch { XCTAssertEqual(error as? HiError, .fileTooLarge) }
        try handle.truncate(atOffset: UInt64(Attachment.maxSize))
        let file = try await src.store(path, as: path.lastPathComponent, in: thread.id)
        XCTAssertEqual(file.size, 209_715_200)
        thread.lines = [ChatLine(body: .init(.user, "归档", files: [file]))]
        guard case .missing = try await api.send(thread, session: session) else { return XCTFail("Expected missing") }
        try await api.upload(file, thread: thread, vault: src, session: session)
        guard case .saved(let saved) = try await api.send(thread, session: session) else { return XCTFail("Expected saved") }
        let localID = Identifier.make()
        try await api.download(file, remote: saved.id, local: localID, vault: dest, session: session)
        let verified = try await dest.validFile(file, in: localID)
        XCTAssertEqual(verified.lastPathComponent, file.sha256)
        var removal = Conversation(remote: saved)
        removal.removing = true
        guard case .saved(let deleted) = try await api.send(removal, session: session) else { return XCTFail("Expected removed") }
        XCTAssertTrue(deleted.deleted)
        try await api.logout(session)
    }

    @MainActor
    func testOldChatsOptInOneAtATimeAndStayLocalAfterRemoval() async throws {
        let origin = try Self.fixture()
        let service = HarnessAPI()
        let account = try await Self.signIn(service)
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        let keychain = Keychain(service:"HiYoungTests." + Identifier.make())
        let app = AppStore(directory: root, keychain: keychain, api: service)
        defer {
            app.leave(revoke:false)
            try? keychain.remove("personal")
            try? FileManager.default.removeItem(at:root)
        }
        app.start()
        try app.configurePersonal(base: origin.appending(path:"v1").absoluteString, name:"test-model", key:"", vision:false)
        let path = root.appending(path:"个人记录.txt")
        try app.guestVault.prepare()
        try Data("本机附件".utf8).write(to:path)
        app.draft.text = "第一条本机会话"
        app.importFiles([path])
        await app.importTask?.value
        XCTAssertEqual(app.draft.files.count, 1)
        app.send()
        await app.replyTask?.value
        let first = try XCTUnwrap(app.current)
        XCTAssertEqual(first.messages.last?.text, "已收到你的消息，流式联调成功。")
        XCTAssertNil(first.remoteID)
        app.newChat()
        app.draft.text = "不上传的旧会话"
        app.send()
        await app.replyTask?.value
        let second = try XCTUnwrap(app.current)
        try app.activate(account)
        await app.loadingTask?.value
        await app.syncTask?.value
        XCTAssertTrue(app.guest.threads.allSatisfy { $0.remoteID == nil })
        XCTAssertTrue(app.enterprise.threads.allSatisfy { $0.sourceID == nil })
        app.uploadOld(first)
        await app.fileTasks[first.id]?.value
        await app.syncTask?.value
        XCTAssertNil(app.syncError)
        let copy = try XCTUnwrap(app.enterprise.threads.first { $0.sourceID == first.id })
        XCTAssertTrue(copy.revision > 0)
        XCTAssertEqual(copy.files, first.files)
        XCTAssertFalse(app.enterprise.threads.contains { $0.sourceID == second.id })
        app.removeCloud(copy)
        await app.syncTask?.value
        XCTAssertTrue(app.all.contains { $0.id == first.id })
        XCTAssertTrue(app.guestVault.available(try XCTUnwrap(first.files.first), in: first.id))
        app.newChat()
        app.draft.text = "新企业会话"
        app.send()
        await app.replyTask?.value
        await app.syncTask?.value
        let thread = try XCTUnwrap(app.current)
        XCTAssertEqual(thread.lines.count, 2)
        XCTAssertTrue(thread.hasCloudCopy)
        XCTAssertFalse(thread.pending)
        XCTAssertNil(app.syncError)
        let vault = try XCTUnwrap(app.accountVault)
        XCTAssertTrue(try vault.load().threads.contains { $0.id == thread.id && $0.lines.count == 2 })
        app.removeCloud(thread)
        await app.syncTask?.value
        XCTAssertNil(app.conversation(thread.id)?.remoteID)
        XCTAssertEqual(app.conversation(thread.id)?.lines.count,2)
        app.leave(revoke:false)
        XCTAssertTrue(app.enterprise.threads.isEmpty)
        XCTAssertNil(app.conversation(thread.id))
        XCTAssertNotNil(app.conversation(second.id))
        XCTAssertNil(try keychain.read(EnterpriseSession.self,key:"enterprise"))
        try await service.logout(account)
    }
}

extension IntegrationTests {
    @MainActor func testEnterpriseTicketHandoff() async throws {
        let api = HarnessAPI()
        let origin = try Self.fixture()
        for manual in [true, false] {
            let flow = BrowserLogin()
            let session = try await flow.login(origin: origin, api: api) { auth in
                XCTAssertEqual(auth.mobileURL.fragment, "wandot-ios")
                Task { @MainActor in
                    do {
                        let (_, response) = try await api.http.urlSession.data(from: auth.mobileURL)
                        let location = try XCTUnwrap((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Location"))
                        let parts = try XCTUnwrap(URLComponents(string: location))
                        let code = try XCTUnwrap(parts.queryItems?.first { $0.name == "identity_ticket" }?.value)
                        let query = try XCTUnwrap(parts.percentEncodedQuery)
                        let link = try XCTUnwrap(URL(string: "soyoung://login#" + query))
                        XCTAssertFalse(flow.receive(URL(string: "soyoung://other#" + query)!))
                        XCTAssertFalse(flow.receive(URL(string: "soyoung://login#" + query + "&state=other")!))
                        XCTAssertFalse(flow.receive(URL(string: "soyoung://login?server=https%3A%2F%2Fexample.org")!))
                        XCTAssertFalse(flow.submit(code, authID: "previous"))
                        XCTAssertFalse(flow.submit(location, authID: auth.id))
                        XCTAssertTrue(manual ? flow.submit(" " + code + " ", authID: auth.id) : flow.receive(link))
                        XCTAssertFalse(flow.submit(code, authID: auth.id))
                        XCTAssertFalse(flow.receive(link))
                    } catch {
                        XCTFail("Fixture failed")
                        flow.cancel()
                    }
                }
            }
            XCTAssertEqual(session.name, "模拟器测试")
            try await api.logout(session)
        }
    }
}
