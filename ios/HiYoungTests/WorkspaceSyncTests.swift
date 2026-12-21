import Foundation
import UserNotifications
import XCTest
@testable import WanDot

final class WorkspaceSyncTests: XCTestCase {
    @MainActor
    private func device() throws -> AppStore {
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        let keys = Keychain(service: "WorkspaceTests." + Identifier.make())
        let app = AppStore(directory: root, keychain: keys, enterpriseOrigin: try IntegrationTests.fixture())
        app.start()
        addTeardownBlock {
            for key in ["enterprise", "personal", "personal_profiles", "mcp_tokens", "mcp_headers"] { try? keys.remove(key) }
            try? FileManager.default.removeItem(at: root)
        }
        return app
    }

    @MainActor
    private func connect(_ app: AppStore, port: Int) async throws {
        let account = try await IntegrationTests.signIn(app.api, port: port)
        try app.activate(account)
        await app.loadingTask?.value
        await app.syncTask?.value
        XCTAssertNil(app.modelError)
        XCTAssertNil(app.syncError)
    }

    @MainActor
    private func sync(_ app: AppStore) async {
        app.synchronize()
        await app.syncTask?.value
        XCTAssertNil(app.syncError)
        XCTAssertNil(app.workspaceSyncError)
    }

    func testSharedAndroidFixtureAndInvalidDocuments() async throws {
        let url = try IntegrationTests.fixture().appending(path: "sample-workspace")
        let (bytes, _) = try await HTTPClient.shared.urlSession.data(from: url)
        var doc = try JSONDecoder().decode(WorkspaceVersion.self, from: bytes)
        try doc.validate()
        XCTAssertEqual(doc.data.persona?.base, .crisp)
        XCTAssertEqual(doc.data.threads.first?.projectID, "project-1")
        let encoded = try JSONEncoder().encode(doc)
        XCTAssertEqual(try JSONSerialization.jsonObject(with: encoded) as? NSDictionary,
                       try JSONSerialization.jsonObject(with: bytes) as? NSDictionary)
        var bad = doc
        for markdown in ["No header", "---\nname: other\n---\nDo something", "---\nname: daily-brief\n---\n "] {
            bad.data.skills[0].markdown = markdown
            XCTAssertThrowsError(try bad.validate())
        }
        bad.data.skills[0].markdown = "\u{FEFF}---\r\nname: \"daily-brief\"\r\n---\r\nPlan my day"
        XCTAssertNoThrow(try bad.validate())
        XCTAssertEqual(bad.data.skills[0].materialize().body, "Plan my day")
        bad.data.tasks[0].text = "Bearer abcdefgh1234"
        XCTAssertThrowsError(try bad.validate())
        bad = doc
        bad.data.memories[0].text = "動態碼 1234"
        XCTAssertThrowsError(try bad.validate())
        bad = doc
        bad.data.threads[0].projectID = nil
        bad.data.threads[0].pinned = false
        XCTAssertThrowsError(try bad.validate())
        doc.revision = -1
        XCTAssertThrowsError(try doc.validate())
        doc.revision = 7
        doc.data.memories += doc.data.memories
        XCTAssertThrowsError(try doc.validate())
        doc.data.memories = []
        doc.data.skills[0].id = "../escape"
        XCTAssertThrowsError(try doc.validate())
        doc.data.skills = []
        doc.data.projects.removeAll()
        XCTAssertThrowsError(try doc.validate())
    }

