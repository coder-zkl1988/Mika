import Foundation
import Observation

enum Panel: String, Identifiable, Hashable {
    case account, models, history, files, saved, settings, about, usage, archived
    var id: Self { self }
    var title: String {
        switch self {
        case .account: "企业账号"
        case .models: "模型配置"
        case .history: "云端记录"
        case .files: "文件"
        case .saved: "常用任务"
        case .settings: "设置"
        case .about: "关于 iYoung"
        case .usage: "对话用量与上下文"
        case .archived: "已归档"
        }
    }
}

struct ChatDraft: Equatable {
    var text = ""
    var files = [Attachment]()
}

@MainActor
@Observable
final class AppStore {
    let api: HarnessAPI
    let keychain: Keychain
    let directory: URL
    let guestVault: Vault
    var accountVault: Vault?
    var guest = Library()
    var enterprise = Library()
    var session: EnterpriseSession?
    var personal: PersonalModel?
    var models = [ModelChoice]()
    var server: String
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
    var freshID = Identifier.make()
    var drafts = [String:ChatDraft]()
    var lastReplyError: String?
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

    @ObservationIgnored var login: BrowserLogin?
    @ObservationIgnored var loginTask: Task<Void,Never>?
    @ObservationIgnored var refreshTask: Task<EnterpriseSession, Error>?
    @ObservationIgnored var syncTask: Task<Void,Never>?
    @ObservationIgnored var replyTask: Task<Void,Never>?
    @ObservationIgnored var loadingTask: Task<Void,Never>?
    @ObservationIgnored var importTask: Task<Void,Never>?
    @ObservationIgnored var fileTasks = [String:Task<Void,Never>]()
    @ObservationIgnored var generation = UUID()
    @ObservationIgnored var sendGeneration = UUID()
    @ObservationIgnored var syncAgain = false

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "HiYoung"),
         keychain: Keychain = Keychain(), api: HarnessAPI = HarnessAPI()) {
        self.directory = directory
        self.keychain = keychain
        self.api = api
        guestVault = Vault(root: directory)
        server = UserDefaults.standard.string(forKey: "harnessOrigin") ?? Server.standard
    }

    func start() {
        guard !launchReady else { return }
        launchReady = true
        try? FileManager.default.removeItem(at: URL.temporaryDirectory.appending(path: "HiYoungPreview"))
        do { guest = try guestVault.load() }
        catch {
            libraryWritable = false
            self.error = "本机记录暂时无法读取。为保护原始数据，已暂停写入，请解锁后重试。"
            return
        }
        do {
            personal = try keychain.read(PersonalModel.self, key: "personal")
            if let saved = try keychain.read(EnterpriseSession.self, key: "enterprise") {
                if saved.refreshExpires > Date() {
                    try activate(saved)
                } else {
                    try keychain.remove("enterprise")
                    error = HiError.expired.localizedDescription
                }
            }
        } catch { self.error = HiError.message(error) }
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

    func newChat() {
        activeID = nil
        lastReplyError = nil
        showDrawer = false
        panel = nil
    }

    func open(_ id: String) {
        guard let thread = conversation(id), !thread.removing else { return }
        activeID = id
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
    }

    func setPersonalEffort(_ value: PersonalEffort) {
        guard session == nil, var config = personal, config.effort != value else { return }
        config.effort = value
        do { try savePersonal(config) }
        catch { self.error = HiError.message(error) }
    }

    private func savePersonal(_ config: PersonalModel) throws {
        try keychain.write(config, key: "personal")
        personal = config
    }

    func removePersonal() {
        do {
            try keychain.remove("personal")
            personal = nil
        } catch { self.error = HiError.message(error) }
    }
}
