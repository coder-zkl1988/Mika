import SwiftUI

struct MCPServersPanel: View {
    @Environment(AppStore.self) private var app
    @Environment(\.appLanguage) private var appLanguage
    @State private var editingServer: MCPServerConfig?
    @State private var showNew = false

    var body: some View {
        let _ = appLanguage
        List {
            if !app.workspace.mcpServers.isEmpty {
                Section(L10n.text("已添加的服务器", "已新增的伺服器", "Configured servers")) {
                    ForEach(app.workspace.mcpServers) { server in
                        NavigationLink {
                            MCPServerManageView(serverID: server.id)
                        } label: {
                            HStack(spacing: 10) {
                                statusDot(for: server)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(server.name).font(.body.weight(.medium))
                                    Text(serverSubtitle(server)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { server.enabled },
                                    set: { _ in app.toggleMCPServer(id: server.id) }
                                ))
                                .labelsHidden()
                            }
                        }
                    }
                }
            }

            Section {
                ForEach(MCPPreset.catalog) { preset in
                    Button {
                        editingServer = MCPServerConfig(
                            name: preset.id == "custom" ? "" : preset.name,
                            url: preset.url,
                            transport: preset.transport,
                            presetID: preset.id == "custom" ? nil : preset.id
                        )
                        showNew = true
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(preset.name).foregroundStyle(Brand.ink).font(.body.weight(.medium))
                            Text(preset.summary).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text(L10n.text("目录与添加", "目錄與新增", "Catalog"))
            } footer: {
                Text(L10n.text(
                    "iOS 端支持连接远程 HTTPS Streamable HTTP / SSE MCP 服务器；开启后可在个人或企业对话中自动调用其工具。",
                    "iOS 端支援連線遠端 HTTPS Streamable HTTP / SSE MCP 伺服器；開啟後可在個人或企業對話中自動呼叫其工具。",
                    "iOS supports remote HTTPS Streamable HTTP / SSE MCP servers. Enabled server tools are available in chat."
                ))
            }
        }
        .task {
            await app.testAllEnabledMCPServers()
        }
        .sheet(isPresented: $showNew) {
            if let initial = editingServer {
                MCPServerEditorView(config: initial, existingToken: "") { updated, token in
                    app.saveMCPServer(updated, token: token)
                    showNew = false
                } onCancel: { showNew = false }
            }
        }
    }

    @ViewBuilder
    private func statusDot(for server: MCPServerConfig) -> some View {
        if app.mcpTesting.contains(server.id) {
            ProgressView().controlSize(.mini)
        } else if !server.enabled {
            Circle().fill(Brand.hair).frame(width: 8, height: 8)
        } else if let health = app.mcpHealth[server.id] {
            Circle().fill(health.ok ? Color.green : Color.red).frame(width: 8, height: 8)
        } else {
            Circle().fill(Color.orange).frame(width: 8, height: 8)
        }
    }

    private func serverSubtitle(_ server: MCPServerConfig) -> String {
        if !server.enabled { return L10n.text("已停用", "已停用", "Disabled") }
        if app.mcpTesting.contains(server.id) { return L10n.text("正在检查连接…", "正在檢查連線…", "Checking…") }
        if let health = app.mcpHealth[server.id] {
            if health.ok {
                return L10n.text("\(health.tools.count) 个工具可用", "\(health.tools.count) 個工具可用", "\(health.tools.count) tools ready")
            }
            return health.message ?? L10n.text("连接失败", "連線失敗", "Connection failed")
        }
        return server.url
    }
}

private struct MCPServerManageView: View {
    @Environment(AppStore.self) private var app
    @Environment(\.dismiss) private var dismiss
    let serverID: String
    @State private var showEdit = false

    private var server: MCPServerConfig? {
        app.workspace.mcpServers.first(where: { $0.id == serverID })
    }

