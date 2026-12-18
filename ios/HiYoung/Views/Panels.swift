import SwiftUI

struct Panels: View {
    let start: Panel
    @Environment(AppStore.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Panel] = []

    var body: some View {
        @Bindable var app = app
        NavigationStack(path: $path) {
            page(start)
                .navigationDestination(for: Panel.self) { next in page(next) }
        }
        .tint(Brand.ink)
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(app.loginBusy)
        .fullScreenCover(item: $app.browser) { browser in
            LoginBrowser(url: browser.url) { app.cancelLogin() }.ignoresSafeArea()
        }
        .onDisappear { if app.browser == nil && app.loginBusy { app.cancelLogin() } }
        .modifier(Feedback(inPanel: true))
    }

    @ViewBuilder
    private func page(_ destination: Panel) -> some View {
        Group {
            switch destination {
            case .account: AccountPanel()
            case .models: ModelsPanel()
            case .history: HistoryPanel()
            case .files: FilesPanel()
            case .saved: SavedPanel()
            case .settings: SettingsPanel()
            case .about: AboutPanel()
            case .usage: UsagePanel()
            case .archived: ArchivePanel()
            }
        }
        .navigationTitle(destination.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { app.cancelLogin(); dismiss() }
            }
        }
    }
}

private struct SettingsPanel: View {
    @Environment(AppStore.self) private var app
    @AppStorage("appearance") private var appearance = 0

    var body: some View {
        Form {
            Section {
                NavigationLink(value: Panel.account) {
                    HStack(spacing: 14) {
                        HiMark(size: 40, animated: false)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.session?.name ?? "登录企业账号").font(.headline)
                            Text(app.session?.tenantName ?? "iYoung Harness").font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 6)
                }
            }
            Section {
                NavigationLink(value: Panel.models) {
                    LabeledContent {
                        Text(app.model?.label ?? "未配置").lineLimit(1)
                    } label: { Label("模型配置", systemImage: "cpu") }
                }
                NavigationLink("云端记录", value: Panel.history)
                NavigationLink("文件", value: Panel.files)
                NavigationLink("已归档", value: Panel.archived)
            }
            Section {
                Picker("外观", selection: $appearance) {
                    Text("跟随系统").tag(0)
                    Text("浅色").tag(1)
                    Text("深色").tag(2)
                }
                NavigationLink("关于 iYoung", value: Panel.about)
            }
        }
    }
}

private struct AccountPanel: View {
    @Environment(AppStore.self) private var app
    @State private var address = ""
    @State private var editing = false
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
                        Text("登录企业账号").font(.title3.weight(.semibold))
                        Text("与电脑共用企业模型、对话和附件。")
                            .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 22)
            }
            .listRowBackground(Color.clear)
            if let session = app.session {
                Section {
                    LabeledContent("服务地址", value: session.origin.host() ?? "")
                    NavigationLink(value: Panel.models) {
                        LabeledContent("可用模型", value: "\(app.models.count)")
                    }
                    NavigationLink("云端记录", value: Panel.history)
                }
                if let reason = app.modelError { Section { Text(reason).font(.footnote).foregroundStyle(.secondary) } }
                Section {
                    Button("退出企业账号", role: .destructive) { logout = true }.accessibilityIdentifier("enterprise.signout")
                } footer: { Text("退出后将隐藏此账号的企业模型、会话和附件。再次登录同一账号后可继续使用。") }
            } else {
                Section {
                    if app.loginBusy {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text("正在连接企业服务…").font(.subheadline)
                            Spacer()
                            Button("取消") { app.cancelLogin() }
                        }
                    } else {
                        Button { app.signIn(address: address) } label: {
                            Label("使用企业账号登录", systemImage: "person.crop.circle")
                                .font(.body.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48)
                                .foregroundStyle(Brand.paper).background(Brand.ink, in: RoundedRectangle(cornerRadius: 14))
                        }.buttonStyle(.plain).accessibilityIdentifier("enterprise.signin")
                    }
                } footer: {
                    Text("在系统浏览器完成授权。新企业对话与附件原件自动同步，旧会话由你逐条选择。")
                }
                .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                Section {
                    DisclosureGroup("企业服务地址", isExpanded: $editing) {
                        TextField("https://", text: $address).keyboardType(.URL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("enterprise.address")
                        Button("恢复默认地址") { address = Server.standard }
                    }
                    .disabled(app.loginBusy)
                } footer: {
                    if !editing { Text(address).lineLimit(1) }
                }
                Section {
                    NavigationLink(value: Panel.models) { Label("配置个人模型", systemImage: "slider.horizontal.3") }
                } footer: { Text("未登录时，个人模型的对话只保存在本机。") }
            }
        }
        .onAppear { if address.isEmpty { address = app.server } }
        .alert("退出企业账号？", isPresented: $logout) {
            Button("取消", role: .cancel) {}
            Button("退出", role: .destructive) { app.leave() }
        } message: {
            Text(app.enterprise.pendingCount == 0 ? "退出将停止当前同步。" : "尚有 \(app.enterprise.pendingCount) 条未同步的更改，下次登录后会继续。")
        }
    }
}

