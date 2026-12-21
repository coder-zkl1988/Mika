import Foundation

extension WorkspaceSnapshot {
    // Model credentials, MCP and proxy settings belong to this installation, not a signed-in user.
    var accountCopy: Self {
        var copy = self
        copy.mcpServers = []
        copy.proxyAddress = ""
        return copy
    }
}

extension AppStore {
    func switchWorkspace(to snapshot: WorkspaceSnapshot) {
        workspaceRefresh?.cancel()
        workspaceRefresh = nil
        cancelMemoryExtraction()
        workspaceSyncError = nil
        activeProjectID = nil
        pendingTemplateTask = nil
        drafts[currentID]?.quotes.removeAll()
        var next = snapshot
        next.mcpServers = localWorkspace.mcpServers
        next.proxyAddress = localWorkspace.proxyAddress
        workspace = next
        refreshPlanReminders()
    }

    func scheduleWorkspaceSync() {
        guard session != nil else { return }
        let context = generation
        workspaceRefresh?.cancel()
        workspaceRefresh = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled, let self, context == self.generation else { return }
            self.workspaceRefresh = nil
            self.synchronize()
        }
    }

    func portableWorkspace() throws -> MobileWorkspace {
        guard session != nil else { throw HiError.expired }
        let snapshot = enterprise.accountWorkspace ?? WorkspaceSnapshot()
        let base = enterprise.workspaceBase?.data ?? MobileWorkspace()
        let projectIDs = Set(snapshot.projects.map(\.id))
        let tasks = (enterprise.tasks ?? []).map { task in
            var result = task
            result.fillIn = task.fillIn ?? false
            return result
        }
        // Keep the original Markdown (including fields iOS doesn't edit) until its content changes.
        let previous = Dictionary(uniqueKeysWithValues: base.skills.map { ($0.id, $0) })
        let skills = snapshot.skills.map { item -> MobileWorkspace.Skill in
            var markdown = SkillMarkdownParser.renderMarkdown(item)
            if let prior = previous[item.name] {
                let original = prior.materialize()
                if item.body == original.body && item.displayName == original.displayName && item.description == original.description {
                    markdown = prior.markdown
                }
            }
            return .init(id: item.name, markdown: markdown, enabled: item.enabled, createdAt: item.createdAt)
        }
        var threads = enterprise.threads.compactMap { thread -> MobileWorkspace.Thread? in
            guard let id = thread.remoteID, !thread.removing else { return nil }
            let project = thread.projectID.flatMap { projectIDs.contains($0) ? $0 : nil }
            guard thread.pinned || thread.archived || project != nil else { return nil }
            return .init(id: id, pinned: thread.pinned, archived: thread.archived, projectID: project)
        }
        for var flags in enterprise.pendingThreadFlags ?? [] {
            if let project = flags.projectID, !projectIDs.contains(project) { flags.projectID = nil }
            if flags.pinned || flags.archived || flags.projectID != nil { threads.append(flags) }
        }
        let result = MobileWorkspace(persona: snapshot.persona.isDefault ? nil : snapshot.persona,
                                     memories: snapshot.memories.filter { !MemoryExtraction.sensitive($0.text) },
                                     projects: snapshot.projects, tasks: tasks, skills: skills, threads: threads)
        try result.validate()
        return result
    }

    func syncWorkspace(_ context: UUID) async throws {
        try check(context)
        let api = api
        let base = enterprise.workspaceBase ?? WorkspaceVersion()
        var remote = try await authorized { try await api.mobileWorkspace($0) }
        for _ in 0..<3 {
            try check(context)
            guard remote.revision >= base.revision,
                  remote.revision != base.revision || remote.data == base.data else { throw HiError.invalidResponse }
            let captured = try portableWorkspace()
            let merged = MobileWorkspace.merge(base: base.data, local: captured, remote: remote.data)
            try merged.validate()
            if merged != remote.data {
                let submission = WorkspaceVersion(revision: remote.revision, data: merged)
                remote = try await authorized { try await api.mobileWorkspace($0, submit: submission) }
                try check(context)
                if remote.status == "conflict" { continue }
            }
            remote.status = nil
            let latest = try portableWorkspace()
            // A local edit made during POST belongs on top of the acknowledged revision.
            let applied = latest == captured ? merged : MobileWorkspace.merge(base: captured, local: latest, remote: merged, inFlight: true)
            try applied.validate()
            try applyWorkspace(applied, acknowledged: remote)
            if latest != captured { syncAgain = true }
            return
        }
        throw HiError.detail(L10n.text("其他设备正在修改，请稍后重试。", "其他裝置正在修改，請稍後重試。", "Another device is editing. Try again shortly."))
    }

    private func applyWorkspace(_ data: MobileWorkspace, acknowledged: WorkspaceVersion) throws {
        var next = enterprise
        var snapshot = workspace
        let localOnly = snapshot.memories.filter { MemoryExtraction.sensitive($0.text) }
        let privateIDs = Set(localOnly.map(\.id))
        guard !data.memories.contains(where: { privateIDs.contains($0.id) }) else { throw HiError.invalidResponse }
        snapshot.persona = data.persona ?? PersonaConfig()
        snapshot.memories = data.memories + localOnly
        snapshot.projects = data.projects
        let existing = Dictionary(snapshot.skills.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        snapshot.skills = data.skills.map { value in
            let materialized = value.materialize()
            guard var item = existing[value.id] else { return materialized }
            item.body = materialized.body
            item.description = materialized.description
            item.displayName = materialized.displayName
            item.enabled = value.enabled
            item.createdAt = value.createdAt
            return item
        }
        let metadata = Dictionary(uniqueKeysWithValues: data.threads.map { ($0.id, $0) })
        for i in next.threads.indices {
            guard let remoteID = next.threads[i].remoteID, !next.threads[i].removing else { continue }
            let flags = metadata[remoteID]
            next.threads[i].pinned = flags?.pinned ?? false
            next.threads[i].archived = flags?.archived ?? false
            next.threads[i].projectID = flags?.projectID
        }
        let known = Set(next.threads.compactMap(\.remoteID))
        next.pendingThreadFlags = data.threads.filter { !known.contains($0.id) }
        next.tasks = data.tasks
        next.accountWorkspace = snapshot.accountCopy
        next.workspaceBase = acknowledged
        if next != enterprise { try commit(next, account: true) }
        if snapshot != workspace { workspace = snapshot }
        if let id = activeProjectID, !snapshot.projects.contains(where: { $0.id == id }) { activeProjectID = nil }
    }
}
