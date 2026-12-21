import SwiftUI

struct WelcomeView: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @Environment(\.themeAccent) private var themeAccent
    @Environment(\.colorScheme) private var colorScheme
    var embeddedInNavigationStack = false
    let onFinish: () -> Void

    @State private var step = 0
    @State private var presetID = ProviderPreset.catalog[0].id
    @State private var base = ProviderPreset.catalog[0].baseURL
    @State private var modelName = ProviderPreset.catalog[0].defaultModel
    @State private var apiKey = ""
    @State private var vision = ProviderPreset.catalog[0].visionDefault
    @State private var showPersonalForm = false

    private var content: some View {
        VStack(spacing: 0) {
            if step == 0 {
                introStep
            } else {
                setupStep
            }
            bottomBar
        }
        .background(Brand.paper.ignoresSafeArea())
        .tint(Brand.accent(for: themeAccent, colorScheme: colorScheme))
        .onChange(of: app.session) {
            if app.session != nil { onFinish() }
        }
    }

    var body: some View {
        let _ = appLanguage
        if embeddedInNavigationStack {
            content
                .fullScreenCover(item: Bindable(app).browser) { browser in
                    LoginBrowser(url: browser.url) { app.cancelLogin() }.ignoresSafeArea()
                }
        } else {
            NavigationStack {
                content
            }
            .fullScreenCover(item: Bindable(app).browser) { browser in
                LoginBrowser(url: browser.url) { app.cancelLogin() }.ignoresSafeArea()
            }
            .alert(AppName.displayName(for: appLanguage), isPresented: Binding(
                get: { app.error != nil && app.browser == nil },
                set: { if !$0 { app.error = nil } }
            )) {
                Button(L10n.text("知道了", "知道了", "OK"), role: .cancel) {}
            } message: {
                Text(app.error ?? "")
            }
        }
    }

    private var introStep: some View {
        ScrollView {
            VStack(spacing: 20) {
                HiMark(size: 96, animated: true)
                    .padding(.top, 28)
                VStack(spacing: 8) {
                    Text(L10n.text(
                        "你好，我是新氧豌豆（WanDot）",
                        "你好，我是新氧豌豆（WanDot）",
                        "Hi, I’m WanDot"
                    ))
                    .font(.title.weight(.bold))
                    .multilineTextAlignment(.center)
                    Text(L10n.text(
                        "你的个人与企业 AI 助手，手机与电脑协同工作。",
                        "你的個人與企業 AI 助理，手機與電腦協同工作。",
                        "Your personal and enterprise AI assistant across phone and desktop."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 12)

                VStack(spacing: 0) {
                    featureRow(
                        icon: "sparkles",
                        title: L10n.text("多模态对话与原生卡片", "多模態對話與原生卡片", "Multimodal chat & native cards"),
                        body: L10n.text("支持图片理解、PDF 与文档摘要、语音听写和交互式决策卡片。", "支援圖片理解、PDF 與文件摘要、語音聽寫和互動式決策卡片。", "Vision, PDF/text extraction, voice dictation, and interactive decision cards."),
                        first: true
                    )
                    featureRow(
                        icon: "icloud",
                        title: L10n.text("SoYoung Harness 企业同步", "SoYoung Harness 企業同步", "SoYoung Harness cloud sync"),
                        body: L10n.text("登录后同步企业对话和附件。服务器支持时，iOS 和 Android 还可共享记忆、人格、项目、常用任务和文本技能。", "登入後同步企業對話及附件。伺服器支援時，iOS 和 Android 還可共用記憶、人格、專案、常用任務和文字技能。", "Sign in to sync enterprise chats and attachments. Supported servers also share memories, persona, projects, saved tasks and text skills across iOS and Android.")
                    )
                    featureRow(
                        icon: "person.text.rectangle",
                        title: L10n.text("人格、记忆与专属技能", "人格、記憶與專屬技能", "Persona, memory & skills"),
                        body: L10n.text("自定义回答语气、长期偏好和可复用技能，教一次就能反复使用。", "自訂回答語氣、長期偏好與可重複使用技能，教一次就能反覆使用。", "Customize tone, long-term preferences, and reusable skills.")
                    )
                    featureRow(
                        icon: "clock",
                        title: L10n.text("定时计划与 MCP 扩展", "定時計畫與 MCP 擴充", "Scheduled plans & MCP tools"),
                        body: L10n.text("设置日程提醒一键执行任务，并连接远程 MCP 服务器扩展工具能力。", "設定行程提醒一鍵執行任務，並連線遠端 MCP 伺服器擴充工具能力。", "Set scheduled reminders and connect remote HTTP MCP tool servers.")
                    )
                }
                .background(Brand.fill, in: RoundedRectangle(cornerRadius: 16))
                .padding(.top, 6)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }

    private var setupStep: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .center, spacing: 10) {
                    Wordmark(height: 30)
                    Text(L10n.text("选择开始方式", "選擇開始方式", "Choose how to start"))
                        .font(.title2.weight(.bold))
                    Text(L10n.text(
                        "登录企业账号即可直接对话并同步记录，也可以填写个人 API 接口。",
                        "登入企業帳號即可直接對話並同步記錄，也可以填寫個人 API 介面。",
                        "Sign in with an enterprise account or configure your own OpenAI-compatible API."
                    ))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 20)

                if app.loginBusy {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(L10n.text("正在连接企业服务…", "正在連線企業服務…", "Connecting…"))
                        Spacer()
                        Button(L10n.text("取消", "取消", "Cancel")) { app.cancelLogin() }
                    }
                    .padding()
                    .background(Brand.fill, in: RoundedRectangle(cornerRadius: 14))
                } else {
                    Button { app.signIn() } label: {
                        Label(L10n.text("使用企业账号登录", "使用企業帳號登入", "Sign in with Enterprise"), systemImage: "person.crop.circle")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(Brand.paper)
                            .background(Brand.ink, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("welcome.enterprise")
                }

                VStack(alignment: .leading, spacing: 12) {
                    Button {
                        withAnimation { showPersonalForm.toggle() }
                    } label: {
                        HStack {
                            Label(L10n.text("配置个人模型", "設定個人模型", "Configure personal model"), systemImage: "slider.horizontal.3")
                                .font(.body.weight(.medium))
                            Spacer()
                            Image(systemName: showPersonalForm ? "chevron.up" : "chevron.down")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .background(Brand.fill, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)

                    if showPersonalForm {
                        VStack(spacing: 10) {
                            Picker(L10n.text("预设服务商", "預設服務商", "Preset"), selection: $presetID) {
                                ForEach(ProviderPreset.catalog) { item in
                                    Text(item.name).tag(item.id)
                                }
                            }
                            .onChange(of: presetID) {
                                if let preset = ProviderPreset.catalog.first(where: { $0.id == presetID }), !preset.baseURL.isEmpty {
                                    base = preset.baseURL
                                    modelName = preset.defaultModel
                                    vision = preset.visionDefault
                                }
                            }
                            TextField("https://.../v1", text: $base)
                                .textFieldStyle(.roundedBorder)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            TextField(L10n.text("模型 ID", "模型 ID", "Model ID"), text: $modelName)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            SecureField("API Key", text: $apiKey)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Toggle(L10n.text("支持图片输入", "支援圖片輸入", "Vision support"), isOn: $vision)
                            Button(L10n.text("保存并开始使用", "儲存並開始使用", "Save & start")) {
                                do {
                                    try app.configurePersonal(base: base, name: modelName, key: apiKey, vision: vision)
                                    onFinish()
                                } catch {
                                    app.error = HiError.message(error)
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(base.trimmed.isEmpty || modelName.trimmed.isEmpty)
                        }
                        .padding(14)
                        .background(Brand.fill, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }

    private func featureRow(icon: String, title: String, body: String, first: Bool = false) -> some View {
        VStack(spacing: 0) {
            if !first { Divider().padding(.leading, 56) }
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .medium))
                    .frame(width: 32, height: 32)
                    .background(Brand.paper, in: RoundedRectangle(cornerRadius: 9))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(body).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
    }

    private var bottomBar: some View {
        VStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(0..<2, id: \.self) { idx in
                    Capsule()
                        .fill(idx == step ? Brand.ink : Brand.hair)
                        .frame(width: idx == step ? 18 : 6, height: 6)
                }
            }
            if step == 0 {
                Text(L10n.text(
                    "本机历史与密钥默认仅保存在此设备。稍后可在设置中随时更改。",
                    "本機歷史與金鑰預設僅儲存在此裝置。稍後可在設定中隨時變更。",
                    "Local history and keys stay on this device. You can change settings anytime."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                Button {
                    withAnimation { step = 1 }
                } label: {
                    Text(L10n.text("开始使用", "開始使用", "Get Started"))
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(Brand.paper)
                        .background(Brand.ink, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("welcome.start")
            } else {
                HStack(spacing: 12) {
                    Button(L10n.text("上一步", "上一步", "Back")) {
                        withAnimation { step = 0 }
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Brand.fill, in: RoundedRectangle(cornerRadius: 14))

                    Button(L10n.text("稍后再说", "稍後再說", "Skip for now")) {
                        onFinish()
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Brand.fill, in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityIdentifier("welcome.skip")
                }
                .font(.body.weight(.medium))
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }
}
