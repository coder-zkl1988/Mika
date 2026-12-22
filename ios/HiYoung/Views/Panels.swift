import SwiftUI

struct Panels: View {
    let start: Panel
    @Environment(AppStore.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appLanguage) private var appLanguage
    @Environment(\.themeAccent) private var themeAccent
    @Environment(\.colorScheme) private var colorScheme
    @State private var path: [Panel] = []

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $path) {
            page(start)
                .navigationDestination(for: Panel.self) { next in page(next) }
        }
        .tint(Brand.accent(for: themeAccent, colorScheme: colorScheme))
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(app.loginBusy)
        .background { LoginBrowser() }
        .onDisappear { if app.browser == nil && app.loginBusy { app.cancelLogin() } }
        .modifier(Feedback(inPanel: true))
    }

    @ViewBuilder
    private func page(_ destination: Panel) -> some View {
        let _ = appLanguage
        Group {
            switch destination {
            case .taskWindow: WindowPanel()
            case .devices: DevicesPanel()
            case .channels: MessagingPanel()
            case .web: WebBrowserPanel(browser: app.webBrowser)
            case .account: AccountPanel()
            case .models: ModelsPanel()
            case .history: HistoryPanel()
            case .files: FilesPanel()
            case .saved: SavedPanel()
            case .settings: SettingsPanel()
            case .about: AboutPanel()
            case .usage: UsagePanel()
            case .archived: ArchivePanel()
            case .persona: PersonaPanel()
            case .memory: MemoryPanel()
            case .skills: SkillsPanel()
            case .teach: TeachPanel()
            case .plans: PlansPanel()
            case .mcp: MCPServersPanel()
            case .backup: BackupPanel()
            case .language: LanguageAppearancePanel()
            case .advanced: AdvancedPanel()
            case .projects: ProjectsPanel()
            case .welcome: WelcomeView(embeddedInNavigationStack: true) { dismiss() }
            }
        }
        .navigationTitle(destination.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L10n.text("完成", "完成", "Done")) { app.cancelLogin(); dismiss() }
            }
        }
    }
}

private struct SettingsSearchItem: Identifiable {
    let id: String
    let title: String
    let keywords: String
    let icon: String
    let panel: Panel
}

