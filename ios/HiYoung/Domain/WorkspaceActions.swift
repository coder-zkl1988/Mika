import Foundation

extension AppStore {
    // MARK: - Personal Profiles

    func savePersonalProfile(_ profile: PersonalProviderProfile, activate: Bool = true) throws {
        let base = try Server.address(profile.base.absoluteString, allowPath: true)
        guard !profile.model.trimmed.isEmpty, profile.model.count <= 256,
              profile.key.trimmed.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw HiError.detail(L10n.text("请填写有效的模型名称和 API Key。", "請填寫有效的模型名稱和 API Key。", "Enter a valid model name and API key."))
        }
        try checkPersonalCredential(base: base, key: profile.key.trimmed, keyWasReentered: false)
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

    /// Renames a saved profile. Returns false when there is no such profile or the name is blank.
    @discardableResult
    func renamePersonalProfile(id: String, to rawName: String) -> Bool {
        guard let index = personalProfiles.firstIndex(where: { $0.id == id }) else { return false }
        let name = PersonalProfileName.clean(rawName)
        guard !name.isEmpty else { return false }
        guard personalProfiles[index].name != name else { return true }
        let previous = personalProfiles[index].name
        personalProfiles[index].name = name
        do {
            try keychain.write(personalProfiles, key: "personal_profiles")
        } catch {
            personalProfiles[index].name = previous
            self.error = HiError.message(error)
            return false
        }
        return true
    }

    /// A key that is already stored for one server origin is never sent to another origin. The only
    /// exception is a key the user typed again, which `keyWasReentered` reports.
    func checkPersonalCredential(base: URL, key: String, keyWasReentered: Bool) throws {
        let trimmed = key.trimmed
        guard !trimmed.isEmpty, !keyWasReentered else { return }
        var stored = personalProfiles.map { ($0.base, $0.key.trimmed) }
        if let personal { stored.append((personal.base, personal.key.trimmed)) }
        guard stored.contains(where: { $0.1 == trimmed }) else { return }
        let origin = CredentialOrigin.of(base)
        guard stored.contains(where: { $0.1 == trimmed && CredentialOrigin.of($0.0) == origin }) else {
            throw HiError.detail(PersonalConnectionResult.changedHost())
        }
    }