struct PersonalEffortPicker: View {
    @Binding var selection: PersonalEffort

    var body: some View {
        Picker("推理强度", selection: $selection) {
            ForEach(PersonalEffort.allCases, id: \.self) { level in
                Text(level.label).tag(level)
            }
        }
    }
}

private struct ModelsPanel: View {
    @Environment(AppStore.self) private var app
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

    var body: some View {
        Form {
            if let session = app.session {
                Section {
                    ForEach(app.models) { model in
                        Button { app.selectModel(model) } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(model.label).font(.body.weight(.medium)).foregroundStyle(Brand.ink)
                                    Text([model.vision ? "图文" : "文本", model.streams ? "流式" : nil,
                                          model.contextWindow.map { "\($0 / 1000)K 上下文" }].compactMap { $0 }.joined(separator: " · "))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if app.model?.id == model.id { Image(systemName: "checkmark.circle.fill") }
                            }.padding(.vertical, 3).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityValue(app.model?.id == model.id ? "已选择" : "未选择")
                        .accessibilityAddTraits(app.model?.id == model.id ? .isSelected : [])
                    }
                    if app.modelBusy { HStack { ProgressView(); Text("正在获取模型…").foregroundStyle(.secondary) } }
                    if let reason = app.modelError { Text(reason).font(.subheadline).foregroundStyle(.secondary) }
                    Button { app.loadModels() } label: { Label("刷新模型", systemImage: "arrow.clockwise") }
                        .disabled(app.modelBusy)
                } header: { Text(session.tenantName) } footer: {
                    Text("可用模型由企业统一配置。你的选择仅应用于这台 iPhone。")
                }
                if let model = app.model, !model.efforts.isEmpty {
                    Picker("推理强度", selection: Binding(get: { app.enterprise.effort ?? "" },
                                                         set: { app.setEffort($0.isEmpty ? nil : $0) })) {
                        Text("默认").tag("")
                        ForEach(model.efforts, id: \.self) { Text($0).tag($0) }
                    }
                }
            } else {
                Section {
                    NavigationLink(value: Panel.account) { Label("登录后获取企业模型", systemImage: "building.2") }
                }
                Section {
                    TextField("服务地址，包含 /v1", text: $base).keyboardType(.URL)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("personal.base")
                    TextField("模型 ID", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("personal.model")
                    SecureField("API Key", text: $apiKey).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("personal.key")
                    Toggle("支持图片输入", isOn: $vision)
                } header: { Text("个人模型") } footer: {
                    Text("使用兼容 OpenAI Chat Completions 的接口。请填写可信服务地址，密钥只存在本机钥匙串。")
                }
                Section {
                    PersonalEffortPicker(selection: effort)
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("personal.effort")
                        .disabled(preferenceKey == nil)
                } footer: {
                    Text(preferenceKey == nil ? "填写服务地址和模型 ID 后可选择推理强度。" : "默认跟随服务端，不发送推理强度参数。各模型支持的档位可能不同。")
                }
                Section {
                    Button("保存并使用") {
                        do {
                            try app.configurePersonal(base: base, name: name, key: apiKey, vision: vision,
                                                      effort: effort.wrappedValue)
                            app.panel = nil
                        } catch { app.error = HiError.message(error) }
                    }
                    .disabled(base.trimmed.isEmpty || name.trimmed.isEmpty)
                    if app.personal != nil {
                        Button("移除个人模型", role: .destructive) { remove = true }
                    }
                }
            }
        }
        .onAppear {
            if let config = app.personal, app.session == nil {
                base = config.base.absoluteString
                name = config.name
                apiKey = config.key
                vision = config.vision
            }
        }
        .onChange(of: base) {
            if let config = app.personal, base != config.base.absoluteString, apiKey == config.key { apiKey = "" }
        }
        .alert("移除个人模型和密钥？", isPresented: $remove) {
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) {
                app.removePersonal()
                if app.personal == nil { edits.removeAll(); apiKey = ""; base = ""; name = ""; vision = false }
            }
        }
    }
}