    @MainActor
    func testImportedWorkspaceCanBeEdited() async throws {
        let app = try device()
        defer { app.leave(revoke: false) }
        app.addMemory(kind: .fact, text: "guest only")
        // Standalone simulator runs use the contract example; cross-platform runs require Kotlin's native upload.
        if ProcessInfo.processInfo.environment["HIYOUNG_CROSS_PLATFORM"] != "1" {
            let account = try await IntegrationTests.signIn(app.api, port: 49684)
            let url = try IntegrationTests.fixture().appending(path: "sample-workspace")
            let (bytes, _) = try await app.api.http.urlSession.data(from: url)
            let sample = try JSONDecoder().decode(WorkspaceVersion.self, from: bytes)
            let saved = try await app.api.mobileWorkspace(account, submit: WorkspaceVersion(data: sample.data))
            XCTAssertEqual(saved.status, "saved")
        }
        try await connect(app, port: 49684)
        XCTAssertNil(app.workspaceSyncError)
        XCTAssertEqual(app.enterprise.workspaceBase?.revision, 1)
        XCTAssertEqual(app.workspace.persona.nickname, "Pip")
        XCTAssertEqual(app.workspace.persona.base, .crisp)
        XCTAssertEqual(app.workspace.memories.map(\.text), ["我喜欢喝茶"])
        var note = try XCTUnwrap(app.workspace.memories.first)
        XCTAssertTrue(note.pinned)
        let project = try XCTUnwrap(app.workspace.projects.first)
        XCTAssertEqual(project.name, "Research")
        var task = try XCTUnwrap(app.enterprise.tasks?.first)
        XCTAssertTrue(task.isTemplate)
        var skill = try XCTUnwrap(app.workspace.skills.first)
        XCTAssertEqual(skill.body, "List three priorities.")
        let chat = try XCTUnwrap(app.enterprise.threads.first)
        XCTAssertEqual(chat.remoteID, String(repeating: "a", count: 32))
        XCTAssertEqual(chat.files.first?.name, "联调记录.txt")
        XCTAssertTrue(chat.pinned)
        XCTAssertEqual(chat.projectID, project.id)
        await sync(app)
        XCTAssertEqual(app.enterprise.workspaceBase?.revision, 1)

        var persona = app.workspace.persona
        persona.base = .warm
        app.updatePersona(persona)
        note.text = "我喜欢喝绿茶"
        note.pinned = false
        app.updateMemory(note)
        app.renameProject(id: project.id, name: "Research 研究")
        task.title = "Updated brief"
        task.fillIn = false
        app.saveTasks([task])
        skill.body = "List two priorities."
        skill.enabled = false
        app.addSkill(skill)
        app.update(chat) { $0.pinned = false; $0.archived = true }
        app.rename(chat, title: "Shared meeting")
        await sync(app)
        await sync(app)
        XCTAssertEqual(app.enterprise.workspaceBase?.revision, 2)
        XCTAssertEqual(try app.portableWorkspace(), app.enterprise.workspaceBase?.data)
        app.leave(revoke: false)
        XCTAssertEqual(app.workspace.memories.map(\.text), ["guest only"])
        try await connect(app, port: 49685)
        XCTAssertEqual(app.enterprise.workspaceBase?.revision, 0)
        XCTAssertEqual(try app.portableWorkspace(), MobileWorkspace())
        XCTAssertNotEqual(app.enterprise.threads.first?.title, "Shared meeting")
    }

