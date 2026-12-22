import SwiftUI

struct DevicesPanel: View {
    @Environment(AppStore.self) private var app
    @State private var question = ""
    @State private var address = ""
    @State private var draft = ""
    @State private var confirm = false
    @State private var scan = false
    @State private var scanFailed = false
    var body: some View {
        let link = app.deviceLink
        Form {
            NavigationLink(Panel.taskWindow.title, value: Panel.taskWindow).accessibilityIdentifier("devices.window")
            Section { Toggle(L10n.text("锁屏与灵动岛实时活动","鎖定畫面與動態島即時動態","Live Activities"),isOn:Binding(get:{app.live.enabled},set:{app.live.enabled=$0})) }
            Section {
                Toggle(
                    L10n.text("允许设备连接", "允許裝置連線", "Allow device connections"),
                    isOn: Binding(get: { link.active }, set: { if $0 { link.enable(app) } else { link.disable() } })
                ).accessibilityIdentifier("device.enable")
                if app.session != nil && !link.paired {
                    Toggle(
                        L10n.text("远程访问（云端中转）", "遠端存取（雲端中繼）", "Remote access via cloud"),
                        isOn: Binding(get: { link.remoteAccess }, set: { link.allowRemote($0) })
                    )
                    .accessibilityIdentifier("device.remote")
                }
                if link.active {
                    LabeledContent(L10n.text("连接状态", "連線狀態", "Connection"), value: link.state)
                    if !link.paired && link.remoteAccess {
                        Text(
                            app.session == nil
                                ? L10n.text("登录企业账号后可以使用云端中转。", "登入企業帳號後可以使用雲端中繼。", "Sign in for cloud relay.")
                                : link.cloud
                                    ? L10n.text("云端中转可用", "雲端中繼可用", "Cloud relay available")
                                    : L10n.text("正在连接云端…", "正在連線至雲端…", "Connecting to relay…")
                        ).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let error = link.error { Text(error).foregroundStyle(.red) }
                }
            } footer: {
                Text(
                    L10n.text(
                        "在电脑端打开「我的设备」。同一局域网优先直连，其他网络通过同账号的企业服务中转文字。投屏仅在局域网直连时可用。",
                        "在電腦端開啟「我的裝置」。同一區域網路優先直連，其他網路透過同帳號的企業服務中繼文字。僅直連時可投影。",
                        "Open My devices on the computer. Text prefers a direct local connection and can fall back to the same enterprise account. Screen sharing stays local."
                    ))
            }
            if link.active && !link.paired {
                Section(L10n.text("附近的电脑", "附近的電腦", "Nearby computers")) {
                    if link.nearby.isEmpty { ProgressView(L10n.text("正在查找", "正在尋找", "Searching")) }
                    ForEach(link.nearby.keys.sorted(), id: \.self) { name in
                        Button(name, systemImage: "desktopcomputer") { if let target = link.nearby[name] { link.connect(target) } }
                    }
                }
                Section {
                    if DeviceScanner.available {
                        Button(L10n.text("扫描配对二维码", "掃描配對 QR 碼", "Scan pairing code"), systemImage: "qrcode.viewfinder") {
                            scan = true
                        }
                    }
                    if scanFailed {
                        Text(L10n.text("相机暂不可用，请手动粘贴地址。", "相機暫時無法使用，請手動貼上位址。", "Camera unavailable. Paste the address instead."))
                    }
                    TextField(L10n.text("粘贴电脑连接地址", "貼上電腦連線位址", "Paste desktop address"), text: $address)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("device.address")
                    Button(L10n.text("配对", "配對", "Pair")) { if let target = LocalDesktop(address.trimmed) { link.connect(target) } }
                        .disabled(LocalDesktop(address.trimmed) == nil).accessibilityIdentifier("device.connect")
                }
            }
            if link.paired {
                Section {
                    Label(link.name, systemImage: "desktopcomputer")
                    if !link.connected {
                        Text(link.code).font(.title.bold().monospaced()).accessibilityIdentifier("device.code")
                        if !link.accepted {
                            Button(L10n.text("配对码一致，允许连接", "配對碼一致，允許連線", "Codes match, allow")) { link.approve() }
                                .accessibilityIdentifier("device.approve")
                        }
                    }
                    if link.connected {
                        Toggle(L10n.text("允许这台电脑发起任务、传送文件并使用已授权的工具", "允許此電腦發起任務、傳送檔案並使用已授權的工具", "Allow tasks, files and configured tools until disconnected"), isOn: Binding(get: { link.taskAccess }, set: { link.taskAccess = $0 }))
                        Text(L10n.text("断开后失效。云端连接时任务数据经过企业中转。", "中斷後失效。雲端連線時任務資料經企業中繼。", "Cloud connections relay task data through your enterprise service.")).font(.footnote)
                    }
                    if link.direct {
                        Button(
                            link.sharing || link.sharingPending
                                ? L10n.text("停止投屏", "停止投影", "Stop sharing") : L10n.text("开始投屏", "開始投影", "Start sharing"),
                            systemImage: "rectangle.on.rectangle"
                        ) {
                            if link.sharing || link.sharingPending { link.stopSharing() } else { confirm = true }
                        }.accessibilityIdentifier("device.mirror")
                    }
                    Button(L10n.text("断开连接", "中斷連線", "Disconnect"), role: .destructive) { link.disconnect() }
                }
                if link.direct && !link.desktopModels.models.isEmpty {
                    let models = link.desktopModels
                    Section(L10n.text("共享模型 · 计入电脑账号用量", "共享模型 · 計入電腦帳號用量", "Shared models · billed to the desktop account")) {
                        ForEach(models.turns) { turn in
                            Text(verbatim: (turn.role == "user" ? "↑ " : "↓ ") + turn.text).textSelection(.enabled)
                        }
                        if models.failed { Text(L10n.text("请求中断，请检查电脑端授权。", "請求中斷，請檢查電腦端授權。", "Request interrupted. Check desktop access.")) }
                        TextField(L10n.text("输入问题后选择模型", "輸入問題後選擇模型", "Ask a model below"), text: $question, axis: .vertical)
                        ForEach(models.models) { model in
                            Button(model.name) { models.ask(question, using: model); question = "" }
                                .disabled(models.running || question.trimmed.isEmpty || question.utf16.count > 4000)
                        }
                        if models.running { Button(L10n.text("停止生成", "停止產生", "Stop")) { models.stop() } }
                        if !models.turns.isEmpty { Button(L10n.text("清空对话", "清空對話", "Clear chat")) { models.reset() } }
                    }.onDisappear { question = "" }
                }
                if link.connected {
                    Section {
                        TextField(L10n.text("发送到电脑", "傳送至電腦", "Message computer"), text: $draft, axis: .vertical)
                            .accessibilityIdentifier("device.text")
                        Button(L10n.text("发送", "傳送", "Send")) {
                            link.sendText(draft)
                            draft = ""
                        }.disabled(link.pending || draft.trimmed.isEmpty || draft.utf16.count > 4096).accessibilityIdentifier(
                            "device.send")
                        ForEach(Array(link.lines.reversed())) { row in
                            VStack(alignment: .leading) {
                                Text(verbatim: (row.incoming ? "↓ " : "↑ ") + row.text).textSelection(.enabled)
                                if row.incoming {
                                    Button(L10n.text("作为新对话草稿打开", "開啟為新對話草稿", "Open as chat draft")) {
                                        if app.drafts[app.freshID].map({ !$0.text.isEmpty || !$0.files.isEmpty }) == true {
                                            app.error = L10n.text("请先处理当前草稿。", "請先處理目前草稿。", "Finish the current draft first.")
                                            return
                                        }
                                        app.newChat()
                                        app.draft.text = row.text
                                    }.font(.footnote)
                                }
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $scan) {
            NavigationStack {
                DeviceScanner { target in
                    scan = false
                    scanFailed = target == nil
                    if let target { link.connect(target) }
                }
                .navigationTitle(L10n.text("扫描配对二维码", "掃描配對 QR 碼", "Scan pairing code"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(L10n.text("取消", "取消", "Cancel")) { scan = false } }
                }
            }
        }
        .onChange(of: link.paired) { draft = "" }
        .confirmationDialog(
            L10n.text(
                "将当前应用画面分享给已配对电脑？切到后台或断开局域网会停止投屏。", "將目前應用程式畫面分享給已配對電腦？進入背景或中斷區域網路會停止投影。",
                "Share this app with the paired computer? Sharing stops in the background or when the local connection ends."),
            isPresented: $confirm, titleVisibility: .visible
        ) {
            Button(L10n.text("开始投屏", "開始投影", "Start sharing")) { link.startSharing() }
        }
    }
}
