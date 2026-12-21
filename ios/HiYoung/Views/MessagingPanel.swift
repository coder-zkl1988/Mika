import CoreImage.CIFilterBuiltins
import PhotosUI
import SwiftUI

struct ChannelGlyph: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 24, y: size.height / 24)
            var p = Path()
            p.move(to: CGPoint(x: 9.4, y: 8.1))
            p.addCurve(to: CGPoint(x: 2.7, y: 13.8), control1: CGPoint(x: 5.7, y: 8.1), control2: CGPoint(x: 2.7, y: 10.6))
            p.addQuadCurve(to: CGPoint(x: 4.6, y: 17.8), control: CGPoint(x: 2.7, y: 16.1))
            p.addLine(to: CGPoint(x: 3.8, y: 21))
            p.addLine(to: CGPoint(x: 7.5, y: 19.2))
            p.addQuadCurve(to: CGPoint(x: 9.4, y: 19.5), control: CGPoint(x: 8.4, y: 19.5))
            p.addCurve(to: CGPoint(x: 16.1, y: 13.8), control1: CGPoint(x: 13.1, y: 19.5), control2: CGPoint(x: 16.1, y: 17))
            p.addCurve(to: CGPoint(x: 9.4, y: 8.1), control1: CGPoint(x: 16.1, y: 10.6), control2: CGPoint(x: 13.1, y: 8.1))
            p.closeSubpath()
            p.move(to: CGPoint(x: 7.2, y: 13.8))
            p.addLine(to: CGPoint(x: 11.6, y: 13.8))
            p.move(to: CGPoint(x: 13.6, y: 6.3))
            p.addQuadCurve(to: CGPoint(x: 17.7, y: 10.4), control: CGPoint(x: 17, y: 7))
            p.move(to: CGPoint(x: 14, y: 2.8))
            p.addQuadCurve(to: CGPoint(x: 21.2, y: 10), control: CGPoint(x: 20, y: 4))
            context.stroke(p, with: .foreground, style: StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round))
        }.accessibilityHidden(true)
    }
}

extension MessagePlatform {
    fileprivate var symbol: String {
        switch self {
        case .wechat: "bubble.left.and.bubble.right.fill"
        case .telegram: "paperplane.fill"
        case .discord: "gamecontroller.fill"
        case .slack: "number"
        }
    }
    fileprivate var color: Color {
        switch self {
        case .wechat: .green
        case .telegram: .blue
        case .discord: .indigo
        case .slack: .purple
        }
    }
    fileprivate var guide: String {
        switch self {
        case .wechat:
            L10n.text(
                "生成二维码后，请用本人的微信扫码并确认。不要转发二维码。", "產生 QR 碼後，請用本人的微信掃碼並確認。請勿轉發。",
                "Scan with your own WeChat account and confirm. Do not share the code.")
        case .telegram:
            L10n.text(
                "在 BotFather 中发送 /newbot，按提示创建机器人并粘贴令牌。请使用未绑定 Webhook 的专用机器人。",
                "在 BotFather 中傳送 /newbot，依指示建立機器人並貼上權杖。請使用未綁定 Webhook 的專用機器人。",
                "Send /newbot to BotFather, create a dedicated bot without a webhook and paste its token.")
        case .discord:
            L10n.text(
                "在开发者门户创建应用，在 Bot 页面获取令牌。把机器人邀请到你的服务器，再向它发送私信。", "在開發者入口建立應用程式，在 Bot 頁面取得權杖。將機器人邀請至伺服器，再傳送私訊。",
                "Create an application in the developer portal. Get its Bot token, invite it to a shared server, then message it privately."
            )
        case .slack:
            L10n.text(
                "启用 Socket Mode 和 App Home 消息。授予 chat:write、im:history、files:read、files:write、app_mentions:read，订阅 message.im 和 app_mention。安装到工作区后，创建有 connections:write 的应用令牌。",
                "啟用 Socket Mode 與 App Home 訊息。授予 chat:write、im:history、files:read、files:write、app_mentions:read，訂閱 message.im 與 app_mention。安裝到工作區後，建立有 connections:write 的應用程式權杖。",
                "Enable Socket Mode and App Home messages. Grant chat:write, im:history, files:read, files:write and app_mentions:read. Subscribe to message.im and app_mention. Install to the workspace and create an app token with connections:write."
            )
        }
    }
}

