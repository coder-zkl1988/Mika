import Foundation

extension AppStore {
    func signIn(address: String) {
        guard !loginBusy, session == nil, !importing, generatingID == nil else { return }
        let origin: URL
        do { origin = try Server.address(address) }
        catch { self.error = HiError.message(error); return }
        server = origin.absoluteString
        UserDefaults.standard.set(server, forKey: "harnessOrigin")
        let flow = BrowserLogin()
        login = flow
        loginBusy = true
        modelError = nil
        loginTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.login === flow {
                    self.browser = nil
                    self.loginBusy = false
                    self.login = nil
                    self.loginTask = nil
                }
            }
            do {
                let next = try await flow.login(origin: origin, api: self.api) { auth in self.browser = auth }
                try Task.checkCancellation()
                self.browser = nil
                let vault = Vault(root: self.directory, owner: next.owner)
                let previousDraft = self.activeID == nil ? self.draft : ChatDraft()
                let id = Identifier.make()
                for file in previousDraft.files {
                    let url = try self.guestVault.file(file, in: self.freshID)
                    _ = try await vault.store(url, as: file.name, in: id, expected: file)
                }
                try Task.checkCancellation()
                try self.activate(next)
                self.freshID = id
                self.draft = previousDraft
            } catch is CancellationError {
            } catch {
                if !Task.isCancelled { self.error = HiError.message(error) }
            }
        }
    }

    func cancelLogin() {
        loginTask?.cancel()
        login?.cancel()
        login = nil
        browser = nil
        loginTask = nil
        loginBusy = false
    }

    func activate(_ next: EnterpriseSession) throws {
        let newVault = Vault(root: directory, owner: next.owner)
        let shelf = try newVault.load()
        try keychain.write(next, key: "enterprise")
        generation = UUID()
        server = next.origin.absoluteString
        session = next
        accountVault = newVault
        enterprise = shelf
        activeID = nil
        freshID = Identifier.make()
        drafts.removeAll()
        models.removeAll()
        lastReplyError = nil
        modelError = nil
        syncError = nil
        loadModels()
        synchronize()
    }

    func loadModels() {
        guard session != nil, !modelBusy else { return }
        let context = generation
        modelBusy = true
        modelError = nil
        loadingTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if context == self.generation { self.modelBusy = false; self.loadingTask = nil }
            }
            do {
                let api = self.api
                let catalog = try await self.authorized { try await api.models($0) }
                try self.check(context)
                self.models = catalog
                var library = self.enterprise
                if !catalog.contains(where: { $0.id == library.modelID }) {
                    library.modelID = catalog.first?.id
                    library.effort = nil
                }
                if let level = library.effort,
                   catalog.first(where: { $0.id == library.modelID })?.efforts.contains(level) != true {
                    library.effort = nil
                }
                try self.commit(library, account: true)
                if catalog.isEmpty { self.modelError = "该账号暂未获授权使用对话模型。" }
            } catch {
                if context == self.generation && !Task.isCancelled { self.modelError = HiError.message(error) }
            }
        }
    }

    func check(_ context: UUID) throws {
        try Task.checkCancellation()
        if context != generation { throw CancellationError() }
    }

    /// One refresh per session, even if the catalog, sync, and chat all need it at once.
    private func validSession(rejected: String? = nil) async throws -> EnterpriseSession {
        guard let current = session else { throw HiError.expired }
        guard current.refreshExpires > Date() else { expireAccount(); throw HiError.expired }
        if current.access != rejected && current.expires.timeIntervalSinceNow > 45 { return current }
        let context = generation
        if let task = refreshTask {
            let result = try await task.value
            try check(context)
            return result
        }
        let api = api
        let task = Task { @MainActor in
            let result = try await api.refresh(current)
            try self.check(context)
            try self.keychain.write(result, key: "enterprise")
            self.session = result
            return result
        }
        refreshTask = task
        defer { if generation == context { refreshTask = nil } }
        do {
            let value = try await task.value
            try check(context)
            return value
        } catch HiError.expired {
            if generation == context { expireAccount() }
            throw HiError.expired
        }
    }

    func authorized<T: Sendable>(_ operation: @Sendable (EnterpriseSession) async throws -> T) async throws -> T {
        let context = generation
        let current = try await validSession()
        try check(context)
        do {
            let value = try await operation(current)
            try check(context)
            return value
        } catch HiError.expired {
            try check(context)
            let renewed = try await validSession(rejected: current.access)
            let value = try await operation(renewed)
            try check(context)
            return value
        }
    }

    func expireAccount() {
        leave(revoke: false)
        error = HiError.expired.localizedDescription
    }

    func leave(revoke: Bool = true) {
        guard let previous = session else { return }
        generation = UUID()
        cancelLogin()
        stopReply()
        loadingTask?.cancel()
        syncTask?.cancel()
        refreshTask?.cancel()
        importTask?.cancel()
        for task in fileTasks.values { task.cancel() }
        fileTasks.removeAll()
        transferring.removeAll()
        refreshTask = nil
        loadingTask = nil
        syncTask = nil
        syncAgain = false
        syncing = false
        modelBusy = false
        importing = false
        models.removeAll()
        drafts.removeAll()
        clearPreview()
        selectionToRemove = nil
        selectionToUpload = nil
        do { try keychain.remove("enterprise") }
        catch { self.error = HiError.message(error) }
        session = nil
        lastSync = nil
        syncError = nil
        modelError = nil
        enterprise = Library()
        accountVault = nil
        activeID = nil
        freshID = Identifier.make()
        panel = nil
        if revoke {
            let context = generation
            let api = api
            Task { [weak self] in
                do { try await api.logout(previous) }
                catch {
                    if self?.generation == context { self?.error = "本机已退出，服务端未确认注销。" }
                }
            }
        }
    }
}