    @MainActor
    func testTwoDevicesMergeOfflineEditsWithoutSharingLocalData() async throws {
        let first = try device(), second = try device()
        defer { first.leave(revoke: false); second.leave(revoke: false) }
        first.addMemory(kind: .fact, text: "private on first")
        try first.saveMCPServer(.init(name: "Local", url: "https://example.invalid/mcp", enabled: false),
                                token: "local-token", headers: ["X-Api-Key": "local-secret"], retest: false)
        try await connect(first, port: 49680)
        XCTAssertEqual(first.enterprise.workspaceBase?.revision, 0)
        XCTAssertTrue(first.workspace.memories.isEmpty)
        first.updatePersona(.init(nickname: "Pip", base: .crisp))
        first.addMemory(kind: .preference, text: "I like tea")
        first.addMemory(kind: .fact, text: "My password is local only")
        let project = try XCTUnwrap(first.createProject(name: String(repeating: "a", count: 75)))
        XCTAssertEqual(project.name.count, 75)
        first.saveTasks([SavedTask(title: "Round trip", text: "Make a list", fillIn: false)])
        for _ in 0..<2 { first.addSkill(SkillMarkdownParser.parse("# Daily_brief\nPlan today")) }
        let thread = try XCTUnwrap(first.enterprise.threads.first)
        first.update(thread) { $0.pinned = true; $0.projectID = project.id }
        await sync(first)
        let account = try XCTUnwrap(first.session)
        let wire = try await first.api.mobileWorkspace(account)
        XCTAssertEqual(wire.data.skills.count, 2)
        XCTAssertEqual(Set(wire.data.skills.map(\.id)).count, 2)
        XCTAssertEqual(wire.data.memories.map(\.text), ["I like tea"])
        let json = String(decoding: try JSONEncoder().encode(wire), as: UTF8.self)
        for value in ["private on first", "local-secret", "local-token", "example.invalid", "password", "proxyAddress", "usageLedger"] {
            XCTAssertFalse(json.contains(value))
        }
        let zip = try BackupService.exportArchive(app: first, includeSecrets: false)
        let archived = try ZipArchive.decode(zip.data)
        let local = try JSONDecoder().decode(WorkspaceSnapshot.self, from: XCTUnwrap(archived["workspace.json"]))
        XCTAssertEqual(local.memories.map(\.text), ["private on first"])
        XCTAssertTrue(local.skills.isEmpty)
        do {
            _ = try await BackupService.restore(zip.data, mode: .replace, into: first)
            XCTFail("A local restore cannot replace the active account")
        } catch HiError.detail { }
        try await connect(second, port: 49680)
        XCTAssertEqual(try second.portableWorkspace(), wire.data)
        XCTAssertTrue(second.workspace.mcpServers.isEmpty)
        XCTAssertEqual(second.enterprise.threads.first?.projectID, project.id)
        XCTAssertEqual(second.enterprise.threads.first?.pinned, true)
        XCTAssertEqual(second.workspace.persona.nickname, "Pip")
        XCTAssertEqual(second.enterprise.tasks?.first?.title, "Round trip")
        XCTAssertEqual(second.workspace.skills.first?.body, "# Daily_brief\nPlan today")
        XCTAssertEqual(second.enterprise.workspaceBase?.revision, wire.revision)

        // Each client edits its last acknowledged snapshot before learning about the other edit.
        first.addMemory(kind: .fact, text: "From A")
        second.addMemory(kind: .fact, text: "From B")
        await sync(first)
        await sync(second)
        await sync(first)
        XCTAssertEqual(try first.portableWorkspace(), try second.portableWorkspace())
        XCTAssertEqual(Set(second.workspace.memories.map(\.text)), ["I like tea", "From A", "From B"])
        let stale = try await first.api.mobileWorkspace(account, submit: wire)
        XCTAssertEqual(stale.status, "conflict")
        XCTAssertEqual(stale.data, try first.portableWorkspace())
        first.leave(revoke: false)
        XCTAssertEqual(first.workspace.memories.map(\.text), ["private on first"])
        try await connect(first, port: 49681)
        XCTAssertTrue(first.workspace.memories.isEmpty)
        XCTAssertTrue(first.workspace.projects.isEmpty)
        XCTAssertNil(first.enterprise.threads.first?.projectID)
        XCTAssertTrue(first.workspace.persona.isDefault)
        let restart = AppStore(directory: second.directory, keychain: second.keychain, enterpriseOrigin: account.origin)
        restart.start()
        XCTAssertEqual(restart.workspace.memories, second.workspace.memories)
        await restart.loadingTask?.value
        await restart.syncTask?.value
        XCTAssertEqual(restart.enterprise.workspaceBase?.revision, stale.revision)
        restart.leave(revoke: false)
        XCTAssertTrue(restart.workspace.memories.isEmpty)
    }

    @MainActor
    func testThreadFlagsCanArriveBeforeHistoryWithoutBeingErased() async throws {
        let app = try device()
        defer { app.leave(revoke: false) }
        try await connect(app, port: 49686)
        let account = try XCTUnwrap(app.session)
        var late = Conversation(title: "Late arrival", cloud: true)
        late.lines = [ChatLine(body: .init(.user, "Hello"))]
        let id = try XCTUnwrap(late.remoteID)
        let flags = MobileWorkspace.Thread(id: id, pinned: true, archived: true)
        _ = try await app.api.mobileWorkspace(account, submit: WorkspaceVersion(data: .init(threads: [flags])))
        await sync(app)
        app.addMemory(kind: .fact, text: "Saved while the chat is missing")
        await sync(app)
        let before = try await app.api.mobileWorkspace(account)
        XCTAssertEqual(before.data.threads, [flags])
        guard case .saved = try await app.api.send(late, session: account) else { return XCTFail("Missing chat") }
        await sync(app)
        let chat = try XCTUnwrap(app.enterprise.threads.first { $0.remoteID == id })
        XCTAssertTrue(chat.pinned && chat.archived)
        XCTAssertEqual(app.enterprise.workspaceBase?.revision, before.revision)
        app.removeCloud(chat)
        await sync(app)
        XCTAssertEqual(app.enterprise.workspaceBase?.data.threads, [])
    }