struct MessagingPanel: View {
    @Environment(AppStore.self) private var app
    var body: some View {
        List {
            Section {
                NavigationLink {
                    FeishuPanel().id(app.session?.sessionID)
                } label: {
                    HStack(spacing: 12) {
                        FeishuMark(size: 34)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n.text("飞书", "飛書", "Feishu")).font(.body.weight(.medium))
                            Text(L10n.text("企业托管，手机离线也能执行云端任务", "企業託管，手機離線也能執行雲端任務", "Cloud tasks run even when your phone is offline"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical, 5)
                }.accessibilityIdentifier("channel.feishu.cloud")
            }
            Section {
                ForEach(app.channels?.links ?? []) { link in
                    NavigationLink {
                        ChannelSettings(link: link)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: link.platform.symbol).font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(.white).frame(width: 34, height: 34).background(
                                    link.platform.color, in: RoundedRectangle(cornerRadius: 10)
                                )
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(link.platform.name).font(.body.weight(.medium))
                                Text(
                                    link.binding?.name
                                        ?? (link.platform == .wechat
                                            ? L10n.text("扫码连接", "掃碼連線", "Scan to connect")
                                            : L10n.text("个人机器人", "個人機器人", "Personal bot"))
                                ).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Text(link.status.title).font(.subheadline).foregroundStyle(
                                link.status == .connected ? Color.green : .secondary)
                        }.padding(.vertical, 5)
                    }.accessibilityIdentifier("channel." + link.platform.rawValue)
                }
            } header: {
                Text(L10n.text("本机渠道", "本機管道", "On this device"))
            } footer: {
                Text(
                    L10n.text(
                        "绑定后可通过私聊发送文字和图片。消息会交给当前模型并保存到对话，企业对话会同步。iOS 挂起应用时会暂停收发，回到前台自动重连。",
                        "綁定後可透過私訊傳送文字與圖片。訊息會交給目前模型並儲存至對話，企業對話會同步。iOS 暫停應用程式時會暫停收發，回到前景自動重連。",
                        "Send text and photos by direct message. Your current model receives them and chats are saved. Enterprise chats sync. Messaging pauses while iOS suspends the app and reconnects in the foreground."
                    ))
            }
            if app.model == nil {
                NavigationLink(value: Panel.models) {
                    Label(L10n.text("先配置模型以便回复", "先設定模型以便回覆", "Set up a model for replies"), systemImage: "cpu")
                }
            }
        }.onAppear { app.resumeChannels() }
    }
}

private struct ChannelSettings: View {
    @Environment(AppStore.self) private var app
    let link: ChannelLink
    @State private var token = ""
    @State private var appToken = ""
    @State private var confirm = false
    @State private var copied = false
    @State private var photo: PhotosPickerItem?
    @State private var preview: Data?
    @State private var imageError = false
    private var platform: MessagePlatform { link.platform }
    private var unbind: String { L10n.text("解除绑定", "解除綁定", "Unpair") }
    private var cancel: String { L10n.text("取消", "取消", "Cancel") }
    private func flag(_ path: WritableKeyPath<ChannelBinding, Bool>) -> Binding<Bool> {
        Binding(get: { link.binding?[keyPath: path] ?? false }, set: { value in link.configure { $0[keyPath: path] = value } })
    }

