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
            if !link.paired {
                Section(L10n.text("连接电脑", "連接電腦", "Connect a computer")) {
                    Text(L10n.text(
                        "在电脑侧栏底部点「连接手机」。同一网络下可扫码连接，也可开启设备连接后选择附近的电脑。",
                        "在電腦側欄底部點「連接手機」。同一網路可掃碼連線，也可開啟裝置連線後選擇附近的電腦。",
                        "Choose Connect phone at the bottom of the computer sidebar. On the same network, scan its code or enable device connections and choose a nearby computer."
                    )).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("device.instructions")
                    if DeviceScanner.available {
                        Button(L10n.text("扫描配对二维码", "掃描配對 QR 碼", "Scan pairing code"), systemImage: "qrcode.viewfinder") {
                            scanFailed = false
                            scan = true
                        }.accessibilityIdentifier("device.scan")
                    }
                    if scanFailed {
                        Text(L10n.text("相机暂不可用，请手动粘贴地址。", "相機暫時無法使用，請手動貼上位址。", "Camera unavailable. Paste the address instead."))
                    }
                }
            }
            if link.paired && !link.connected {
                Section {
                    Label(link.name, systemImage: "desktopcomputer")
                    Text(link.code).font(.title.bold().monospaced()).accessibilityIdentifier("device.code")
                    if link.accepted {
                        Text(L10n.text("请在电脑上确认连接。", "請在電腦上確認連線。", "Confirm the connection on your computer."))
                    } else {
                        Button(L10n.text("配对码一致，允许连接", "配對碼一致，允許連線", "Codes match, allow")) { link.approve() }
                            .accessibilityIdentifier("device.approve")
                    }
                    Button(L10n.text("取消配对", "取消配對", "Cancel pairing"), role: .cancel) { link.disconnect() }
                }
            }
            Section {
                if app.session != nil {
                    Toggle(L10n.text("同账号设备可发现", "同帳號裝置可發現", "Discoverable by my account"), isOn: Binding(
                        get: { link.discovery.visible }, set: { link.discovery.setVisible($0) }))
                        .accessibilityIdentifier("device.discovery")
                    if let row = link.discovery.pending {
                        Text(row.name + " · " + row.code)
                        Button(L10n.text("允许本次中转连接", "允許本次中繼連線", "Allow relay connection")) { link.discovery.decide(row, 1) }
                        Button(L10n.text("拒绝", "拒絕", "Decline")) { link.discovery.decide(row, 0) }
                    }
                }
                Toggle(
                    L10n.text("允许设备连接", "允許裝置連線", "Allow device connections"),
                    isOn: Binding(get: { link.active }, set: { if $0 { link.enable(app) } else { link.discovery.setVisible(false); link.disable() } })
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
            }
            if link.active && !link.paired {
                Section(L10n.text("附近的电脑", "附近的電腦", "Nearby computers")) {
                    if link.nearby.isEmpty { ProgressView(L10n.text("正在查找", "正在尋找", "Searching")) }
                    ForEach(link.nearby.keys.sorted(), id: \.self) { name in
                        Button(name, systemImage: "desktopcomputer") { if let target = link.nearby[name] { link.connect(target) } }
                    }
                }
                Section {
                    DisclosureGroup(L10n.text("手动输入地址", "手動輸入位址", "Enter address manually")) {
                        TextField(L10n.text("粘贴电脑连接地址", "貼上電腦連線位址", "Paste desktop address"), text: $address)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("device.address")
                        Button(L10n.text("配对", "配對", "Pair")) { if let target = LocalDesktop(address.trimmed) { link.connect(target) } }
                            .disabled(LocalDesktop(address.trimmed) == nil).accessibilityIdentifier("device.connect")
                    }
                }
            }
            if link.connected {
                Section {
                    Label(link.name, systemImage: "desktopcomputer")
                    Toggle(L10n.text("允许这台电脑发起任务、传送文件并使用已授权的工具", "允許此電腦發起任務、傳送檔案並使用已授權的工具", "Allow tasks, files and configured tools until disconnected"), isOn: Binding(get: { link.taskAccess }, set: { link.taskAccess = $0 }))
                    Text(L10n.text("断开后失效。云端连接时任务数据经过企业中转。", "中斷後失效。雲端連線時任務資料經企業中繼。", "Cloud connections relay task data through your enterprise service.")).font(.footnote)
                    if link.trustRequested {
                        Text(L10n.text("允许这台电脑下次通过局域网免配对码重连？操作权限每次单独确认。", "允許這部電腦下次透過區域網路免配對碼重連？操作權限每次單獨確認。", "Skip the code for this computer on the local network? Permissions still require approval."))
                        Button(L10n.text("信任", "信任", "Trust")) { link.confirmTrust(true) }
                        Button(L10n.text("取消", "取消", "Cancel")) { link.confirmTrust(false) }
                    }
                    if link.trusted {
                        Button(L10n.text("解除电脑信任", "解除電腦信任", "Forget computer")) { link.forgetDesktop() }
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
                if link.taskAccess { Section { PhoneTaskSync(outbox: link.outbox) } }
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
            NavigationLink(Panel.taskWindow.title, value: Panel.taskWindow).accessibilityIdentifier("devices.window")
            Section { Toggle(L10n.text("锁屏与灵动岛实时活动","鎖定畫面與動態島即時動態","Live Activities"),isOn:Binding(get:{app.live.enabled},set:{app.live.enabled=$0})) }
        }
        .sheet(isPresented: $scan) {
            NavigationStack {
                DeviceScanner { target in
                    scan = false
                    scanFailed = target == nil
                    if let target {
                        if !link.active { link.enable(app) }
                        link.connect(target)
                    }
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

private struct PhoneTaskSync: View {
    @Environment(AppStore.self) private var app
    let outbox: PhoneOutbox
    @State private var goal = ""
    @State private var answer = ""
    @State private var failed = false
    private struct Choice: Identifiable {
        let id: String, goal: String, answer: String
    }
    private var recent: [Choice] {
        let threads = (app.session == nil ? app.guest : app.enterprise).threads
        var choices = [Choice]()
        for thread in threads.filter({ !$0.removing && !$0.archived }).sorted(by: { $0.updated > $1.updated }) {
            var reply = ""
            for line in thread.lines.reversed() {
                if line.body.role == .assistant { reply = line.body.text; continue }
                if !line.body.text.trimmed.isEmpty {
                    choices.append(Choice(id: line.id, goal: line.body.text, answer: reply))
                    if choices.count == 30 { return choices }
                }
                reply = ""
            }
        }
        return choices
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.text("同步到电脑", "同步到電腦", "Sync to computer")).font(.headline)
            Text(L10n.text("仅同步下方确认的文字，断开前请保存电脑回复。", "僅同步下方確認的文字，斷開前請儲存電腦回覆。", "Only the text below is shared. Save replies before disconnecting.")).font(.footnote)
            Menu(L10n.text("从最近任务选择", "從最近任務選擇", "Choose a recent task")) {
                ForEach(recent) { row in
                    Button(String(row.goal.prefix(70))) { goal = row.goal; answer = row.answer }
                }
            }.disabled(recent.isEmpty)
            TextField(L10n.text("希望电脑处理的任务", "希望電腦處理的任務", "Task for the computer"), text: $goal, axis: .vertical)
                .lineLimit(2...6).textFieldStyle(.roundedBorder).accessibilityIdentifier("phone.sync.goal")
            if !answer.isEmpty {
                TextField(L10n.text("手机执行结果", "手機執行結果", "Phone result"), text: $answer, axis: .vertical)
                    .lineLimit(2...6).textFieldStyle(.roundedBorder)
            }
            Button(L10n.text("同步任务", "同步任務", "Sync task")) {
                failed = !app.deviceLink.taskAccess || !outbox.share(goal.trimmed, answer.trimmed)
                if !failed { goal = ""; answer = "" }
            }.buttonStyle(.borderedProminent).disabled(goal.trimmed.isEmpty)
            if failed {
                Text(L10n.text("最多 12 项，任务和结果分别最多 8000 字。", "最多 12 項，任務和結果分別最多 8000 字。", "Up to 12 tasks. Limit each field to 8000 characters.")).font(.footnote)
            }
            ForEach(outbox.items) { item in
                Divider()
                Text(item.goal).lineLimit(3)
                if !item.result.isEmpty {
                    Text(L10n.text("电脑已回传结果", "電腦已回傳結果", "Result from computer")).font(.caption)
                    Text(item.result).textSelection(.enabled)
                } else {
                    Text(item.received ? L10n.text("电脑已接收，等待处理", "電腦已接收，等待處理", "Received by computer") : L10n.text("等待电脑接收", "等待電腦接收", "Waiting for computer")).font(.caption)
                }
                Button(L10n.text("停止同步", "停止同步", "Stop syncing")) { outbox.remove(item.id) }.buttonStyle(.borderless)
            }
        }
    }
}