    func testConflictPrefersAcceptedEditAndDeletionWins() {
        let note = MemoryItem(kind: .fact, text: "Old")
        let base = MobileWorkspace(memories: [note])
        var first = base, other = base
        first.memories[0].text = "First"
        other.memories[0].text = "Other"
        XCTAssertEqual(MobileWorkspace.merge(base: base, local: first, remote: other), other)
        XCTAssertEqual(MobileWorkspace.merge(base: base, local: first, remote: .init()), .init())
        XCTAssertEqual(MobileWorkspace.merge(base: base, local: .init(), remote: other), .init())
        XCTAssertEqual(MobileWorkspace.merge(base: base, local: first, remote: .init(), inFlight: true), first)
    }

    @MainActor
    func testOldServerStillSyncsChatsAndKeepsAccountWorkLocally() async throws {
        let app = try device()
        defer { app.leave(revoke: false) }
        try await connect(app, port: 49689)
        XCTAssertNotNil(app.workspaceSyncError)
        XCTAssertFalse(app.enterprise.threads.isEmpty)
        app.addMemory(kind: .fact, text: "Only here")
        app.leave(revoke: false)
        XCTAssertTrue(app.workspace.memories.isEmpty)
        try await connect(app, port: 49689)
        XCTAssertEqual(app.workspace.memories.first?.text, "Only here")
    }

    @MainActor
    func testSuccessfulChatLearnsUpdatesForgetsAndCanUndo() async throws {
        let app = try device()
        defer { app.leave(revoke: false) }
        try await connect(app, port: 49682)
        @MainActor func chat(_ text: String) async {
            app.draft.text = text
            app.send()
            await app.replyTask?.value
            await app.memoryTask?.value
            XCTAssertNil(app.lastReplyError)
            XCTAssertNil(app.memoryError)
        }
        await chat("I prefer tea")
        let id = try XCTUnwrap(app.workspace.memories.first?.id)
        XCTAssertEqual(app.memoryUndo?.line, app.current?.lines.last?.id)
        await sync(app)
        XCTAssertEqual(app.enterprise.workspaceBase?.data.memories.first?.text, "I prefer tea")
        app.selectModel(try XCTUnwrap(app.models.last))
        await chat("I prefer green tea")
        XCTAssertEqual(app.workspace.memories.map(\.id), [id])
        XCTAssertEqual(app.workspace.memories.first?.text, "I prefer green tea")
        app.addMemory(kind: .fact, text: "Unrelated")
        app.undoMemoryExtraction()
        XCTAssertEqual(Set(app.workspace.memories.map(\.text)), ["I prefer tea", "Unrelated"])
        await chat("Forget my tea preference")
        XCTAssertEqual(app.workspace.memories.map(\.text), ["Unrelated"])
        app.undoMemoryExtraction()
        await chat("I prefer green tea")
        var edited = try XCTUnwrap(app.workspace.memories.first { $0.id == id })
        edited.text = "Manual change"
        app.updateMemory(edited)
        app.undoMemoryExtraction()
        XCTAssertTrue(app.workspace.memories.contains { $0.text == "Manual change" })
        app.setAutoRemember(false)
        await chat("我喜欢喝茶")
        XCTAssertNil(app.memoryTask)
        XCTAssertEqual(app.workspace.memories.count, 2)
        app.setAutoRemember(true)
        app.draft.text = "我喜欢喝茶"
        app.send()
        await app.replyTask?.value
        let pending = try XCTUnwrap(app.memoryTask)
        app.leave(revoke: false)
        await pending.value
        XCTAssertTrue(app.workspace.memories.isEmpty)
        XCTAssertNil(app.memoryUndo)
    }

    #if targetEnvironment(simulator)
    @MainActor
    func testDisposableNotificationAuthorization() async throws {
        guard Bundle.main.bundleIdentifier == "com.hiyoung.harness.ios.qa" else {
            throw XCTSkip("Only the temporary simulator app may register provisional notifications")
        }
        let center = UNUserNotificationCenter.current()
        let granted = try await center.requestAuthorization(options: [.alert, .sound, .provisional])
        XCTAssertTrue(granted)
        let settings = await center.notificationSettings()
        XCTAssertTrue([.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus))
    }