private struct SettingsPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("appLanguage") private var appLanguageRaw = AppLanguage.system.rawValue
    @State private var search = ""

    private var versionName: String {
        AppBuildInfo.versionName
    }

    private var personaSummary: String {
        let p = app.workspace.persona
        if p.isDefault { return PersonaBase.default.label }
        if !p.nickname.trimmed.isEmpty { return p.nickname.trimmed }
        return p.base != .default ? p.base.label : L10n.text("已调整", "已調整", "Custom")
    }

    private var currentLanguage: AppLanguage {
        AppLanguage(storedValue: appLanguageRaw)
    }

    private var searchItems: [SettingsSearchItem] {
        [
            SettingsSearchItem(id: "devices", title: Panel.devices.title, keywords: "局域网 远程访问 连接电脑 投屏 desktop mirror", icon: "desktopcomputer", panel: .devices),
            SettingsSearchItem(id: "channels", title: Panel.channels.title, keywords: "微信 wechat telegram discord slack bot", icon: "bubble.left", panel: .channels),
            SettingsSearchItem(id: "browser", title: Panel.web.title, keywords: "web browser 网页 網頁", icon: "globe", panel: .web),
            SettingsSearchItem(id: "account", title: L10n.text("企业账号", "企業帳號", "Enterprise Account"), keywords: "login enterprise harness soyoung", icon: "person.crop.circle", panel: .account),
            SettingsSearchItem(id: "models", title: L10n.text("模型配置", "模型設定", "Model Settings"), keywords: "model api key openai deepseek reasoning effort", icon: "cpu", panel: .models),
            SettingsSearchItem(id: "usage", title: L10n.text("Token 用量与上下文", "Token 用量與上下文", "Token Usage"), keywords: "token usage chart stats context", icon: "chart.bar", panel: .usage),
            SettingsSearchItem(id: "mcp", title: L10n.text("MCP 服务器", "MCP 伺服器", "MCP Servers"), keywords: "mcp server tool http sse context7", icon: "link", panel: .mcp),
            SettingsSearchItem(id: "skills", title: L10n.text("技能", "技能", "Skills"), keywords: "skill markdown import teach", icon: "wrench.and.screwdriver", panel: .skills),
            SettingsSearchItem(id: "teach", title: Panel.teach.title, keywords: "教它做事 teach workflow skill", icon: "hand.raised", panel: .teach),
            SettingsSearchItem(id: "plans", title: Panel.plans.title, keywords: "定时计划 定時計畫 schedule plan notification reminder", icon: "clock", panel: .plans),
            SettingsSearchItem(id: "persona", title: L10n.text("人格", "人格", "Persona"), keywords: "persona nickname tone emoji style prompt", icon: "person", panel: .persona),
            SettingsSearchItem(id: "memory", title: L10n.text("记忆", "記憶", "Memory"), keywords: "memory fact preference procedure", icon: "book", panel: .memory),
            SettingsSearchItem(id: "history", title: Panel.history.title, keywords: "云端记录 雲端記錄 sync cloud history upload", icon: "icloud", panel: .history),
            SettingsSearchItem(id: "files", title: L10n.text("文件", "檔案", "Files"), keywords: "files attachments library", icon: "doc.text", panel: .files),
            SettingsSearchItem(id: "projects", title: L10n.text("项目", "專案", "Projects"), keywords: "projects folder workspace", icon: "folder", panel: .projects),
            SettingsSearchItem(id: "saved", title: Panel.saved.title, keywords: "saved tasks template prompts", icon: "star", panel: .saved),
            SettingsSearchItem(id: "archived", title: L10n.text("已归档", "已封存", "Archived"), keywords: "archived conversations", icon: "archivebox", panel: .archived),
            SettingsSearchItem(id: "language", title: L10n.text("语言与外观", "語言與外觀", "Language & Appearance"), keywords: "language appearance theme dark light accent skin background", icon: "globe", panel: .language),
            SettingsSearchItem(id: "backup", title: L10n.text("备份与数据", "備份與資料", "Backup & Data"), keywords: "backup export restore zip import", icon: "externaldrive", panel: .backup),
            SettingsSearchItem(id: "advanced", title: L10n.text("高级", "進階", "Advanced"), keywords: "proxy network socks http cache welcome", icon: "slider.horizontal.3", panel: .advanced),
            SettingsSearchItem(id: "about", title: L10n.text("关于\(AppName.displayName(for: appLanguage))", "關於\(AppName.displayName(for: appLanguage))", "About \(AppName.displayName(for: appLanguage))"), keywords: "about version diagnostics license notice beta", icon: "info.circle", panel: .about),
        ]
    }

    var body: some View {
        let q = search.trimmed
        Form {
            if !q.isEmpty {
                let hits = searchItems.filter {
                    $0.title.localizedCaseInsensitiveContains(q) || $0.keywords.localizedCaseInsensitiveContains(q)
                }
                Section(L10n.text("搜索结果", "搜尋結果", "Results")) {
                    if hits.isEmpty {
                        Text(L10n.text("没有匹配的设置项", "沒有符合的設定項目", "No matching settings")).foregroundStyle(.secondary)
                    } else {
                        ForEach(hits) { item in
                            NavigationLink(value: item.panel) {
                                Label(item.title, systemImage: item.icon)
                            }
                        }
                    }
                }
            } else {
                Section {
                    NavigationLink(value: Panel.account) {
                        HStack(spacing: 14) {
                            HiMark(size: 40, animated: false)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(app.session?.name ?? L10n.text("登录企业账号", "登入企業帳號", "Sign in with Enterprise")).font(.headline)
                                Text(app.session?.tenantName ?? "SoYoung Harness").font(.subheadline).foregroundStyle(.secondary)
                            }
                        }.padding(.vertical, 6)
                    }
                    .accessibilityIdentifier("settings.account")
                }
                Section {
                    NavigationLink(value: Panel.models) {
                        LabeledContent {
                            Text(app.model?.label ?? L10n.text("未配置", "未設定", "Not set")).lineLimit(1)
                        } label: { Label(L10n.text("模型配置", "模型設定", "Models"), systemImage: "cpu") }
                    }
                    .accessibilityIdentifier("settings.models")
                    NavigationLink(value: Panel.usage) {
                        Label(L10n.text("Token 用量与上下文", "Token 用量與上下文", "Token Usage"), systemImage: "chart.bar")
                    }
                }
                Section {
                    NavigationLink(value: Panel.mcp) {
                        LabeledContent {
                            Text("\(app.workspace.mcpServers.count)").foregroundStyle(.secondary)
                        } label: { Label(L10n.text("MCP 服务器", "MCP 伺服器", "MCP Servers"), systemImage: "link") }
                    }
                    NavigationLink(value: Panel.skills) {
                        LabeledContent {
                            Text("\(app.workspace.skills.count)").foregroundStyle(.secondary)
                        } label: { Label(L10n.text("技能", "技能", "Skills"), systemImage: "wrench.and.screwdriver") }
                    }
                    NavigationLink(value: Panel.plans) {
                        LabeledContent {
                            Text("\(app.workspace.plans.filter(\.enabled).count)").foregroundStyle(.secondary)
                        } label: { Label(Panel.plans.title, systemImage: "clock") }
                    }
                }
                Section(L10n.text("连接与设备", "連線與裝置", "Connections and devices")) {
                    NavigationLink(value: Panel.channels) {
                        LabeledContent {
                            let count = app.channels?.connected ?? 0
                            Text(count == 0 ? ChannelStatus.off.title : L10n.text("已连接 \(count) 个", "已連線 \(count) 個", "\(count) connected"))
                        } label: { Label { Text(Panel.channels.title) } icon: { ChannelGlyph().frame(width: 22, height: 22) } }
                    }.accessibilityIdentifier("settings.channels")
                    NavigationLink(value: Panel.devices) {
                        LabeledContent { Text(app.deviceLink.state) } label: { Label(Panel.devices.title, systemImage: "desktopcomputer") }
                    }.accessibilityIdentifier("settings.devices")
                    NavigationLink(value: Panel.web) { Label(Panel.web.title, systemImage: "globe") }
                        .accessibilityIdentifier("settings.browser")
                }
                Section {
                    NavigationLink(value: Panel.persona) {
                        LabeledContent {
                            Text(personaSummary).foregroundStyle(.secondary)
                        } label: { Label(L10n.text("人格", "人格", "Persona"), systemImage: "person") }
                    }
                    NavigationLink(value: Panel.memory) {
                        LabeledContent {
                            Text("\(app.workspace.memories.count)").foregroundStyle(.secondary)
                        } label: { Label(L10n.text("记忆", "記憶", "Memory"), systemImage: "book") }
                    }
                }
                Section {
                    NavigationLink(Panel.history.title, value: Panel.history)
                    NavigationLink(L10n.text("文件", "檔案", "Files"), value: Panel.files)
                    NavigationLink(L10n.text("项目", "專案", "Projects"), value: Panel.projects)
                    NavigationLink(Panel.saved.title, value: Panel.saved)
                    NavigationLink(L10n.text("已归档", "已封存", "Archived"), value: Panel.archived)
                }
                Section {
                    Picker(L10n.text("外观", "外觀", "Appearance"), selection: $appearance) {
                        Text(L10n.text("跟随系统", "跟隨系統", "System")).tag(0)
                        Text(L10n.text("浅色", "淺色", "Light")).tag(1)
                        Text(L10n.text("深色", "深色", "Dark")).tag(2)
                    }
                    NavigationLink(value: Panel.language) {
                        LabeledContent {
                            Text(currentLanguage.nativeName).lineLimit(1).foregroundStyle(.secondary)
                        } label: {
                            Label(L10n.text("语言与外观", "語言與外觀", "Language & Appearance"), systemImage: "globe")
                        }
                    }
                }
                Section {
                    NavigationLink(value: Panel.backup) {
                        Label(L10n.text("备份与数据", "備份與資料", "Backup & Data"), systemImage: "externaldrive")
                    }
                    NavigationLink(value: Panel.advanced) {
                        Label(L10n.text("高级", "進階", "Advanced"), systemImage: "slider.horizontal.3")
                    }
                }
                Section {
                    NavigationLink(value: Panel.about) {
                        LabeledContent(L10n.text("关于\(AppName.displayName(for: appLanguage))", "關於\(AppName.displayName(for: appLanguage))", "About \(AppName.displayName(for: appLanguage))"), value: versionName)
                    }
                    .accessibilityIdentifier("settings.about")
                }
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: L10n.text("搜索设置", "搜尋設定", "Search settings"))
    }
}

