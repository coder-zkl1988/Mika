import Foundation
import Observation

enum Panel: String, Identifiable, Hashable {
    case devices, channels, web, taskWindow
    case account, models, history, files, saved, settings, about, usage, archived
    case persona, memory, skills, teach, plans, mcp, backup, language, advanced, projects, welcome

    var id: Self { self }
    var title: String {
        switch self {
        case .devices: L10n.text("我的设备", "我的裝置", "My devices")
        case .channels: L10n.text("消息渠道", "訊息管道", "Messaging channels")
        case .taskWindow: L10n.text("任务视窗","任務視窗","Task viewer")
        case .web: L10n.text("浏览器", "瀏覽器", "Browser")
        case .account: L10n.text("企业账号", "企業帳號", "Enterprise Account")
        case .models: L10n.text("模型", "模型", "Models")
        case .history: L10n.text("同步的对话", "同步的對話", "Synced chats")
        case .files: L10n.text("文件", "檔案", "Files")
        case .saved: L10n.text("常用任务", "常用任務", "Saved tasks")
        case .settings: L10n.text("设置", "設定", "Settings")
        case .about: L10n.text("关于\(AppName.localized)", "關於\(AppName.localized)", "About \(AppName.localized)")
        case .usage: L10n.text("用量与上下文", "用量與上下文", "Usage & Context")
        case .archived: L10n.text("已归档", "已封存", "Archived")
        case .persona: L10n.text("人格", "人格", "Persona")
        case .memory: L10n.text("记忆", "記憶", "Memory")
        case .skills: L10n.text("技能", "技能", "Skills")
        case .teach: L10n.text("教教豌豆", "教教豌豆", "Teach " + AppName.localized)
        case .plans: L10n.text("定时任务", "定時任務", "Scheduled tasks")
        case .mcp: L10n.text("MCP 服务器", "MCP 伺服器", "MCP Servers")
        case .backup: L10n.text("备份与数据", "備份與資料", "Backup & Data")
        case .language: L10n.text("语言与外观", "語言與外觀", "Language & Appearance")
        case .advanced: L10n.text("高级", "進階", "Advanced")
        case .projects: L10n.text("项目", "專案", "Projects")
        case .welcome: L10n.text("欢迎使用", "歡迎使用", "Welcome")
        }
    }
}

struct ChatDraft: Equatable {
    var text = ""
    var files = [Attachment]()
    var quotes = [ChatQuote]()

    mutating func quote(_ text: String, from role: VisibleMessage.Role) {
        let excerpt = text.trimmed
        guard !excerpt.isEmpty else { return }
        // Both clients use one speaker header for the whole block.
        if quotes.first?.from != role { quotes.removeAll() }
        quotes.append(ChatQuote(from: role, text: excerpt))
    }
}

@MainActor
@Observable
final class AppStore {
    var api: HarnessAPI
    let keychain: Keychain
    let directory: URL
    let guestVault: Vault
    var accountVault: Vault?
    var guest = Library()
    var enterprise = Library()
    var workspace = WorkspaceSnapshot()
    var localWorkspace = WorkspaceSnapshot()
    var restoringBackup = false
    var backupWorkspace: WorkspaceSnapshot { session == nil ? workspace : localWorkspace }
    var workspaceSyncError: String?
    var planReminderError: String?
    var memoryUndo: MemoryUndo?
    var memoryError: String?
    @ObservationIgnored var memoryEpoch = UUID()
    @ObservationIgnored var memoryTask: Task<Void, Never>?
    @ObservationIgnored var workspaceRefresh: Task<Void, Never>?
    let enterpriseOrigin: URL
    var session: EnterpriseSession?
    var phoneSession: PhoneSession?
    var personal: PersonalModel?
    var personalProfiles = [PersonalProviderProfile]()
    var models = [ModelChoice]()
    var modelRoutes: EnterpriseRoutes?
    let enterpriseAudio = EnterpriseAudio()
    var mediaBusy = Set<String>()
    var browser: AuthorizationRequest?
    var pendingAuthorization: AuthorizationRequest?
    @ObservationIgnored var storedBrowser: WebBrowser?
    @ObservationIgnored var communicationActive = false
    let live = LiveTasks()
    let remote = WindowSession()
    let taskStage = TaskStage()
    let deviceLink = DeviceLink()
    var channels: MessageChannels?
    var panel: Panel?
    var error: String?
    var syncError: String?
    var modelError: String?
    var loginBusy = false
    var modelBusy = false
    var syncing = false
    var transferring = Set<String>()
    var importing = false
    var lastSync: Date?
    var activeID: String?
    var activeProjectID: String?
    var pendingTemplateTask: SavedTask?
    var freshID = Identifier.make()
    var drafts = [String: ChatDraft]()
    var lastReplyError: String?
    var replyProgress = ReplyProgress()
    var bookmarkedLine: String?
    var generatingID: String?
    var streaming = ""
    var showImporter = false
    var showPhotos = false
    var showDrawer = false
    var showPreview: URL?
    var libraryWritable = true
    var isConnected = true
    var launchReady = false
    var selectionToRemove: Conversation?
    var selectionToUpload: Conversation?
    var mcpHealth = [String: MCPHealth]()
    var mcpTokens = [String: String]()
    /// Custom MCP header values per server ID. Secrets from the Keychain; `MCPServerConfig.headers` holds names only.
    var mcpHeaderValues = [String: [String: String]]()
    var mcpTesting = [String: UUID]()