    var body: some View {
        if let server {
            List {
                Section(L10n.text("连接状态", "連線狀態", "Connection")) {
                    LabeledContent(L10n.text("地址", "位址", "URL"), value: server.url)
                    LabeledContent(L10n.text("传输方式", "傳輸方式", "Transport"), value: server.transport.label)
                    Toggle(L10n.text("启用", "啟用", "Enabled"), isOn: Binding(
                        get: { server.enabled },
                        set: { _ in app.toggleMCPServer(id: server.id) }
                    ))
                    Button {
                        Task { await app.testMCPServer(server.id) }
                    } label: {
                        HStack {
                            if app.mcpTesting.contains(server.id) { ProgressView().padding(.trailing, 6) }
                            Text(L10n.text("测试连接", "測試連線", "Test connection"))
                        }
                    }
                    .disabled(app.mcpTesting.contains(server.id))
                    if let health = app.mcpHealth[server.id], !health.ok, let msg = health.message {
                        Text(msg).font(.caption).foregroundStyle(.red)
                    }
                }

                if let health = app.mcpHealth[server.id], !health.tools.isEmpty {
                    Section(L10n.text("可用工具 · \(health.tools.count)", "可用工具 · \(health.tools.count)", "Tools · \(health.tools.count)")) {
                        ForEach(health.tools) { tool in
                            let allowed = server.allowedTools?.contains(tool.name) ?? true
                            Toggle(isOn: Binding(
                                get: { allowed },
                                set: { next in
                                    var updated = server
                                    var list = updated.allowedTools ?? health.tools.map(\.name)
                                    if next {
                                        if !list.contains(tool.name) { list.append(tool.name) }
                                    } else {
                                        list.removeAll { $0 == tool.name }
                                    }
                                    updated.allowedTools = list.count == health.tools.count ? nil : list
                                    app.saveMCPServer(updated, token: nil, retest: false)
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tool.name).font(.subheadline.weight(.medium))
                                    if !tool.description.isEmpty {
                                        Text(tool.description).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                    }
                                }
                            }
                        }
                    }
                }

                Section {
                    Button(L10n.text("编辑配置", "編輯設定", "Edit configuration")) { showEdit = true }
                    Button(L10n.text("删除服务器", "刪除伺服器", "Delete server"), role: .destructive) {
                        app.deleteMCPServer(id: server.id)
                        dismiss()
                    }
                }
            }
            .navigationTitle(server.name)
            .sheet(isPresented: $showEdit) {
                MCPServerEditorView(config: server, existingToken: app.mcpTokens[server.id] ?? "") { updated, token in
                    app.saveMCPServer(updated, token: token)
                    showEdit = false
                } onCancel: { showEdit = false }
            }
        }
    }
}

private struct MCPServerEditorView: View {
    @State var config: MCPServerConfig
    @State var token: String
    let onSave: (MCPServerConfig, String?) -> Void
    let onCancel: () -> Void

    init(config: MCPServerConfig, existingToken: String, onSave: @escaping (MCPServerConfig, String?) -> Void, onCancel: @escaping () -> Void) {
        _config = State(initialValue: config)
        _token = State(initialValue: existingToken)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.text("服务器", "伺服器", "Server")) {
                    TextField(L10n.text("名称", "名稱", "Name"), text: $config.name)
                    TextField("https://...", text: $config.url)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Picker(L10n.text("传输协议", "傳輸協定", "Transport"), selection: $config.transport) {
                        ForEach(MCPTransport.allCases, id: \.self) { t in
                            Text(t.label).tag(t)
                        }
                    }
                }
                Section(L10n.text("认证", "驗證", "Authentication")) {
                    SecureField("Bearer Token (optional)", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Stepper(L10n.text("超时：\(config.timeoutSec) 秒", "逾時：\(config.timeoutSec) 秒", "Timeout: \(config.timeoutSec)s"), value: $config.timeoutSec, in: 10...180, step: 5)
                }
            }
            .navigationTitle(config.name.isEmpty ? L10n.text("添加 MCP 服务器", "新增 MCP 伺服器", "Add MCP Server") : config.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.text("取消", "取消", "Cancel"), action: onCancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("保存", "儲存", "Save")) {
                        onSave(config, token)
                    }
                    .disabled(config.name.trimmed.isEmpty || (try? Server.address(config.url, allowPath: true)) == nil)
                }
            }
        }
    }
}
