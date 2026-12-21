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
                MCPServerEditorView(config: initial, existingToken: "", existingHeaders: [:]) { updated, token, headers, reentered in
                    do {
                        try app.saveMCPServer(updated, token: token, headers: headers, secretsReentered: reentered)
                        showNew = false
                    } catch { app.error = HiError.message(error) }
                } onCancel: { showNew = false }
            }
        }
    }

    @ViewBuilder
    private func statusDot(for server: MCPServerConfig) -> some View {
        if app.mcpTesting[server.id] != nil {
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
        if app.mcpTesting[server.id] != nil { return L10n.text("正在检查连接…", "正在檢查連線…", "Checking…") }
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
                            if app.mcpTesting[server.id] != nil { ProgressView().padding(.trailing, 6) }
                            Text(L10n.text("测试连接", "測試連線", "Test connection"))
                        }
                    }
                    .disabled(app.mcpTesting[server.id] != nil)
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
                                    do { try app.saveMCPServer(updated, token: nil, retest: false) }
                                    catch { app.error = HiError.message(error) }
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
                        do {
                            try app.deleteMCPServer(id: server.id)
                            dismiss()
                        } catch { app.error = HiError.message(error) }
                    }
                }
            }
            .navigationTitle(server.name)
            .sheet(isPresented: $showEdit) {
                MCPServerEditorView(config: server, existingToken: app.mcpTokens[server.id] ?? "",
                                    existingHeaders: app.mcpHeaderValues[server.id] ?? [:]) { updated, token, headers, reentered in
                    do {
                        try app.saveMCPServer(updated, token: token, headers: headers, secretsReentered: reentered)
                        showEdit = false
                    } catch { app.error = HiError.message(error) }
                } onCancel: { showEdit = false }
            }
        }
    }
}

private struct MCPServerEditorView: View {
    @State var config: MCPServerConfig
    @State var token: String
    @State var headerFields: [MCPHeaderField]
    /// Secrets as loaded from the Keychain. They belong to `secretsOrigin` and are only kept while the
    /// server stays on that origin.
    @State private var savedToken: String
    @State private var savedHeaders: [String: String]
    @State private var secretsOrigin: String?
    @State private var secretsBound: Bool
    let onSave: (MCPServerConfig, String?, [String: String], Bool) -> Void
    let onCancel: () -> Void

    init(config: MCPServerConfig, existingToken: String, existingHeaders: [String: String],
         onSave: @escaping (MCPServerConfig, String?, [String: String], Bool) -> Void, onCancel: @escaping () -> Void) {
        _config = State(initialValue: config)
        _token = State(initialValue: existingToken)
        _headerFields = State(initialValue: Self.rows(from: existingHeaders))
        _savedToken = State(initialValue: existingToken)
        _savedHeaders = State(initialValue: existingHeaders)
        let origin = CredentialOrigin.of(config.url)
        _secretsOrigin = State(initialValue: origin)
        _secretsBound = State(initialValue: origin != nil)
        self.onSave = onSave
        self.onCancel = onCancel
    }

    private static func rows(from headers: [String: String]) -> [MCPHeaderField] {
        headers.keys.sorted().map { MCPHeaderField(name: $0, value: headers[$0] ?? "") }
    }

    private var headerError: String? {
        do {
            _ = try MCPHTTPHeader.resolve(headerFields)
            return nil
        } catch let failure as MCPHTTPHeader.Failure {
            return failure.message
        } catch {
            return HiError.message(error)
        }
    }

    private var canSave: Bool {
        !config.name.trimmed.isEmpty
            && (try? Server.address(config.url, allowPath: true)) != nil
            && headerError == nil
    }

    /// True when the user typed a token or header value for this edit instead of keeping the loaded ones.
    private var secretsReentered: Bool {
        let headers = (try? MCPHTTPHeader.resolve(headerFields)) ?? [:]
        let expectedHeaders = secretsBound ? savedHeaders : [:]
        let expectedToken = secretsBound ? savedToken : ""
        return token.trimmed != expectedToken.trimmed || headers != expectedHeaders
    }

    /// Secrets are only kept while the server stays on the origin they were saved for.
    private func trackOrigin(in address: String) {
        let bound = secretsOrigin != nil && CredentialOrigin.of(address) == secretsOrigin
        guard bound != secretsBound else { return }
        secretsBound = bound
        token = bound ? savedToken : ""
        headerFields = Self.rows(from: bound ? savedHeaders : [:])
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
                Section {
                    SecureField(L10n.text("Bearer Token（可选）", "Bearer Token（選填）", "Bearer Token (optional)"), text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Stepper(L10n.text("超时：\(config.timeoutSec) 秒", "逾時：\(config.timeoutSec) 秒", "Timeout: \(config.timeoutSec)s"), value: $config.timeoutSec, in: 10...180, step: 5)
                } header: {
                    Text(L10n.text("认证", "驗證", "Authentication"))
                } footer: {
                    Text(L10n.text("令牌和请求头值保存在本机钥匙串。它们不参与同步或诊断，只有勾选导出密钥时才会写入备份。",
                                   "權杖和請求標頭值儲存在本機鑰匙圈。不參與同步或診斷，只有勾選匯出金鑰時才會寫入備份。",
                                   "Tokens and header values are stored in the device Keychain, excluded from sync and diagnostics, and backed up only if you choose to include keys."))
                }
                Section {
                    ForEach($headerFields) { $field in
                        VStack(alignment: .leading, spacing: 6) {
                            TextField(L10n.text("名称，如 X-Api-Key", "名稱，如 X-Api-Key", "Name, e.g. X-Api-Key"), text: $field.name)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            SecureField(L10n.text("值", "值", "Value"), text: $field.value)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                headerFields.removeAll { $0.id == $field.wrappedValue.id }
                            } label: {
                                Label(L10n.text("删除", "刪除", "Delete"), systemImage: "trash")
                            }
                        }
                    }
                    if headerFields.count < MCPHTTPHeader.maxCount {
                        Button {
                            headerFields.append(MCPHeaderField())
                        } label: {
                            Label(L10n.text("添加请求头", "新增請求標頭", "Add header"), systemImage: "plus")
                        }
                        .accessibilityIdentifier("mcp.header.add")
                    }
                } header: {
                    Text(L10n.text("自定义请求头", "自訂請求標頭", "Custom HTTP headers"))
                } footer: {
                    if let headerError {
                        Text(headerError).foregroundStyle(.red)
                    } else {
                        Text(L10n.text("用于网关或企业代理要求的附加请求头，例如 X-Api-Key。更换服务器主机后，令牌和请求头需要重新填写。",
                                       "用於閘道或企業代理要求的附加請求標頭，例如 X-Api-Key。更換伺服器主機後，權杖與請求標頭需要重新填寫。",
                                       "Extra headers required by a gateway or corporate proxy, such as X-Api-Key. After the server host changes, enter the token and headers again."))
                    }
                }
            }
            .onChange(of: config.url) { _, address in trackOrigin(in: address) }
            .navigationTitle(config.name.isEmpty ? L10n.text("添加 MCP 服务器", "新增 MCP 伺服器", "Add MCP Server") : config.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L10n.text("取消", "取消", "Cancel"), action: onCancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("保存", "儲存", "Save")) {
                        onSave(config, token, (try? MCPHTTPHeader.resolve(headerFields)) ?? [:], secretsReentered)
                    }
                    .disabled(!canSave)
                }
            }
        }
    }
}