    /// Tests the personal model with the values typed in the editor. Nothing is saved, and a key that is
    /// stored for another server origin is never sent to this one.
    func testPersonalConnection(_ draft: PersonalModelDraft) async -> PersonalConnectionResult {
        guard let endpoint = try? Server.address(draft.base, allowPath: true) else {
            return PersonalConnectionResult(ok: false, message: PersonalConnectionResult.invalidAddress())
        }
        let model = draft.model.trimmed
        let key = draft.key.trimmed
        guard !model.isEmpty, model.count <= 256, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            return PersonalConnectionResult(ok: false, message: PersonalConnectionResult.invalidModelOrKey())
        }
        do {
            try checkPersonalCredential(base: endpoint, key: key, keyWasReentered: draft.keyWasReentered)
        } catch {
            return PersonalConnectionResult(ok: false, message: PersonalConnectionResult.changedHost())
        }
        let outcome = await PersonalModelProbe.run(base: endpoint, model: model, key: key, http: api.http)
        return PersonalConnectionResult(ok: outcome == .connected,
                                        message: PersonalConnectionResult.describe(outcome, model: model))
    }

    // MARK: - Projects

    @discardableResult
    func createProject(name: String) -> Project? {
        let trimmed = Project.normalizedName(name)
        guard !trimmed.isEmpty else { return nil }
        let project = Project(name: trimmed)
        workspace.projects.append(project)
        persistWorkspace()
        return project
    }

    func renameProject(id: String, name: String) {
        let trimmed = Project.normalizedName(name)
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
        guard !trimmed.isEmpty, trimmed.unicodeScalars.count <= 500 else { return }
        guard workspace.memories.count < 500 else {
            error = L10n.text("已达到 500 条记忆上限，请先删除一条。", "已達到 500 條記憶上限，請先刪除一條。", "You have 500 memories. Delete one before adding another.")
            return
        }
        let item = MemoryItem(kind: kind, text: trimmed)
        workspace.memories.insert(item, at: 0)
        persistWorkspace()
    }

    func updateMemory(_ item: MemoryItem) {
        let trimmed = item.text.trimmed
        guard !trimmed.isEmpty, trimmed.unicodeScalars.count <= 500,
              let idx = workspace.memories.firstIndex(where: { $0.id == item.id }) else { return }
        var clean = item
        clean.text = trimmed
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
        let used = Set(workspace.skills.filter { $0.id != item.id }.map(\.name))
        let slug = SkillMarkdownParser.slug(item.name)
        clean.name = slug
        var suffix = 2
        while used.contains(clean.name) {
            let tag = "-\(suffix)"
            clean.name = String(slug.prefix(64 - tag.count)).trimmingCharacters(in: CharacterSet(charactersIn: "-")) + tag
            suffix += 1
        }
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
        guard !cleanGoal.isEmpty else { throw HiError.detail(L10n.text("请填写想教新氧豌豆做的事。", "請填寫想教新氧豌豆做的事。", "Describe the task you want WanDot to learn.")) }
        if let model {
            let service = ChatService(http: api.http)
            let sys = """
            Turn the user's goal and step-by-step demonstration into a concise reusable SKILL.md document.
            Output ONLY valid YAML frontmatter (name, display, description) followed by clear numbered markdown steps.
            """
            let userPrompt = "Goal: \(cleanGoal)\n\nSteps / Demonstration:\n\(cleanDemo.isEmpty ? cleanGoal : cleanDemo)"
            do {
                let raw: String
                if session != nil {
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
        refreshPlanReminders()
    }

    func togglePlan(id: String) {
        guard let idx = workspace.plans.firstIndex(where: { $0.id == id }) else { return }
        workspace.plans[idx].enabled.toggle()
        persistWorkspace()
        refreshPlanReminders()
    }

    func deletePlan(id: String) {
        workspace.plans.removeAll { $0.id == id }
        persistWorkspace()
        refreshPlanReminders()
    }

    func copyPlan(_ plan: PlanItem) {
        var copy = plan
        copy.id = Identifier.make()
        copy.title = L10n.text("\(plan.title) (副本)", "\(plan.title) (副本)", "\(plan.title) (copy)")
        copy.lastRunAt = nil
        copy.lastConversationID = nil
        copy.runs = []
        savePlan(copy)
    }

    func refreshPlanReminders() {
        PlanScheduler.shared.sync(plans: workspace.plans, owner: session?.owner ?? "guest") { [weak self] message in
            self?.planReminderError = message
        }
    }

    func triggerScheduledPlan(_ planID: String, owner: String) {
        guard owner == (session?.owner ?? "guest"), !restoringBackup, !loginBusy,
              let plan = workspace.plans.first(where: { $0.enabled && $0.id == planID }) else { return }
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
        send(learn: false)
        guard let convID = activeID else { return }
        if let idx = workspace.plans.firstIndex(where: { $0.id == plan.id }) {
            let record = PlanRunRecord(conversationID: convID, succeeded: true, note: L10n.text("已触发", "已觸發", "Triggered"))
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
            refreshPlanReminders()
        }
    }

    // MARK: - MCP Servers

    /// Saves a server. The token and custom header values are secrets: they go to the Keychain and never
    /// into the workspace file. When the server moves to another origin, secrets saved for the previous
    /// origin are dropped unless the editor reports that the user entered them again for the new one.
    func saveMCPServer(_ config: MCPServerConfig, token: String?, headers: [String: String]? = nil,
                       secretsReentered: Bool = false, retest: Bool = true) throws {
        var clean = config
        clean.name = config.name.trimmed
        clean.url = config.url.trimmed
        guard !clean.name.isEmpty else {
            throw HiError.detail(L10n.text("请填写服务器名称。", "請填寫伺服器名稱。", "Enter a server name."))
        }
        guard (try? Server.address(clean.url, allowPath: true)) != nil else { throw HiError.invalidServer }
        let previous = workspace.mcpServers.first { $0.id == clean.id }
        let moved = previous.map { !CredentialOrigin.isSameOrigin($0.url, clean.url) } ?? false
        // Re-entering one field never authorizes copying another from a different origin.
        let reuse = previous != nil && !moved
        let accept = !moved || secretsReentered
        let values = try MCPHTTPHeader.checked(accept ? headers ?? (reuse ? mcpHeaderValues[clean.id] : nil) ?? [:] : [:])
        let bearer = accept ? (token ?? (reuse ? mcpTokens[clean.id] : nil) ?? "").trimmed : ""
        guard bearer.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw MCPHTTPHeader.Failure.invalidValue("Authorization")
        }
        var nextTokens = mcpTokens, nextValues = mcpHeaderValues
        nextTokens[clean.id] = bearer.nilIfEmpty
        nextValues[clean.id] = values.isEmpty ? nil : values
        clean.headers = values.mapValues { _ in "" }
        var next = workspace
        if let idx = next.mcpServers.firstIndex(where: { $0.id == clean.id }) {
            next.mcpServers[idx] = clean
        } else {
            next.mcpServers.append(clean)
        }
        try commitWorkspaceWithMCP(next, tokens: nextTokens, headers: nextValues)
        if retest && clean.enabled {
            Task { await testMCPServer(clean.id) }
        }
    }

    /// In either write direction, credentials for moved or removed endpoints must be absent
    /// while replacing the on-disk URL. Never attach them to the wrong host, even after a crash.
    func commitWorkspaceWithMCP(_ next: WorkspaceSnapshot, tokens: [String: String],
                                headers: [String: [String: String]], finish: () throws -> Void = {}) throws {
        let old = workspace
        let sameOrigin = Set(next.mcpServers.compactMap { server -> String? in
            guard let prior = old.mcpServers.first(where: { $0.id == server.id }),
                  CredentialOrigin.isSameOrigin(prior.url, server.url) else { return nil }
            return server.id
        })
        let safeTokens = mcpTokens.filter { sameOrigin.contains($0.key) }
        let safeHeaders = mcpHeaderValues.filter { sameOrigin.contains($0.key) }
        var saved = false
        do {
            if safeTokens != mcpTokens { try keychain.write(safeTokens, key: "mcp_tokens") }
            if safeHeaders != mcpHeaderValues { try keychain.write(safeHeaders, key: "mcp_headers") }
            workspace = next
            try saveWorkspace()
            saved = true
            if tokens != safeTokens { try keychain.write(tokens, key: "mcp_tokens") }
            if headers != safeHeaders { try keychain.write(headers, key: "mcp_headers") }
            try finish()
        } catch {
            workspace = old
            do {
                if saved {
                    if tokens != safeTokens { try keychain.write(safeTokens, key: "mcp_tokens") }
                    if headers != safeHeaders { try keychain.write(safeHeaders, key: "mcp_headers") }
                    try saveWorkspace()
                }
                if safeTokens != mcpTokens { try keychain.write(mcpTokens, key: "mcp_tokens") }
                if safeHeaders != mcpHeaderValues { try keychain.write(mcpHeaderValues, key: "mcp_headers") }
            } catch {
                libraryWritable = false
                throw error
            }
            throw error
        }
        for server in old.mcpServers {
            let id = server.id
            let updated = next.mcpServers.first { $0.id == id }
            if server.url != updated?.url || server.transport != updated?.transport || server.enabled != updated?.enabled ||
                mcpTokens[id] != tokens[id] || mcpHeaderValues[id] != headers[id] {
                mcpTesting[id] = nil
                mcpHealth[id] = nil
            }
        }
        mcpTokens = tokens
        mcpHeaderValues = headers
    }

    func toggleMCPServer(id: String) {
        guard var server = workspace.mcpServers.first(where: { $0.id == id }) else { return }
        server.enabled.toggle()
        do { try saveMCPServer(server, token: nil) }
        catch { self.error = HiError.message(error) }
    }

    func deleteMCPServer(id: String) throws {
        var next = workspace
        next.mcpServers.removeAll { $0.id == id }
        try commitWorkspaceWithMCP(next, tokens: mcpTokens.filter { $0.key != id },
                                   headers: mcpHeaderValues.filter { $0.key != id })
    }

    func testMCPServer(_ id: String) async {
        guard let cfg = workspace.mcpServers.first(where: { $0.id == id }), mcpTesting[id] == nil else { return }
        let test = UUID()
        mcpTesting[id] = test
        defer { if mcpTesting[id] == test { mcpTesting[id] = nil } }
        let client = MCPClient(http: api.http)
        let token = mcpTokens[id]
        let headers = mcpHeaderValues[id] ?? [:]
        let result: MCPHealth
        do {
            result = try await client.testConnection(cfg, token: token, headers: headers)
        } catch {
            let secrets = (token.map { [$0] } ?? []) + Array(headers.values)
            result = MCPHealth(ok: false, message: SecretScrub.remove(HiError.message(error), secrets: secrets),
                               serverName: nil, tools: [], checkedAt: Date())
        }
        if !Task.isCancelled, mcpTesting[id] == test { mcpHealth[id] = result }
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
            let headers = mcpHeaderValues[server.id] ?? [:]
            for tool in health.tools {
                if let allowed = server.allowedTools, !allowed.contains(tool.name) { continue }
                tools.append(MCPBoundTool(server: server, token: token, headers: headers, tool: tool))
            }
        }
        return tools
    }

    /// Loads custom header values from the Keychain, then moves any values that an older build kept in
    /// plain text inside the workspace file into it.
    func loadMCPHeaderValues() throws {
        mcpHeaderValues = try keychain.read([String: [String: String]].self, key: "mcp_headers") ?? [:]
        if secureLegacyMCPHeaderValues() { persistWorkspace() }
    }

    /// Older builds kept custom header values in plain text inside the workspace file. This moves them
    /// into the Keychain and blanks the file copy. Returns true when the workspace needs saving again.
    @discardableResult
    func secureLegacyMCPHeaderValues() -> Bool {
        var secrets = mcpHeaderValues
        var secretsChanged = false
        var namesOnly: [[String: String]] = []
        for server in workspace.mcpServers {
            var values = secrets[server.id] ?? [:]
            for (name, value) in server.headers where values[name] == nil {
                // Values already in the Keychain win. Invalid ones are dropped instead of being sent.
                if let pair = try? MCPHTTPHeader.validated(name: name, value: value) {
                    values[pair.name] = pair.value
                }
            }
            let merged = sanitizedHeaderValues(values)
            if !merged.isEmpty, merged != secrets[server.id] {
                secrets[server.id] = merged
                secretsChanged = true
            }
            namesOnly.append(Dictionary(uniqueKeysWithValues: merged.keys.map { ($0, "") }))
        }
        if secretsChanged {
            do {
                try keychain.write(secrets, key: "mcp_headers")
            } catch {
                self.error = HiError.message(error)
                return false
            }
        }
        mcpHeaderValues = secrets
        var workspaceChanged = secretsChanged
        for index in workspace.mcpServers.indices where workspace.mcpServers[index].headers != namesOnly[index] {
            workspace.mcpServers[index].headers = namesOnly[index]
            workspaceChanged = true
        }
        return workspaceChanged
    }

    /// Keeps only the headers of a set that are valid together: legal name and value, none reserved or
    /// duplicated, at most `maxCount`. A migrated or restored set can then always be saved and sent.
    func sanitizedHeaderValues(_ values: [String: String]) -> [String: String] {
        var result: [String: String] = [:]
        for (name, value) in values.sorted(by: { $0.key < $1.key }) {
            guard result.count < MCPHTTPHeader.maxCount,
                  let pair = try? MCPHTTPHeader.validated(name: name, value: value),
                  !result.keys.contains(where: { $0.caseInsensitiveCompare(pair.name) == .orderedSame }) else { continue }
            result[pair.name] = pair.value
        }
        return result
    }

    /// A copy of the workspace for export. Header values are secrets and never leave inside `workspace.json`.
    func workspaceWithoutSecrets() -> WorkspaceSnapshot {
        var copy = backupWorkspace
        if let proxy = ProxyAddress.parse(copy.proxyAddress), proxy.username != nil || proxy.password != nil {
            copy.proxyAddress = ""
        }
        for index in copy.mcpServers.indices {
            copy.mcpServers[index].headers = Dictionary(uniqueKeysWithValues: copy.mcpServers[index].headers.keys.map { ($0, "") })
        }
        return copy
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
        do {
            if account {
                var check = MobileWorkspace(tasks: value)
                for i in check.tasks.indices { check.tasks[i].fillIn = value[i].fillIn ?? false }
                try check.validate()
            }
            try commit(library, account: account)
            if account { scheduleWorkspaceSync() }
        } catch { self.error = HiError.message(error) }
    }

    func persistWorkspace() {
        do { try saveWorkspace() }
        catch { self.error = HiError.message(error) }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