    @MainActor
    func testAccountReminderIsScheduledAndRemovedAtSignOut() async throws {
        let app = try device()
        guard Bundle.main.bundleIdentifier?.hasSuffix(".qa") == true else { throw XCTSkip("Requires disposable test app") }
        defer { app.leave(revoke: false) }
        let center = UNUserNotificationCenter.current()
        let granted = try await center.requestAuthorization(options: [.alert, .sound, .provisional])
        XCTAssertTrue(granted)
        try await connect(app, port: 49687)
        let owner = try XCTUnwrap(app.session?.owner)
        let plan = PlanItem(title: "Check-in", prompt: "Check the agenda", schedule: .once)
        app.savePlan(plan)
        await PlanScheduler.shared.refresh?.value
        XCTAssertNil(app.planReminderError)
        let pending = await center.pendingNotificationRequests()
        let request = try XCTUnwrap(pending.first { $0.content.userInfo["planID"] as? String == plan.id })
        XCTAssertEqual(request.content.userInfo["owner"] as? String, owner)
        XCTAssertNotNil((request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate())
        app.leave(revoke: false)
        await PlanScheduler.shared.refresh?.value
        let remaining = await center.pendingNotificationRequests()
        XCTAssertFalse(remaining.contains { $0.identifier == request.identifier })
    }
    #endif

    @MainActor
    func testReminderFromAnotherAccountOrDisabledPlanCannotSend() async throws {
        let app = try device()
        defer { app.leave(revoke: false) }
        try await connect(app, port: 49683)
        let plan = PlanItem(title: "Daily", prompt: "I prefer tea", schedule: .once)
        app.workspace.plans = [plan]
        let owner = try XCTUnwrap(app.session?.owner)
        app.triggerScheduledPlan(plan.id, owner: "guest")
        XCTAssertNil(app.replyTask)
        app.workspace.plans[0].enabled = false
        app.triggerScheduledPlan(plan.id, owner: owner)
        XCTAssertNil(app.replyTask)
        app.workspace.plans[0].enabled = true
        app.triggerScheduledPlan(plan.id, owner: owner)
        await app.replyTask?.value
        XCTAssertEqual(app.current?.lines.count, 2)
        XCTAssertFalse(app.workspace.plans[0].enabled)
        XCTAssertNil(app.memoryTask)
        app.leave(revoke: false)
        app.workspace.plans = [plan]
        app.triggerScheduledPlan(plan.id, owner: owner)
        XCTAssertNil(app.panel)
        XCTAssertNil(app.activeID)
    }

    @MainActor
    func testUnsavedModelAndBothMCPTransportsOnLoopback() async throws {
        let app = try device()
        let origin = try IntegrationTests.fixture()
        let draft = PersonalModelDraft(base: origin.appending(path: "v1").absoluteString, model: "test-model", key: "demo")
        let result = await app.testPersonalConnection(draft)
        XCTAssertTrue(result.ok, result.message)
        XCTAssertNil(app.personal)
        XCTAssertTrue(app.personalProfiles.isEmpty)
        let client = MCPClient()
        let headers = ["X-Workspace": "demo"]
        for mode in MCPTransport.allCases {
            let path = mode == .sse ? "mcp/events" : "mcp"
            let config = MCPServerConfig(name: "Fixture", url: origin.appending(path: path).absoluteString, transport: mode, timeoutSec: 10)
            let health = try await client.testConnection(config, token: "fixture-token", headers: headers)
            XCTAssertEqual(health.serverName, "Loopback")
            XCTAssertEqual(health.tools.map(\.name), ["echo"])
            let reply = try await client.callTool(config, token: "fixture-token", headers: headers, name: "echo", arguments: ["text": "Ready"])
            XCTAssertEqual(reply.text, "Ready")
            XCTAssertFalse(reply.isError)
        }
        let foreign = MCPServerConfig(name: "Moved", url: origin.appending(path: "mcp/foreign").absoluteString, transport: .sse, timeoutSec: 10)
        do {
            _ = try await client.testConnection(foreign, token: "fixture-token", headers: headers)
            XCTFail("The session must not leave the configured origin")
        } catch HiError.invalidServer { }
    }
}