    var body: some View {
        Form {
            Section {
                LabeledContent(L10n.text("连接状态", "連線狀態", "Connection"), value: link.status.title)
                if let problem = link.problem { Text(problem).font(.footnote).foregroundStyle(.red) }
                if let activity = link.activity { Text(activity).font(.footnote).foregroundStyle(.secondary) }
            }
            if let bot = link.binding {
                connected(bot)
            } else if link.status == .off || link.status == .failed {
                setup
            } else {
                pairing
            }
        }
        .navigationTitle(platform.name)
        .task(id: photo) {
            guard let photo else { return }
            do {
                guard let file = try await photo.loadTransferable(type: ImportedPhoto.self) else { throw HiError.unsupported }
                defer { try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent()) }
                let data = try await Task.detached { try ChatService.jpegData(file.url) }.value
                try Task.checkCancellation()
                preview = data
            } catch { if !Task.isCancelled { imageError = true } }
            if !Task.isCancelled { self.photo = nil }
        }
        .alert(L10n.text("无法读取图片", "無法讀取圖片", "Could not load image"), isPresented: $imageError) {
            Button(L10n.text("好", "好", "OK")) {}
        }
        .sheet(isPresented: Binding(get: { preview != nil }, set: { if !$0 { preview = nil } })) {
            if let preview, let image = UIImage(data: preview), let bot = link.binding {
                VStack(spacing: 16) {
                    Text(platform.name + " · " + bot.owner).font(.headline).privacySensitive()
                    Image(uiImage: image).resizable().scaledToFit()
                    Button(L10n.text("发送给绑定用户", "傳送給綁定使用者", "Send to paired user")) {
                        link.sendTest(photo: preview)
                        self.preview = nil
                    }.buttonStyle(.borderedProminent).disabled(!bot.enabled || link.testing)
                    Button(cancel, role: .cancel) { self.preview = nil }
                }.padding()
            }
        }
        .onDisappear {
            token = ""
            appToken = ""
            if link.binding == nil { link.pause() }
        }
        .confirmationDialog(unbind, isPresented: $confirm, titleVisibility: .visible) {
            Button(unbind, role: .destructive) { link.unbind() }
            Button(cancel, role: .cancel) {}
        } message: {
            Text(
                L10n.text(
                    "将停止接收并移除本机凭据，已保存的对话会保留。", "將停止接收並移除本機憑證，已儲存的對話會保留。",
                    "Stop receiving and remove local credentials. Existing conversations are kept."))
        }
    }

    private var setup: some View {
        Section {
            Text(platform.guide).font(.subheadline)
            if let url = platform.help { Link(L10n.text("打开机器人管理页", "開啟機器人管理頁", "Open bot setup"), destination: url) }
            if platform != .wechat {
                SecureField(platform == .slack ? "Bot Token (xoxb-)" : "Bot Token", text: $token).accessibilityIdentifier(
                    "channel.token"
                )
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                if platform == .slack {
                    SecureField("App Token (xapp-)", text: $appToken).accessibilityIdentifier("channel.appToken")
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
            }
            Button(
                platform == .wechat
                    ? L10n.text("生成登录二维码", "產生登入 QR 碼", "Generate QR code") : L10n.text("验证并配对", "驗證並配對", "Verify and pair")
            ) {
                copied = false
                link.bind(token: token, appToken: appToken)
                token = ""
                appToken = ""
            }.disabled(platform != .wechat && (token.trimmed.isEmpty || (platform == .slack && appToken.trimmed.isEmpty)))
                .accessibilityIdentifier("channel.bind")
        } footer: {
            Text(
                L10n.text(
                    "绑定凭据只存入本机钥匙串，不导出到备份。请勿同时在多台设备接收同一个机器人的消息。", "綁定憑證只存入本機鑰匙圈，不匯出至備份。請勿同時在多部裝置接收同一個機器人的訊息。",
                    "Credentials stay in this device’s Keychain and are excluded from backups. Use one receiver per bot."))
        }
    }

    private var pairing: some View {
        Section {
            if !link.qr.isEmpty, let image = qrImage(link.qr) {
                Image(uiImage: image).interpolation(.none).resizable().scaledToFit().frame(maxWidth: 240).padding(16).background(
                    .white
                ).frame(maxWidth: .infinity).privacySensitive()
                Text(link.scanned ? L10n.text("请在微信确认登录", "請在微信確認登入", "Confirm in WeChat") : platform.guide)
            } else if !link.code.isEmpty {
                Text(link.pairingName).font(.headline)
                if let url = link.pairURL, let image = qrImage(url.absoluteString) {
                    Image(uiImage: image).interpolation(.none).resizable().scaledToFit().frame(maxWidth: 176)
                        .padding(14).background(.white).frame(maxWidth: .infinity).privacySensitive()
                }
                Text(
                    L10n.text(
                        "5 分钟内私信机器人以下指令。不要在群聊中发送，发送后返回此页。", "5 分鐘內私訊機器人以下指令。請勿在群組傳送，傳送後返回此頁。",
                        "Direct-message the command below within five minutes, then return here. Never post it in a group."))
                Text(link.command).font(.title3.monospaced()).privacySensitive().accessibilityIdentifier("channel.command")
                Button(copied ? L10n.text("已复制", "已複製", "Copied") : L10n.text("复制配对指令", "複製配對指令", "Copy command")) {
                    UIPasteboard.general.setItems(
                        [["public.utf8-plain-text": link.command]],
                        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
                    copied = true
                }
                if let url = link.pairURL { Link(L10n.text("打开私聊", "開啟私訊", "Open direct message"), destination: url) }
                if platform == .discord, let id = link.pairURL?.lastPathComponent,
                    let url = URL(string: "https://discord.com/oauth2/authorize?client_id=\(id)&scope=bot")
                {
                    Link(L10n.text("邀请到服务器", "邀請至伺服器", "Invite to server"), destination: url)
                }
            } else {
                ProgressView()
            }
            Button(cancel, role: .cancel) { link.pause() }
        }
    }

    @ViewBuilder private func connected(_ bot: ChannelBinding) -> some View {
        Section {
            LabeledContent(platform.name, value: bot.name)
            LabeledContent(L10n.text("绑定用户", "綁定使用者", "Paired user"), value: bot.owner).privacySensitive()
            Toggle(L10n.text("接收消息", "接收訊息", "Receive messages"), isOn: flag(\.enabled))
            if link.status == .failed || link.status == .retry {
                Button(L10n.text("重新连接", "重新連線", "Reconnect")) {
                    link.pause()
                    link.resume()
                }
            }
            if link.running { ProgressView(L10n.text("正在处理消息", "正在處理訊息", "Processing message")) }
            if bot.enabled && link.deliveryFailed {
                Button(L10n.text("重试未送达的回复", "重試未送達的回覆", "Retry undelivered reply")) { link.retryDelivery(discard: false) }
                Button(L10n.text("跳过此条并继续", "略過此則並繼續", "Skip this reply and continue")) { link.retryDelivery(discard: true) }
            }
            Button(L10n.text("发送测试消息", "傳送測試訊息", "Send test message")) { link.sendTest() }
                .disabled(!bot.enabled || link.testing || (platform == .wechat && bot.context.isEmpty))
            PhotosPicker(selection: $photo, matching: .images) {
                Label(L10n.text("发送图片", "傳送圖片", "Send photo"), systemImage: "photo")
            }.disabled(!bot.enabled || link.testing || (platform == .wechat && bot.context.isEmpty))
            if let id = link.lastChat, app.conversation(id) != nil {
                Button(L10n.text("打开最近对话", "開啟最近對話", "Open latest chat")) { app.open(id) }
            }
        } footer: {
            Text(
                L10n.text(
                    "发送 /stop 可停止当前任务，/new 可开始新对话。微信需要先收到私信才可发送测试消息。", "傳送 /stop 可停止目前任務，/new 可開始新對話。微信需要先收到私訊才可傳送測試訊息。",
                    "Send /stop to cancel a task or /new to start a chat. WeChat needs an incoming message before a test can be sent."
                ))
        }
        if platform != .wechat {
            Section {
                Toggle(L10n.text("在群里被 @ 时回复", "在群組被 @ 時回覆", "Reply to mentions"), isOn: flag(\.groups))
                if bot.groups { Toggle(L10n.text("也回复其他成员", "也回覆其他成員", "Also reply to others"), isOn: flag(\.guests)) }
            } footer: {
                Text(
                    L10n.text(
                        "群聊不使用个人记忆或 MCP 工具。", "群組不使用個人記憶或 MCP 工具。", "Group conversations cannot use private memory or MCP tools."))
            }
        }
        Section {
            Toggle(L10n.text("私聊允许申请使用 MCP 工具", "私訊允許申請使用 MCP 工具", "Allow MCP requests in DMs"), isOn: flag(\.tools))
        } footer: {
            Text(
                L10n.text(
                    "仅绑定用户可用 /tool 加任务描述申请调用。每次都需在 90 秒内回复 1 确认。", "僅綁定使用者可用 /tool 加任務描述申請呼叫。每次都需在 90 秒內回覆 1 確認。",
                    "Only the paired user can send /tool followed by a task. Each request requires a reply of 1 within 90 seconds.")
            )
        }
        Button(unbind, role: .destructive) { confirm = true }
    }
    private func qrImage(_ string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
            let image = CIContext().createCGImage(output, from: output.extent)
        else { return nil }
        return UIImage(cgImage: image)
    }
}