struct AccountPanel: View {
    @Environment(AppStore.self) private var app
    @State private var logout = false

    var body: some View {
        Form {
            Section {
                VStack(spacing: 12) {
                    Wordmark(height: 34)
                    if let user = app.session {
                        Text(user.name).font(.title3.weight(.semibold))
                        Text(user.tenantName).foregroundStyle(.secondary)
                    } else {
                        Text(L10n.text("登录企业账号", "登入企業帳號", "Sign in with Enterprise")).font(.title3.weight(.semibold))
                        Text(L10n.text("与电脑共用企业模型、对话和附件。", "與電腦共用企業模型、對話和附件。", "Share enterprise models, chats, and attachments with desktop."))
                            .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 22)
            }
            .listRowBackground(Color.clear)
            if let session = app.session {
                Section {
                    LabeledContent(L10n.text("服务地址", "服務位址", "Server"), value: session.origin.host() ?? "")
                    NavigationLink(value: Panel.models) {
                        LabeledContent(L10n.text("可用模型", "可用模型", "Models"), value: "\(app.models.count)")
                    }
                    NavigationLink(Panel.history.title, value: Panel.history)
                }
                if !app.models.isEmpty {
                    Section(L10n.text("企业模型", "企業模型", "Enterprise models")) {
                        ForEach(app.models) { model in
                            Button { app.selectModel(model) } label: {
                                HStack {
                                    Text(model.label).foregroundStyle(Brand.ink)
                                    Spacer()
                                    if app.model?.id == model.id {
                                        Image(systemName: "checkmark.circle.fill")
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if let reason = app.modelError { Section { Text(reason).font(.footnote).foregroundStyle(.secondary) } }
                Section {
                    Button(L10n.text("退出企业账号", "登出企業帳號", "Sign out"), role: .destructive) { logout = true }.accessibilityIdentifier("enterprise.signout")
                } footer: { Text(L10n.text("退出后将隐藏此账号的企业模型、会话和附件。再次登录同一账号后可继续使用。", "登出後將隱藏此帳號的企業模型、會話和附件。再次登入同一帳號後可繼續使用。", "Signing out hides this account's enterprise models, chats, and attachments.")) }
            } else {
                Section {
                    if let pending = app.pendingAuthorization, app.browser == nil {
                        ManualEnterpriseLogin(request: pending).id(pending.id)
                    } else if app.loginBusy {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text(L10n.text("正在连接企业服务…", "正在連線企業服務…", "Connecting…")).font(.subheadline)
                            Spacer()
                            Button(L10n.text("取消", "取消", "Cancel")) { app.cancelLogin() }
                        }
                    } else {
                        Button { app.signIn() } label: {
                            Label(L10n.text("使用企业账号登录", "使用企業帳號登入", "Sign in with Enterprise"), systemImage: "person.crop.circle")
                                .font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
                                .foregroundStyle(Brand.paper).background(Brand.ink, in: RoundedRectangle(cornerRadius: 14))
                        }.buttonStyle(.plain).accessibilityIdentifier("enterprise.signin")
                    }
                } footer: {
                    Text(L10n.text("在系统浏览器完成授权。新企业对话与附件原件自动同步，旧会话由你逐条选择。", "在系統瀏覽器完成授權。新企業對話與附件原件自動同步，舊會話由你逐條選擇。", "Authorize in the system browser. New enterprise chats and attachments sync automatically. You choose which older chats to upload.") + "\n" + L10n.workspaceSyncNotice)
                }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                Section {
                    NavigationLink(value: Panel.models) { Label(L10n.text("配置个人模型", "設定個人模型", "Configure personal model"), systemImage: "slider.horizontal.3") }
                } footer: { Text(L10n.text("未登录时，个人模型的对话只保存在本机。", "未登入時，個人模型的對話只儲存在本機。", "When signed out, personal model chats stay on this device.")) }
            }
        }
        .alert(L10n.text("退出企业账号？", "登出企業帳號？", "Sign out?"), isPresented: $logout) {
            Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) {}
            Button(L10n.text("退出", "登出", "Sign out"), role: .destructive) { app.leave() }
        } message: {
            Text(app.enterprise.pendingCount == 0
                 ? L10n.text("退出将停止当前同步。", "登出將停止目前同步。", "Signing out stops sync.")
                 : L10n.text("尚有 \(app.enterprise.pendingCount) 条未同步的更改，下次登录后会继续。", "尚有 \(app.enterprise.pendingCount) 條未同步的變更，下次登入後會繼續。", "\(app.enterprise.pendingCount) pending changes will resume after signing in again."))
        }
    }
}

struct PersonalEffortPicker: View {
    @Binding var selection: PersonalEffort

    var body: some View {
        Picker(L10n.text("推理强度", "推理強度", "Reasoning effort"), selection: $selection) {
            ForEach(PersonalEffort.allCases, id: \.self) { level in
                Text(level.label).tag(level)
            }
        }
    }
}

private struct ModelsPanel: View {
    @Environment(AppStore.self) private var app
    @State private var presetID = ProviderPreset.catalog[0].id
    @State private var base = ""
    @State private var name = ""
    @State private var apiKey = ""
    @State private var vision = false
    @State private var remove = false
    @State private var edits: [String: PersonalEffort] = [:]

    private var preferenceKey: String? {
        guard let endpoint = try? Server.address(base, allowPath: true), !name.trimmed.isEmpty else { return nil }
        return PersonalModel.preferenceKey(endpoint, name.trimmed)
    }

    private var effort: Binding<PersonalEffort> {
        Binding(get: {
            guard let key = preferenceKey else { return .automatic }
            let saved = app.personal?.effortByModel?[key] ?? ""
            return edits[key] ?? PersonalEffort(rawValue: saved) ?? .automatic
        }, set: { value in
            if let key = preferenceKey { edits[key] = value }
        })
    }

    @State private var profileName = ""
    /// The key loaded from a saved profile and the server origin it may be sent to. The key is cleared
    /// once the user points the editor at another origin.
    @State private var loadedKey = ""
    @State private var keyOrigin: String?
    @State private var renaming: PersonalProviderProfile?
    @State private var renameText = ""
    @State private var testing = false
    @State private var testResult: PersonalConnectionResult?
    @State private var testTask: Task<Void, Never>?

    /// What the editor currently shows. The key counts as re-entered once it differs from the loaded one.
    private var draft: PersonalModelDraft {
        let entered = apiKey.trimmed
        return PersonalModelDraft(base: base, model: name, key: apiKey, vision: vision, effort: effort.wrappedValue,
                                  profileName: profileName, keyWasReentered: !entered.isEmpty && entered != loadedKey.trimmed)
    }

    /// Fills the editor from a saved profile. Its key is bound to the profile's server origin.
    private func load(_ profile: PersonalProviderProfile) {
        base = profile.base.absoluteString
        name = profile.model
        apiKey = profile.key
        loadedKey = profile.key
        keyOrigin = CredentialOrigin.of(profile.base)
        vision = profile.vision
        profileName = profile.name
        testResult = nil
    }

    /// Tests what is currently typed. Nothing is saved.
    @MainActor
    private func testConnection() {
        testTask?.cancel()
        testResult = nil
        testing = true
        let current = draft
        testTask = Task {
            let result = await app.testPersonalConnection(current)
            guard !Task.isCancelled else { return }
            if current == draft { testResult = result }
            testing = false
        }
    }

    var body: some View {
        Form {
            if let session = app.session {
                Section {
                    ForEach(app.models) { model in
                        Button { app.selectModel(model) } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(model.label).font(.body.weight(.medium)).foregroundStyle(Brand.ink)
                                    Text([model.vision ? L10n.text("图文", "圖文", "Vision") : L10n.text("文本", "文字", "Text"),
                                          model.streams ? L10n.text("流式", "串流", "Stream") : nil,
                                          model.contextWindow.map { L10n.text("\($0 / 1000)K 上下文", "\($0 / 1000)K 上下文", "\($0 / 1000)K context") }].compactMap { $0 }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if app.model?.id == model.id { Image(systemName: "checkmark.circle.fill") }
                            }.padding(.vertical, 3).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(app.model?.id == model.id ? L10n.text("已选择", "已選擇", "Selected") : L10n.text("未选择", "未選擇", "Not selected"))
                        .accessibilityAddTraits(app.model?.id == model.id ? .isSelected : [])
                    }
                    if app.modelBusy { HStack { ProgressView(); Text(L10n.text("正在获取模型…", "正在取得模型…", "Loading models…")).foregroundStyle(.secondary) } }
                    if let reason = app.modelError { Text(reason).font(.subheadline).foregroundStyle(.secondary) }
                    Button { app.loadModels() } label: { Label(L10n.text("刷新模型", "重新整理模型", "Refresh models"), systemImage: "arrow.clockwise") }
                        .disabled(app.modelBusy)
                } header: { Text(session.tenantName) } footer: {
                    Text(L10n.text("可用模型由企业统一配置。你的选择仅应用于这台 iPhone。", "可用模型由企業統一設定。你的選擇僅套用於這台 iPhone。", "Available models are managed by your organization."))
                }
                if let model = app.model, !model.efforts.isEmpty {
                    Picker(L10n.text("推理强度", "推理強度", "Reasoning effort"), selection: Binding(get: { app.enterprise.effort ?? "" },
                                                         set: { app.setEffort($0.isEmpty ? nil : $0) })) {
                        Text(L10n.text("默认", "預設", "Default")).tag("")
                        ForEach(model.efforts, id: \.self) { Text($0).tag($0) }
                    }
                }
            } else {
                Section {
                    NavigationLink(value: Panel.account) { Label(L10n.text("登录后获取企业模型", "登入後取得企業模型", "Sign in for enterprise models"), systemImage: "building.2") }
                }
                if !app.personalProfiles.isEmpty {
                    Section(L10n.text("已保存的个人配置", "已儲存的個人設定", "Saved personal profiles")) {
                        ForEach(app.personalProfiles) { profile in
                            let active = app.personal?.base == profile.base && app.personal?.name == profile.model
                            Button {
                                app.selectPersonalProfile(profile.id)
                                load(profile)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(profile.name).foregroundStyle(Brand.ink).font(.body.weight(.medium))
                                        Text("\(profile.model) · \(profile.base.host() ?? "")").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if active { Image(systemName: "checkmark.circle.fill") }
                                }
                            }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button {
                                    renameText = profile.name
                                    renaming = profile
                                } label: {
                                    Label(L10n.text("重命名", "重新命名", "Rename"), systemImage: "pencil")
                                }
                                .tint(.blue)
                                Button(L10n.text("删除", "刪除", "Delete"), role: .destructive) {
                                    app.deletePersonalProfile(profile.id)
                                }
                            }
                        }
                    }
                }
                Section {
                    Menu {
                        ForEach(ProviderPreset.catalog) { preset in
                            Button(preset.name) {
                                presetID = preset.id
                                if !preset.baseURL.isEmpty { base = preset.baseURL }
                                if !preset.defaultModel.isEmpty { name = preset.defaultModel }
                                vision = preset.visionDefault
                            }
                        }
                    } label: {
                        LabeledContent {
                            Text(L10n.text("快速填入", "快速填入", "Fill preset")).foregroundStyle(.secondary)
                        } label: {
                            Label(L10n.text("服务商目录", "服務商目錄", "Provider catalog"), systemImage: "square.grid.2x2")
                        }
                    }
                    TextField(L10n.text("服务地址，包含 /v1", "服務位址，包含 /v1", "Server address, including /v1"), text: $base).keyboardType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("personal.base")
                    TextField(L10n.text("模型 ID", "模型 ID", "Model ID"), text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("personal.model")
                    SecureField(L10n.text("API Key", "API Key", "API Key"), text: $apiKey).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("personal.key")
                    TextField(L10n.text("配置名称（可选）", "設定名稱（選填）", "Profile name (optional)"), text: $profileName)
                        .accessibilityIdentifier("personal.profileName")
                    Toggle(L10n.text("支持图片输入", "支援圖片輸入", "Vision support"), isOn: $vision)
                } header: {
                    Text(L10n.text("个人模型", "個人模型", "Personal model"))
                } footer: {
                    Text(L10n.text("使用兼容 OpenAI Chat Completions 的接口。请填写可信服务地址，密钥只存在本机钥匙串。",
                                   "使用相容 OpenAI Chat Completions 的介面。請填寫可信的服務位址，金鑰只存在本機鑰匙圈。",
                                   "Uses an OpenAI Chat Completions compatible endpoint. Enter a trusted server address; the key is stored only in the device Keychain."))
                }
                Section {
                    PersonalEffortPicker(selection: effort)
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("personal.effort")
                        .disabled(preferenceKey == nil)
                } footer: {
                    Text(preferenceKey == nil
                         ? L10n.text("填写服务地址和模型 ID 后可选择推理强度。", "填寫服務位址與模型 ID 後可選擇推理強度。", "Enter the server address and model ID to choose a reasoning effort.")
                         : L10n.text("默认跟随服务端，不发送推理强度参数。各模型支持的档位可能不同。",
                                     "預設跟隨伺服器，不傳送推理強度參數。各模型支援的檔位可能不同。",
                                     "By default the server decides and no effort is sent. Supported levels vary by model."))
                }
                Section {
                    Button {
                        testConnection()
                    } label: {
                        HStack {
                            if testing { ProgressView().padding(.trailing, 6) }
                            Text(L10n.text("测试连接", "測試連線", "Test connection"))
                        }
                    }
                    .disabled(testing || base.trimmed.isEmpty || name.trimmed.isEmpty)
                    .accessibilityIdentifier("personal.test")
                    if let testResult {
                        Text(testResult.message)
                            .font(.footnote)
                            .foregroundStyle(testResult.ok ? Color.green : Color.red)
                            .accessibilityIdentifier("personal.testResult")
                    }
                    Button(L10n.text("保存并使用", "儲存並使用", "Save and use")) {
                        do {
                            try app.configurePersonal(draft)
                            app.panel = nil
                        } catch { app.error = HiError.message(error) }
                    }
                    .disabled(base.trimmed.isEmpty || name.trimmed.isEmpty)
                    if app.personal != nil {
                        Button(L10n.text("移除个人模型", "移除個人模型", "Remove personal model"), role: .destructive) { remove = true }
                    }
                } footer: {
                    Text(L10n.text("测试会用当前填写的内容发送一条极短的消息，不会保存配置。更换主机后，不会把已保存的密钥发往新的主机。",
                                   "測試會用目前填寫的內容傳送一則極短的訊息，不會儲存設定。更換主機後，不會把已儲存的金鑰傳送到新的主機。",
                                   "The test sends one very short message with the values entered here and saves nothing. A saved key is never sent to a different host."))
                }
            }
            Section {
                NavigationLink(value: Panel.usage) {
                    Label(L10n.text("查看 Token 用量", "查看 Token 用量", "View Token Usage"), systemImage: "chart.bar")
                }
            }
        }
        .onAppear {
            if let config = app.personal, app.session == nil {
                base = config.base.absoluteString
                name = config.name
                apiKey = config.key
                loadedKey = config.key
                keyOrigin = CredentialOrigin.of(config.base)
                vision = config.vision
                profileName = app.personalProfiles.first { $0.base == config.base && $0.model == config.name }?.name ?? ""
            }
        }
        .onChange(of: base) { _, address in
            testResult = nil
            // The loaded key belongs to the origin it was saved for. Never carry it to another host.
            if !apiKey.trimmed.isEmpty, apiKey == loadedKey, CredentialOrigin.of(address) != keyOrigin {
                apiKey = ""
                loadedKey = ""
            }
        }
        .onChange(of: name) { _, _ in testResult = nil }
        .onChange(of: apiKey) { _, _ in testResult = nil }
        .onDisappear { testTask?.cancel() }
        .alert(L10n.text("移除个人模型和密钥？", "移除個人模型與金鑰？", "Remove the personal model and its key?"), isPresented: $remove) {
            Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) {}
            Button(L10n.text("移除", "移除", "Remove"), role: .destructive) {
                app.removePersonal()
                if app.personal == nil {
                    edits.removeAll(); apiKey = ""; loadedKey = ""; base = ""; name = ""; vision = false
                    profileName = ""; testResult = nil
                }
            }
        }
        .alert(L10n.text("重命名个人配置", "重新命名個人設定", "Rename profile"),
               isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }),
               presenting: renaming) { profile in
            TextField(L10n.text("名称", "名稱", "Name"), text: $renameText)
            Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) {}
            Button(L10n.text("保存", "儲存", "Save")) { app.renamePersonalProfile(id: profile.id, to: renameText) }
        } message: { _ in
            Text(L10n.text("名称只用于在这台设备上区分已保存的配置。", "名稱只用於在這台裝置上區分已儲存的設定。",
                           "The name only tells saved profiles apart on this device."))
        }
    }
}