    @ObservationIgnored var login: BrowserLogin?
    @ObservationIgnored var loginTask: Task<Void, Never>?
    @ObservationIgnored var refreshTask: Task<EnterpriseSession, Error>?
    @ObservationIgnored var syncTask: Task<Void, Never>?
    @ObservationIgnored var replyTask: Task<Void, Never>?
    @ObservationIgnored var loadingTask: Task<Void, Never>?
    @ObservationIgnored var importTask: Task<Void, Never>?
    @ObservationIgnored var fileTasks = [String: Task<Void, Never>]()
    @ObservationIgnored var generation = UUID()
    @ObservationIgnored var sendGeneration = UUID()
    @ObservationIgnored var syncAgain = false

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "HiYoung"),
         keychain: Keychain = Keychain(), api: HarnessAPI = HarnessAPI(),
         enterpriseOrigin: URL = Server.enterprise) {
        self.enterpriseOrigin = enterpriseOrigin
        self.directory = directory
        self.keychain = keychain
        self.api = api
        guestVault = Vault(root: directory)
    }

    var workspaceFileURL: URL { directory.appending(path: "workspace.json") }

    func start() {
        guard !launchReady else { return }
        launchReady = true
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-resetState") {
            try? keychain.remove("personal")
            try? keychain.remove("personal_profiles")
            try? keychain.remove("enterprise")
            try? keychain.remove("mcp_tokens")
            try? keychain.remove("mcp_headers")
            UserDefaults.standard.removeObject(forKey: "onboardingDone")
        }
        #endif
        try? FileManager.default.removeItem(at: URL.temporaryDirectory.appending(path: "HiYoungPreview"))
        do { guest = try guestVault.load() }
        catch {
            libraryWritable = false
            self.error = L10n.text("本机记录暂时无法读取。为保护原始数据，已暂停写入，请解锁后重试。", "本機記錄暫時無法讀取。為保護原始資料，已暫停寫入，請解鎖後重試。", "Local history cannot be read right now. Writing is paused to protect your data. Unlock the device and try again.")
            return
        }
        loadWorkspace()
        applyProxySetting()
        PlanScheduler.shared.installDelegate()
        PlanScheduler.shared.onReview = { [weak self] thread in self?.open(thread) }
        PlanScheduler.shared.onTriggerPlan = { [weak self] planID, owner in
            self?.triggerScheduledPlan(planID, owner: owner)
        }
        defer { if session == nil { refreshPlanReminders() } }
        do {
            personal = try keychain.read(PersonalModel.self, key: "personal")
            personalProfiles = try keychain.read([PersonalProviderProfile].self, key: "personal_profiles") ?? []
            if let personal, personalProfiles.isEmpty {
                let initial = PersonalProviderProfile(
                    name: personal.base.host() ?? personal.name,
                    presetID: nil,
                    base: personal.base,
                    model: personal.name,
                    key: personal.key,
                    vision: personal.vision,
                    responses: false,
                    effort: personal.effort
                )
                personalProfiles = [initial]
                try? keychain.write(personalProfiles, key: "personal_profiles")
            }
            mcpTokens = try keychain.read([String: String].self, key: "mcp_tokens") ?? [:]
            try loadMCPHeaderValues()
            if let saved = try keychain.read(EnterpriseSession.self, key: "enterprise"), saved.origin == enterpriseOrigin {
                if saved.refreshExpires > Date() {
                    try activate(saved)
                } else {
                    try keychain.remove("enterprise")
                    error = HiError.expired.localizedDescription
                }
            }
        } catch { self.error = HiError.message(error) }
    }

    func loadWorkspace() {
        guard FileManager.default.fileExists(atPath: workspaceFileURL.path),
              let data = try? Data(contentsOf: workspaceFileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let loaded = try? decoder.decode(WorkspaceSnapshot.self, from: data) {
            workspace = loaded
        }
    }

    func saveWorkspace() throws {
        guard libraryWritable else { throw HiError.detail(L10n.text("暂时无法保存本机记录。", "暫時無法儲存本機記錄。", "Local history cannot be saved right now.")) }
        var device = workspace
        if session != nil {
            let snapshot = workspace.accountCopy
            if snapshot != enterprise.accountWorkspace {
                var next = enterprise
                next.accountWorkspace = snapshot
                try commit(next, account: true)
                scheduleWorkspaceSync()
            }
            guard workspace.mcpServers != localWorkspace.mcpServers || workspace.proxyAddress != localWorkspace.proxyAddress else { return }
            device = localWorkspace
            device.mcpServers = workspace.mcpServers
            device.proxyAddress = workspace.proxyAddress
        }
        var folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(device).write(to: workspaceFileURL, options: [.atomic, .completeFileProtection])
        localWorkspace = device
    }

    func applyProxySetting() {
        if let proxy = ProxyAddress.parse(workspace.proxyAddress) {
            api = HarnessAPI(http: HTTPClient.withProxy(proxy))
        }
    }

    var all: [Conversation] {
        let copied = Set(enterprise.threads.compactMap(\.sourceID))
        return (enterprise.threads + guest.threads.filter { !copied.contains($0.id) })
            .filter { !$0.removing }
            .sorted { $0.updated > $1.updated }
    }

    var current: Conversation? { activeID.flatMap { conversation($0) } }
    var currentID: String { activeID ?? freshID }
    var draft: ChatDraft {
        get { drafts[currentID] ?? ChatDraft() }
        set { drafts[currentID] = newValue }
    }
    var model: ModelChoice? {
        if session != nil { return models.first(where: { $0.id == enterprise.modelID }) }
        return personal?.choice
    }
    var canSend: Bool { !draft.text.trimmed.isEmpty || !draft.files.isEmpty }

    func conversation(_ id: String) -> Conversation? {
        enterprise.threads.first { $0.id == id } ?? guest.threads.first { $0.id == id }
    }
    func inEnterprise(_ id: String) -> Bool { enterprise.threads.contains { $0.id == id } }
    func vault(_ id: String) -> Vault {
        if inEnterprise(id) || (id == freshID && session != nil) { return accountVault ?? guestVault }
        return guestVault
    }

    func commit(_ value: Library, account: Bool) throws {
        guard libraryWritable else { throw HiError.detail(L10n.text("暂时无法保存本机记录。", "暫時無法儲存本機記錄。", "Local history cannot be saved right now.")) }
        if account {
            guard let accountVault, session != nil else { throw HiError.expired }
            try accountVault.save(value)
            enterprise = value
        } else {
            try guestVault.save(value)
            guest = value
        }
    }

    func store(_ thread: Conversation, account: Bool) throws {
        var library = account ? enterprise : guest
        if let i = library.threads.firstIndex(where: { $0.id == thread.id }) { library.threads[i] = thread }
        else { library.threads.append(thread) }
        try commit(library, account: account)
    }

    func newChat(projectID: String? = nil) {
        activeID = nil
        activeProjectID = projectID
        lastReplyError = nil
        showDrawer = false
        panel = nil
    }

    func open(_ id: String) {
        guard let thread = conversation(id), !thread.removing else { return }
        activeID = id
        activeProjectID = thread.projectID
        lastReplyError = nil
        showDrawer = false
        panel = nil
    }

    func present(_ value: Panel) {
        showDrawer = false
        panel = value
    }

    func update(_ item: Conversation, change: (inout Conversation) -> Void) {
        guard var latest = conversation(item.id) else { return }
        change(&latest)
        do {
            try store(latest, account: inEnterprise(item.id))
            if latest.pending { synchronize() }
            else if latest.hasCloudCopy { scheduleWorkspaceSync() }
        } catch { self.error = HiError.message(error) }
    }

    func rename(_ item: Conversation, title: String) {
        guard !title.trimmed.isEmpty else { return }
        update(item) {
            $0.title = String(title.trimmed.unicodeScalars.prefix(512))
            $0.touch()
        }
    }

    func deleteLocal(_ item: Conversation) {
        guard let latest = conversation(item.id), latest.remoteID == nil, generatingID != item.id else { return }
        let account = inEnterprise(item.id)
        let folder = vault(item.id)
        var library = account ? enterprise : guest
        library.threads.removeAll { $0.id == item.id }
        do {
            try commit(library, account: account)
            folder.eraseFiles(item.id)
            drafts.removeValue(forKey: item.id)
            if activeID == item.id { newChat() }
        } catch { self.error = HiError.message(error) }
    }

    func selectModel(_ model: ModelChoice) {
        guard session != nil, models.contains(model) else { return }
        var library = enterprise
        if library.modelID != model.id { library.effort = nil }
        library.modelID = model.id
        if library.visionSelection == nil {
            library.automaticVisionID = catalog.vision(main: model.id, selection: nil, previous: library.automaticVisionID)?.id
        }
        do { try commit(library, account: true) }
        catch { self.error = HiError.message(error) }
    }

    func setEffort(_ value: String?) {
        var library = enterprise
        library.effort = value
        do { try commit(library, account: true) }
        catch { self.error = HiError.message(error) }
    }

    func configurePersonal(base: String, name: String, key: String, vision: Bool,
                           effort: PersonalEffort = .automatic) throws {
        try configurePersonal(PersonalModelDraft(base: base, model: name, key: key, vision: vision, effort: effort))
    }

    /// Validates and saves the personal model. A key that is stored for another server origin is not
    /// re-bound to this one unless `keyWasReentered` says the user typed it again for it.
    func configurePersonal(_ draft: PersonalModelDraft) throws {
        let endpoint = try Server.address(draft.base, allowPath: true)
        let model = draft.model.trimmed
        let key = draft.key.trimmed
        guard !model.isEmpty, model.count <= 256, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw HiError.detail(L10n.text("请填写有效的模型名称和 API Key。", "請填寫有效的模型名稱與 API Key。",
                                          "Enter a valid model name and API key."))
        }
        try checkPersonalCredential(base: endpoint, key: key, keyWasReentered: draft.keyWasReentered)
        var config = PersonalModel(base: endpoint, name: model, key: key, vision: draft.vision,
                                   effortByModel: personal?.effortByModel)
        config.effort = draft.effort
        try savePersonal(config)
        upsertPersonalProfile(base: endpoint, model: model, key: key, vision: draft.vision, effort: draft.effort,
                              name: draft.profileName)
    }

    func setPersonalEffort(_ value: PersonalEffort) {
        guard session == nil, var config = personal, config.effort != value else { return }
        config.effort = value
        do {
            try savePersonal(config)
            if let idx = personalProfiles.firstIndex(where: { $0.base == config.base && $0.model == config.name }) {
                personalProfiles[idx].effort = value
                try? keychain.write(personalProfiles, key: "personal_profiles")
            }
        } catch { self.error = HiError.message(error) }
    }

    private func savePersonal(_ config: PersonalModel) throws {
        try keychain.write(config, key: "personal")
        personal = config
    }

    func removePersonal() {
        do {
            if let active = personal {
                personalProfiles.removeAll { $0.base == active.base && $0.model == active.name }
                try? keychain.write(personalProfiles, key: "personal_profiles")
            }
            try keychain.remove("personal")
            personal = nil
        } catch { self.error = HiError.message(error) }
    }

    private func upsertPersonalProfile(base: URL, model: String, key: String, vision: Bool, effort: PersonalEffort,
                                       presetID: String? = nil, name: String? = nil, responses: Bool = false) {
        if let idx = personalProfiles.firstIndex(where: { $0.base == base && $0.model == model }) {
            personalProfiles[idx].key = key
            personalProfiles[idx].vision = vision
            personalProfiles[idx].effort = effort
            if let name, !name.trimmed.isEmpty { personalProfiles[idx].name = PersonalProfileName.clean(name) }
            if let presetID { personalProfiles[idx].presetID = presetID }
        } else {
            // Without a typed name the profile is listed under the server host.
            let custom = name.map { PersonalProfileName.clean($0) } ?? ""
            personalProfiles.append(PersonalProviderProfile(
                name: custom.isEmpty ? (base.host() ?? model) : custom,
                presetID: presetID,
                base: base,
                model: model,
                key: key,
                vision: vision,
                responses: responses,
                effort: effort
            ))
        }
        try? keychain.write(personalProfiles, key: "personal_profiles")
    }
}
