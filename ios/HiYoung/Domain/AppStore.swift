import Foundation
import Observation

enum Panel: String, Identifiable, Hashable {
    case account, models, history, files, saved, settings, about, usage, archived
    case persona, memory, skills, teach, plans, mcp, backup, language, advanced, projects, welcome

    var id: Self { self }
    var title: String {
        switch self {
        case .account: L10n.text("企业账号", "企業帳號", "Enterprise Account")
        case .models: L10n.text("模型配置", "模型設定", "Models")
        case .history: L10n.text("云端记录", "雲端記錄", "Cloud History")
        case .files: L10n.text("文件", "檔案", "Files")
        case .saved: L10n.text("常用任务", "常用任務", "Saved Tasks")
        case .settings: L10n.text("设置", "設定", "Settings")
        case .about: "关于\(AppName.localized)"
        case .usage: L10n.text("用量与上下文", "用量與上下文", "Usage & Context")
        case .archived: L10n.text("已归档", "已封存", "Archived")
        case .persona: L10n.text("人格", "人格", "Persona")
        case .memory: L10n.text("记忆", "記憶", "Memory")
        case .skills: L10n.text("技能", "技能", "Skills")
        case .teach: L10n.text("教它做事", "教它做事", "Teach")
        case .plans: L10n.text("定时计划", "定時計畫", "Scheduled Plans")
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
    let enterpriseOrigin: URL
    var session: EnterpriseSession?
    var personal: PersonalModel?
    var personalProfiles = [PersonalProviderProfile]()
    var models = [ModelChoice]()
    var browser: AuthorizationRequest?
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
    var mcpTesting = Set<String>()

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
            UserDefaults.standard.removeObject(forKey: "onboardingDone")
        }
        #endif
        try? FileManager.default.removeItem(at: URL.temporaryDirectory.appending(path: "HiYoungPreview"))
        do { guest = try guestVault.load() }
        catch {
            libraryWritable = false
            self.error = "本机记录暂时无法读取。为保护原始数据，已暂停写入，请解锁后重试。"
            return
        }
        loadWorkspace()
        applyProxySetting()
        PlanScheduler.shared.installDelegate()
        PlanScheduler.shared.onReview = { [weak self] thread in self?.open(thread) }
        PlanScheduler.shared.onTriggerPlan = { [weak self] planID in
            self?.triggerScheduledPlan(planID)
        }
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
        guard libraryWritable else { throw HiError.detail("暂时无法保存本机记录。") }
        var folder = directory
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(workspace).write(to: workspaceFileURL, options: [.atomic, .completeFileProtection])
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
        guard libraryWritable else { throw HiError.detail("暂时无法保存本机记录。") }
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
        let endpoint = try Server.address(base, allowPath: true)
        guard !name.trimmed.isEmpty, name.count <= 256,
              key.trimmed.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw HiError.detail("请填写有效的模型名称和 API Key。")
        }
        var config = PersonalModel(base: endpoint, name: name.trimmed, key: key.trimmed, vision: vision,
                                   effortByModel: personal?.effortByModel)
        config.effort = effort
        try savePersonal(config)
        upsertPersonalProfile(base: endpoint, model: name.trimmed, key: key.trimmed, vision: vision, effort: effort)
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
            if let name, !name.trimmed.isEmpty { personalProfiles[idx].name = name.trimmed }
            if let presetID { personalProfiles[idx].presetID = presetID }
        } else {
            personalProfiles.append(PersonalProviderProfile(
                name: (name?.trimmed.isEmpty == false ? name!.trimmed : nil) ?? (base.host() ?? model),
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
