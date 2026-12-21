import Foundation

extension AppStore {
    func foreground() {
        guard session != nil else { return }
        if models.isEmpty { loadModels() }
        synchronize()
    }

    func synchronize() {
        guard session != nil else { return }
        if syncing { syncAgain = true; return }
        let context = generation
        syncError = nil
        syncing = true
        syncTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.generation == context { self.syncing = false; self.syncTask = nil }
            }
            do {
                var attempts = 0
                repeat {
                    attempts += 1
                    guard attempts <= 5 else { throw HiError.detail(L10n.text("更改频繁，剩余内容将在下次同步时处理。", "變更頻繁，剩餘內容將在下次同步時處理。", "Too many changes at once. The rest will sync next time.")) }
                    self.syncAgain = false
                    try await self.pull(context)
                    try await self.push(context)
                    try self.check(context)
                    self.lastSync = .now
                    self.syncError = nil
                    // Older deployments can still sync chats without the workspace endpoint.
                    do {
                        try await self.syncWorkspace(context)
                        self.workspaceSyncError = nil
                    } catch {
                        try self.check(context)
                        self.workspaceSyncError = (error as? HiError) == .server(404)
                            ? L10n.text("服务器尚未开通工作区同步，更改仅保存在本机。", "伺服器尚未開通工作區同步，變更僅儲存在本機。", "This server does not support workspace sync yet. Changes are saved on this device only.")
                            : L10n.text("工作区未同步：", "工作區未同步：", "Workspace not synced: ") + HiError.message(error)
                    }
                } while self.syncAgain
            } catch is CancellationError {
            } catch {
                if context == self.generation { self.syncError = HiError.message(error) }
            }
        }
    }

    private func pull(_ context: UUID) async throws {
        let api = api
        while true {
            let cursor = enterprise.cursor
            let page = try await authorized { try await api.history($0, after: cursor) }
            try check(context)
            if page.next != cursor {
                try await apply(page.items, context: context, cursor: page.next)
            }
            if !page.more { return }
        }
    }

    private func apply(_ records: [RemoteThread], context: UUID, cursor: Int64? = nil) async throws {
        // A fork has its own remote file namespace. Secure the originals before switching IDs.
        for remote in records where !remote.deleted {
            guard let here = enterprise.threads.first(where: { $0.remoteID == remote.id }),
                  !here.removing, here.pending, here.revision < remote.revision, !here.matches(remote)
            else { continue }
            for file in here.files where !vault(here.id).available(file, in: here.id) {
                try await fetch(file, from: here, context: context)
            }
        }
        try check(context)
        var next = enterprise
        var discarded: [String] = []
        for record in records {
            if let id = try next.merge(record) { discarded.append(id) }
        }
        if let cursor { next.cursor = cursor }
        try commit(next, account: true)
        for id in discarded { purgeAfterCommit(id) }
    }

    private func purgeAfterCommit(_ id: String?) {
        guard let id else { return }
        if id == activeID { activeID = nil }
        drafts.removeValue(forKey: id)
        accountVault?.eraseFiles(id)
        clearPreview()
    }

    private func push(_ context: UUID) async throws {
        guard let vault = accountVault else { throw HiError.expired }
        let api = api
        let queue = enterprise.threads.filter { $0.pending || $0.removing }.sorted { $0.removing && !$1.removing }
        var firstError: Error?
        for original in queue {
            try check(context)
            guard let item = conversation(original.id), let remote = item.remoteID, item.pending || item.removing else { continue }
            do {
                var result = try await authorized { try await api.send(item, session: $0) }
                if case .missing(let missing) = result {
                    var uploaded = Set<String>()
                    for file in item.files where missing.contains(file.sha256) && uploaded.insert(file.sha256).inserted {
                        guard conversation(item.id)?.remoteID == remote, conversation(item.id)?.removing == false else { break }
                        try await authorized { try await api.upload(file, thread: item, vault: vault, session: $0) }
                    }
                    guard conversation(item.id)?.remoteID == remote, conversation(item.id)?.removing == false else { continue }
                    result = try await authorized { try await api.send(item, session: $0) }
                }
                try check(context)
                switch result {
                case .missing: throw HiError.missingFile
                case .saved(let value):
                    var next = enterprise
                    let purge = next.acknowledge(item, saved: value)
                    try commit(next, account: true)
                    purgeAfterCommit(purge)
                case .conflict(let value):
                    guard value.id == remote, value.revision > item.revision else { throw HiError.invalidResponse }
                    try await apply([value], context: context)
                    syncAgain = true
                }
            } catch is CancellationError { throw CancellationError() }
            catch { if firstError == nil { firstError = error } }
        }
        if let firstError { throw firstError }
    }

    func uploadOld(_ selected: Conversation) {
        guard let folder = accountVault, let source = conversation(selected.id), source.remoteID == nil,
              !importing, !transferring.contains(source.id), generatingID != source.id else { return }
        if inEnterprise(source.id) {
            update(source) { item in item.remoteID = Identifier.make(); item.revision = 0; item.pending = true }
            return
        }
        guard !enterprise.threads.contains(where: { $0.sourceID == source.id }) else { return }
        let context = generation
        let from = guestVault
        transferring.insert(source.id)
        fileTasks[source.id] = Task { [weak self] in
            guard let self else { return }
            defer { self.finishFile(source.id, context: context) }
            var copy = Conversation(title: source.title, cloud: true)
            do {
                copy.sourceID = source.id
                copy.isOriginal = false
                copy.lines = source.lines
                copy.pinned = source.pinned
                copy.model = source.model
                copy.updated = source.updated
                for file in source.files {
                    let path = try from.file(file, in: source.id)
                    _ = try await folder.store(path, as: file.name, in: copy.id, expected: file)
                }
                try self.check(context)
                guard self.conversation(source.id) == source else { throw HiError.detail(L10n.text("这条本地会话已变更，请重新选择。", "這條本機會話已變更，請重新選擇。", "This local chat changed. Select it again.")) }
                try self.store(copy, account: true)
                if self.activeID == source.id { self.activeID = copy.id }
                self.synchronize()
            } catch {
                folder.eraseFiles(copy.id)
                if self.generation == context && !Task.isCancelled { self.error = HiError.message(error) }
            }
        }
    }

    func removeCloud(_ thread: Conversation) {
        guard let current = conversation(thread.id), current.hasCloudCopy, generatingID != thread.id else { return }
        do {
            var next = enterprise
            let purge = next.requestRemoval(current.id)
            try commit(next, account: true)
            purgeAfterCommit(purge)
            synchronize()
        } catch { self.error = HiError.message(error) }
    }

    private func fetch(_ file: Attachment, from thread: Conversation, context: UUID) async throws {
        guard let remote = thread.remoteID, let folder = accountVault, inEnterprise(thread.id) else { throw HiError.missingFile }
        let api = api
        try await authorized { session in
            try await api.download(file, remote: remote, local: thread.id, vault: folder, session: session)
        }
        try check(context)
        guard conversation(thread.id)?.remoteID == remote else {
            if conversation(thread.id) == nil { folder.eraseFiles(thread.id) }
            throw CancellationError()
        }
    }

    func preview(_ file: Attachment, id: String) {
        let folder = vault(id)
        let context = generation
        let key = id + file.sha256
        guard !transferring.contains(key) else { return }
        transferring.insert(key)
        fileTasks[key] = Task { [weak self] in
            guard let self else { return }
            defer { self.finishFile(key, context: context) }
            do {
                if !folder.available(file, in: id), let thread = self.conversation(id) {
                    try await self.fetch(file, from: thread, context: context)
                }
                let url = try await folder.preview(file, in: id)
                try self.check(context)
                self.clearPreview()
                self.showPreview = url
            } catch {
                if context == self.generation && !Task.isCancelled { self.error = HiError.message(error) }
            }
        }
    }

    private func finishFile(_ key: String, context: UUID) {
        guard generation == context else { return }
        transferring.remove(key)
        fileTasks.removeValue(forKey: key)
    }

    func clearPreview() {
        if let url = showPreview { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        showPreview = nil
    }
}
