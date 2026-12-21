import Foundation

extension AppStore {
    // MARK: - Personal Profiles

    func savePersonalProfile(_ profile: PersonalProviderProfile, activate: Bool = true) throws {
        let base = try Server.address(profile.base.absoluteString, allowPath: true)
        guard !profile.model.trimmed.isEmpty, profile.model.count <= 256,
              profile.key.trimmed.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw HiError.detail("请填写有效的模型名称和 API Key。")
        }
        var clean = profile
        clean.base = base
        clean.model = profile.model.trimmed
        clean.key = profile.key.trimmed
        clean.name = profile.name.trimmed.isEmpty ? (base.host() ?? clean.model) : profile.name.trimmed

        if let idx = personalProfiles.firstIndex(where: { $0.id == clean.id }) {
            personalProfiles[idx] = clean
        } else {
            personalProfiles.append(clean)
        }
        try keychain.write(personalProfiles, key: "personal_profiles")
        if activate || personal == nil {
            var config = PersonalModel(base: clean.base, name: clean.model, key: clean.key,
                                       vision: clean.vision, effortByModel: personal?.effortByModel)
            config.effort = clean.effort
            try keychain.write(config, key: "personal")
            personal = config
        }
    }

    func selectPersonalProfile(_ id: String) {
        guard let profile = personalProfiles.first(where: { $0.id == id }) else { return }
        var config = PersonalModel(base: profile.base, name: profile.model, key: profile.key,
                                   vision: profile.vision, effortByModel: personal?.effortByModel)
        config.effort = profile.effort
        do {
            try keychain.write(config, key: "personal")
            personal = config
        } catch { self.error = HiError.message(error) }
    }

    func deletePersonalProfile(_ id: String) {
        guard let idx = personalProfiles.firstIndex(where: { $0.id == id }) else { return }
        let removed = personalProfiles.remove(at: idx)
        do {
            try keychain.write(personalProfiles, key: "personal_profiles")
            if let current = personal, current.base == removed.base && current.name == removed.model {
                if let next = personalProfiles.first {
                    selectPersonalProfile(next.id)
                } else {
                    try keychain.remove("personal")
                    personal = nil
                }
            }
        } catch { self.error = HiError.message(error) }
    }

    // MARK: - Projects

    @discardableResult
    func createProject(name: String) -> Project? {
        let trimmed = String(name.trimmed.prefix(Project.maxName))
        guard !trimmed.isEmpty else { return nil }
        let project = Project(name: trimmed)
        workspace.projects.append(project)
        persistWorkspace()
        return project
    }

    func renameProject(id: String, name: String) {
        let trimmed = String(name.trimmed.prefix(Project.maxName))
        guard !trimmed.isEmpty, let idx = workspace.projects.firstIndex(where: { $0.id == id }) else { return }
        workspace.projects[idx].name = trimmed
        workspace.projects[idx].updatedAt = Identifier.now
        persistWorkspace()
    }

    func deleteProject(id: String) {
        workspace.projects.removeAll { $0.id == id }
        if activeProjectID == id { activeProjectID = nil }
        for thread in all where thread.projectID == id {
            update(thread) { $0.projectID = nil }
        }
        persistWorkspace()
    }

    func assignConversation(_ threadID: String, projectID: String?) {
        guard let thread = conversation(threadID) else { return }
        update(thread) { $0.projectID = projectID }
    }

    func projectName(for id: String?) -> String? {
        guard let id else { return nil }
        return workspace.projects.first(where: { $0.id == id })?.name
    }

    // MARK: - Batch Conversation Actions

    func batchPin(_ ids: Set<String>, pinned: Bool) {
        for id in ids {
            if let thread = conversation(id) {
                update(thread) { $0.pinned = pinned }
            }
        }
    }

    func batchArchive(_ ids: Set<String>, archived: Bool) {
        for id in ids {
            if let thread = conversation(id) {
                update(thread) { $0.archived = archived }
            }
        }
    }

    func batchAssignProject(_ ids: Set<String>, projectID: String?) {
        for id in ids {
            assignConversation(id, projectID: projectID)
        }
    }

    func batchDeleteLocal(_ ids: Set<String>) {
        for id in ids {
            if let thread = conversation(id), thread.remoteID == nil, generatingID != id {
                deleteLocal(thread)
            }
        }
    }

    func exportMarkdown(for thread: Conversation) -> String {
        var lines: [String] = ["# \(thread.title)", ""]
        if !thread.model.isEmpty {
            lines.append("Model: \(thread.model)")
            lines.append("")
        }
        let assistantLabel = PersonaPromptBuilder.nickname(workspace.persona.nickname, fallback: AppName.displayName())
        for line in thread.lines {
            let speaker = line.body.role == .user ? L10n.text("用户", "使用者", "User") : assistantLabel
            lines.append("## \(speaker)")
            if !line.body.files.isEmpty {
                for file in line.body.files {
                    lines.append("- [\(file.name)] (\(file.sizeLabel))")
                }
            }
            let body = line.body.role == .assistant ? MobileSurface.read(line.body.text).plain : line.body.text
            if !body.isEmpty {
                lines.append(body)
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Persona

    func updatePersona(_ next: PersonaConfig) {
        guard workspace.persona != next else { return }
        workspace.persona = next
        persistWorkspace()
    }

    // MARK: - Memory

    func addMemory(kind: MemoryKind, text: String) {
        let trimmed = text.trimmed
        guard !trimmed.isEmpty else { return }
        let item = MemoryItem(kind: kind, text: String(trimmed.prefix(500)))
        workspace.memories.insert(item, at: 0)
        persistWorkspace()
    }

    func updateMemory(_ item: MemoryItem) {
        let trimmed = item.text.trimmed
        guard !trimmed.isEmpty, let idx = workspace.memories.firstIndex(where: { $0.id == item.id }) else { return }
        var clean = item
        clean.text = String(trimmed.prefix(500))
        clean.updatedAt = Identifier.now
        workspace.memories[idx] = clean
        persistWorkspace()
    }

    func toggleMemoryPin(_ id: String) {
        guard let idx = workspace.memories.firstIndex(where: { $0.id == id }) else { return }
        workspace.memories[idx].pinned.toggle()
        workspace.memories[idx].updatedAt = Identifier.now
        persistWorkspace()
    }

    func deleteMemory(id: String) {
        workspace.memories.removeAll { $0.id == id }
        persistWorkspace()
    }

    // MARK: - Skills & Teach

    func addSkill(_ item: SkillItem) {
        var clean = item
        clean.updatedAt = Identifier.now
        if let idx = workspace.skills.firstIndex(where: { $0.id == clean.id }) {
            workspace.skills[idx] = clean
        } else {
            workspace.skills.insert(clean, at: 0)
        }
        persistWorkspace()
    }

    func toggleSkill(id: String) {
        guard let idx = workspace.skills.firstIndex(where: { $0.id == id }) else { return }
        workspace.skills[idx].enabled.toggle()
        workspace.skills[idx].updatedAt = Identifier.now
        persistWorkspace()
    }

    func deleteSkill(id: String) {
        workspace.skills.removeAll { $0.id == id }
        persistWorkspace()
    }

    func generateSkillDraft(goal: String, demonstration: String) async throws -> SkillItem {
        let cleanGoal = goal.trimmed
        let cleanDemo = demonstration.trimmed
        guard !cleanGoal.isEmpty else { throw HiError.detail("请填写想教新氧豌豆做的事。") }
        if let model {
            let service = ChatService(http: api.http)
            let sys = """
            Turn the user's goal and step-by-step demonstration into a concise reusable SKILL.md document.
            Output ONLY valid YAML frontmatter (name, display, description) followed by clear numbered markdown steps.
            """
            let userPrompt = "Goal: \(cleanGoal)\n\nSteps / Demonstration:\n\(cleanDemo.isEmpty ? cleanGoal : cleanDemo)"
            do {
                let raw: String
                if let session {
                    raw = try await authorized { s in
                        let target = ChatTarget(base: Server.api(s.origin), token: s.access, model: model, effort: nil)
                        return try await service.generateText(system: sys, user: userPrompt, target: target)
                    }
                } else if let custom = personal {
                    let target = ChatTarget(base: custom.base, token: custom.key, model: model, effort: nil)
                    raw = try await service.generateText(system: sys, user: userPrompt, target: target)
                } else {
                    raw = ""
                }
                if !raw.trimmed.isEmpty {
                    var parsed = SkillMarkdownParser.parse(raw, fallbackName: cleanGoal, origin: .teach)
                    parsed.origin = .teach
                    return parsed
                }
            } catch {
                // Fall back to deterministic structured skill locally when offline or model fails
            }
        }
        let bodySteps = cleanDemo.isEmpty
            ? "1. Understand the user's request for: \(cleanGoal)\n2. Gather required inputs and clarify only missing parameters.\n3. Deliver a concise, verified result."
            : cleanDemo
        return SkillItem(
            name: cleanGoal.lowercased().replacingOccurrences(of: #"[^a-z0-9_-]+"#, with: "-", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "-")).nilIfEmpty ?? "taught-\(Identifier.make().prefix(6))",
            displayName: String(cleanGoal.prefix(48)),
            description: String((cleanDemo.isEmpty ? cleanGoal : cleanDemo).prefix(180)),
            body: bodySteps,
            enabled: true,
            origin: .teach
        )
    }

    // MARK: - Scheduled Plans

    func savePlan(_ plan: PlanItem) {
        if let idx = workspace.plans.firstIndex(where: { $0.id == plan.id }) {
            workspace.plans[idx] = plan
        } else {
            workspace.plans.insert(plan, at: 0)
        }
        persistWorkspace()
        Task { await PlanScheduler.shared.sync(plans: workspace.plans) }
    }

    func togglePlan(id: String) {
        guard let idx = workspace.plans.firstIndex(where: { $0.id == id }) else { return }
        workspace.plans[idx].enabled.toggle()
        persistWorkspace()
        Task { await PlanScheduler.shared.sync(plans: workspace.plans) }
    }

    func deletePlan(id: String) {
        workspace.plans.removeAll { $0.id == id }
        persistWorkspace()
        Task { await PlanScheduler.shared.sync(plans: workspace.plans) }
    }

    func copyPlan(_ plan: PlanItem) {
        var copy = plan
        copy.id = Identifier.make()
        copy.title = "\(plan.title) (副本)"
        copy.lastRunAt = nil
        copy.lastConversationID = nil
        copy.runs = []
        savePlan(copy)
    }

    func triggerScheduledPlan(_ planID: String) {
        guard let plan = workspace.plans.first(where: { $0.id == planID }) else { return }
        runPlanNow(plan)
    }

    func runPlanNow(_ plan: PlanItem) {
        guard generatingID == nil, !importing else {
            error = L10n.text("当前正在回复或导入附件，请稍后再运行计划。", "目前正在回覆或匯入附件，請稍後再執行計畫。", "Wait for the current reply or attachment import to finish before running a plan.")
            return
        }
        guard model != nil else {
            present(session == nil ? .account : .models)
            return
        }
        newChat()
        draft.text = plan.prompt
        send()
        let convID = activeID ?? currentID
        if let idx = workspace.plans.firstIndex(where: { $0.id == plan.id }) {
            let record = PlanRunRecord(conversationID: convID, succeeded: true, note: "已触发")
            workspace.plans[idx].lastRunAt = Date()
            workspace.plans[idx].lastConversationID = convID
            workspace.plans[idx].runs.insert(record, at: 0)
            if workspace.plans[idx].runs.count > 20 {
                workspace.plans[idx].runs = Array(workspace.plans[idx].runs.prefix(20))
            }
            if workspace.plans[idx].schedule == .once {
                workspace.plans[idx].enabled = false
            }
            persistWorkspace()
            Task { await PlanScheduler.shared.sync(plans: workspace.plans) }
        }
    }

    // MARK: - MCP Servers

    func saveMCPServer(_ config: MCPServerConfig, token: String?, retest: Bool = true) {
        var clean = config
        clean.name = config.name.trimmed
        clean.url = config.url.trimmed
        if let idx = workspace.mcpServers.firstIndex(where: { $0.id == clean.id }) {
            workspace.mcpServers[idx] = clean
        } else {
            workspace.mcpServers.append(clean)
        }
        if let token {
            let trimmed = token.trimmed
            if trimmed.isEmpty { mcpTokens.removeValue(forKey: clean.id) }
            else { mcpTokens[clean.id] = trimmed }
            try? keychain.write(mcpTokens, key: "mcp_tokens")
        }
        persistWorkspace()
        if retest && clean.enabled {
            Task { await testMCPServer(clean.id) }
        }
    }

    func toggleMCPServer(id: String) {
        guard let idx = workspace.mcpServers.firstIndex(where: { $0.id == id }) else { return }
        workspace.mcpServers[idx].enabled.toggle()
        persistWorkspace()
        if workspace.mcpServers[idx].enabled {
            Task { await testMCPServer(id) }
        }
    }

    func deleteMCPServer(id: String) {
        workspace.mcpServers.removeAll { $0.id == id }
        mcpTokens.removeValue(forKey: id)
        mcpHealth.removeValue(forKey: id)
        try? keychain.write(mcpTokens, key: "mcp_tokens")
        persistWorkspace()
    }

    func testMCPServer(_ id: String) async {
        guard let cfg = workspace.mcpServers.first(where: { $0.id == id }), !mcpTesting.contains(id) else { return }
        mcpTesting.insert(id)
        defer { mcpTesting.remove(id) }
        let client = MCPClient(http: api.http)
        let token = mcpTokens[id]
        do {
            let health = try await client.testConnection(cfg, token: token)
            mcpHealth[id] = health
        } catch {
            mcpHealth[id] = MCPHealth(ok: false, message: HiError.message(error), serverName: nil, tools: [], checkedAt: Date())
        }
    }

    func testAllEnabledMCPServers() async {
        for server in workspace.mcpServers where server.enabled {
            await testMCPServer(server.id)
        }
    }

    func boundMCPTools() -> [MCPBoundTool] {
        var tools: [MCPBoundTool] = []
        for server in workspace.mcpServers where server.enabled {
            guard let health = mcpHealth[server.id], health.ok else { continue }
            let token = mcpTokens[server.id]
            for tool in health.tools {
                if let allowed = server.allowedTools, !allowed.contains(tool.name) { continue }
                tools.append(MCPBoundTool(server: server, token: token, tool: tool))
            }
        }
        return tools
    }

    // MARK: - Proxy & Usage & Saved Tasks

    func setProxy(_ raw: String) throws {
        let trimmed = raw.trimmed
        guard ProxyAddress.isValidInput(trimmed) else {
            throw HiError.detail(L10n.text("请输入合法的 http://、https:// 或 socks5:// 代理地址和端口。", "請輸入合法的 http://、https:// 或 socks5:// 代理位址與埠號。", "Enter a valid http://, https://, or socks5:// proxy host and port."))
        }
        workspace.proxyAddress = trimmed
        try saveWorkspace()
        api = HarnessAPI(http: ProxyAddress.parse(trimmed).map(HTTPClient.withProxy) ?? .shared)
    }

    func recordUsage(conversationID: String, provider: String, model: String, usage: TokenUsage) {
        let entry = UsageRecord(conversationID: conversationID, provider: provider, model: model,
                                input: usage.input, output: usage.output)
        workspace.usageLedger.append(entry)
        let cutoff = Date().addingTimeInterval(-180 * 24 * 3600)
        workspace.usageLedger.removeAll { $0.timestamp < cutoff }
        if workspace.usageLedger.count > 5000 {
            workspace.usageLedger = Array(workspace.usageLedger.suffix(5000))
        }
        persistWorkspace()
    }

    func saveTasks(_ value: [SavedTask]) {
        let account = session != nil
        var library = account ? enterprise : guest
        library.tasks = value
        do { try commit(library, account: account) }
        catch { self.error = HiError.message(error) }
    }

    func persistWorkspace() {
        do { try saveWorkspace() }
        catch { self.error = HiError.message(error) }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
