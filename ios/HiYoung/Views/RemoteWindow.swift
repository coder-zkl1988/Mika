import SwiftUI

struct WindowPanel: View {
  @Environment(AppStore.self) private var app
  @State private var address = ""
  @State private var scanning = false
  @State private var rooms: [WindowReply.Item] = []
  @State private var cloudURL = ""
  @State private var goal = ""
  @State private var trouble = false
  @State private var pending: WindowReply.Item?
  @State private var browserConfirm = false
  @State private var loading = false
  var body: some View {
    Form {
      Section {
        TextField("IP:port#SHA256", text: $address).textInputAutocapitalization(.never)
          .autocorrectionDisabled().accessibilityIdentifier("window.address")
        if DeviceScanner.available {
          Button {
            scanning = true
          } label: {
            Label(
              L10n.text("扫描来源二维码", "掃描來源二維碼", "Scan source QR"), systemImage: "qrcode.viewfinder")
          }
        }
        Button(L10n.text("请求查看", "請求檢視", "Request view")) {
          if let peer = LocalDesktop(address.trimmed) {
            app.remote.start(app: app, source: "lan", desktop: peer)
          }
        }.disabled(LocalDesktop(address.trimmed) == nil)
      } header: {
        Text(L10n.text("局域网直连", "區域網路直連", "Local network"))
      } footer: {
        Text(
          L10n.text(
            "在安卓任务或电脑的「连接手机」中开启共享。核对验证码后，由来源设备允许查看。", "在安卓任務或電腦的「連接手機」中開啟分享。核對驗證碼後，由來源裝置允許檢視。",
            "Start sharing on Android or desktop. Verify the code on both devices before approval.")
        )
      }
      if app.session != nil {
        Section {
          Button {
            Task { await refresh() }
          } label: {
            Label(
              L10n.text("查找同账号共享", "尋找同帳號分享", "Find shared tasks"), systemImage: "arrow.clockwise")
          }.disabled(loading)
          ForEach(rooms) { room in
            Button {
              pending = room
            } label: {
              Label(
                (room.source == "android" ? "Android" : "SoYoung Harness") + " · "
                  + String(room.id.prefix(6)),
                systemImage: room.source == "android" ? "smartphone" : "desktopcomputer")
            }
          }
          if trouble {
            Text(L10n.text("服务未开启或暂不可用", "服務未開啟或暫不可用", "Service disabled or unavailable"))
              .foregroundStyle(.secondary)
          }
        } header: {
          Text(L10n.text("企业云端中转", "企業雲端中繼", "Enterprise relay"))
        }
        Section {
          TextField("https://", text: $cloudURL).keyboardType(.URL).textInputAutocapitalization(
            .never
          ).autocorrectionDisabled().accessibilityIdentifier("window.url")
          TextField(L10n.text("查找关键词（可选）", "尋找關鍵字（選填）", "Find keyword (optional)"), text: $goal)
          Button(L10n.text("打开云端浏览器", "開啟雲端瀏覽器", "Open cloud browser")) { browserConfirm = true }
            .disabled(!valid).accessibilityIdentifier("window.cloud")
          ForEach(WindowSession.saved(app), id: \.room) { saved in
            Button {
              app.remote.start(app: app, source: "browser", resume: saved)
            } label: {
              Label(
                L10n.text("继续查看", "繼續檢視", "Resume") + " · " + String(saved.room.prefix(6)),
                systemImage: "clock.arrow.circlepath")
            }
          }
        } header: {
          Text(L10n.text("云端浏览器", "雲端瀏覽器", "Cloud browser"))
        } footer: {
          Text(
            L10n.text(
              "只读公开网站，使用独立会话。可在 15 分钟内重新查看。", "唯讀公開網站，使用獨立工作階段。可在 15 分鐘內重新檢視。",
              "Public read-only sites, isolated sessions. Reopen within 15 minutes."))
        }
      } else {
        Button(Panel.account.title) { app.present(.account) }
      }
    }
    .sheet(isPresented: $scanning) {
      DeviceScanner { target in
        scanning = false
        address = target?.id ?? ""
      }.ignoresSafeArea()
    }
    .confirmationDialog(
      L10n.text(
        "画面和操作会经过企业服务器", "畫面與操作會經過企業伺服器", "Frames and inputs go through the enterprise server"),
      isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
      titleVisibility: .visible, presenting: pending
    ) { room in
      Button(L10n.text("请求查看", "請求檢視", "Request view")) {
        app.remote.start(app: app, room: room.id, source: room.source)
      }
    }
    .alert(
      L10n.text("仅访问企业允许的公开页面", "僅存取企業允許的公開頁面", "Only approved public pages"),
      isPresented: $browserConfirm
    ) {
      Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) {}
      Button(L10n.text("打开", "開啟", "Open")) {
        app.remote.start(app: app, source: "browser", url: cloudURL.trimmed, goal: goal.trimmed)
      }
    } message: {
      Text(
        L10n.text(
          "网站地址、关键词和页面内容会由企业服务处理。请勿提交私人链接或凭据。", "網址、關鍵字與頁面內容會由企業服務處理。請勿提交私人連結或憑證。",
          "Your organization processes the URL, keyword and page. Do not submit private links or credentials."
        ))
    }
  }
  private var valid: Bool {
    guard let url = URL(string: cloudURL.trimmed) else { return false }
    return url.scheme == "https" && url.host() != nil && url.user == nil && url.password == nil
      && goal.count <= 500
  }
  private func refresh() async {
    loading = true
    trouble = false
    defer { loading = false }
    do {
      rooms =
        try WindowReply.decode(await app.windowRequest(["action": "list"])).items?.filter {
          $0.source != "browser"
        } ?? []
    } catch {
      trouble = true
      rooms = []
    }
  }
}

struct RemoteCanvas: View {
  @Environment(AppStore.self) private var app
  let session: WindowSession
  @State private var preview = ""
  @State private var summary: Task<Void, Never>?
  @State private var confirmSummary = false
  @State private var text = false
  @State private var startFrame: Int?
  @State private var confirm = false
  var body: some View {
    VStack(spacing: 0) {
      if text && !session.result.isEmpty {
        ScrollView {
          Text(verbatim: session.result).font(.subheadline).textSelection(.enabled).padding(10)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
      } else if let image = session.image {
        GeometryReader { g in
          Image(uiImage: image).resizable().scaledToFit().frame(
            width: g.size.width, height: g.size.height
          )
          .background(Color.black).contentShape(Rectangle()).accessibilityLabel(session.title)
          .gesture(
            DragGesture(minimumDistance: 0).onChanged { _ in
              if startFrame == nil { startFrame = session.frame }
            }.onEnded { v in
              defer { startFrame = nil }
              guard session.mayControl,
                let a = WindowGesture.normalized(
                  v.startLocation, bounds: g.size, image: image.size),
                let b = WindowGesture.normalized(v.location, bounds: g.size, image: image.size)
              else { return }
              let tap = hypot(v.translation.width, v.translation.height) < 7
              session.control(
                tap ? "tap" : "swipe", from: a, to: tap ? nil : b, expected: startFrame)
            })
        }
      } else {
        VStack(spacing: 10) {
          if session.connecting || (!session.finished && session.mode != "waiting") {
            ProgressView()
          }
          if !session.code.isEmpty && session.mode == "waiting" {
            Text(session.code).font(.title2.monospaced().bold())
          }
          Text(
            verbatim: session.finished
              ? L10n.text("连接已结束或页面不可用", "連線已結束或頁面不可用", "Session ended or page unavailable")
              : session.mode == "waiting"
                ? L10n.text("等待来源设备批准", "等待來源裝置核准", "Waiting for approval")
                : L10n.text("等待画面", "等待畫面", "Waiting for frames")
          ).font(.footnote).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(8)
      }
      HStack {
        if session.mayControl {
          Button {
            session.control("back", expected: session.frame)
          } label: {
            Image(systemName: "chevron.left").frame(width: 40, height: 44)
          }.accessibilityLabel(L10n.text("返回", "返回", "Back"))
        }
        Spacer()
        if session.interactive && session.mode != "waiting" && !session.finished {
          Button {
            if session.mode == "control" || session.requested {
              session.control("release")
            } else {
              confirm = true
            }
          } label: {
            Text(
              session.mode == "control"
                ? L10n.text("交还控制", "交還控制", "Release control")
                : session.requested
                  ? L10n.text("取消申请", "取消申請", "Cancel request")
                  : L10n.text("申请接管", "申請接管", "Request control")
            ).font(.footnote.bold()).foregroundStyle(CardPalette.accent)
          }.accessibilityIdentifier("window.control")
        }
        Spacer()
        if text && !session.result.isEmpty && session.image != nil {
          Button {
            if let summary {
              summary.cancel()
            } else {
              preview = session.result
              confirmSummary = true
            }
          } label: {
            Image(systemName: summary == nil ? "sparkles" : "stop.circle").frame(
              width: 44, height: 44)
          }.accessibilityIdentifier("window.summary").accessibilityLabel(
            summary == nil
              ? L10n.text("总结正文", "總結正文", "Summarize text") : L10n.text("停止", "停止", "Stop"))
        }
        if !session.result.isEmpty {
          Button {
            text.toggle()
          } label: {
            Image(systemName: text ? "photo" : "doc.text").frame(width: 44, height: 44)
          }.accessibilityLabel(L10n.text("切换正文", "切換正文", "Toggle text"))
        }
      }.frame(minHeight: 44)
    }
    .onDisappear { summary?.cancel() }
    .alert(L10n.text("总结网页正文？", "總結網頁正文？", "Summarize page text?"), isPresented: $confirmSummary) {
      Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) { preview = "" }
      Button(L10n.text("总结", "總結", "Summarize")) {
        guard preview == session.result, !preview.isEmpty, let room = session.currentRoom else {
          return
        }
        let context = app.generation
        let excerpt = preview
        preview = ""
        summary = Task {
          defer { summary = nil }
          do {
            guard app.generation == context && session.currentRoom == room && !Task.isCancelled
            else { return }
            let reply = try await app.answerExternal(
              title: L10n.text("网页摘要", "網頁摘要", "Page summary"),
              text: L10n.text("总结以下网页内容。", "總結以下網頁內容。", "Summarize this page.") + "\n\n" + excerpt,
              threadID: nil)
            guard app.generation == context && session.currentRoom == room && !Task.isCancelled
            else { return }
            app.taskStage.minimized = true
            app.open(reply.id)
          } catch {
            if app.generation == context && !Task.isCancelled { app.error = HiError.message(error) }
          }
        }
      }
    } message: {
      Text(
        L10n.text(
          "当前正文将发送给所选模型，摘要和正文会保存到新的企业对话。", "目前正文將傳送給所選模型，摘要與正文會儲存至新的企業對話。",
          "The selected model receives this text. A new enterprise chat will save the text and summary."
        ))
    }
    .alert(L10n.text("申请接管？", "申請接管？", "Request control?"), isPresented: $confirm) {
      Button(L10n.text("取消", "取消", "Cancel"), role: .cancel) {}
      Button(L10n.text("确认", "確認", "Confirm")) { session.control("take") }
    } message: {
      Text(
        L10n.text(
          "获准后点按和滑动会传到任务窗口，请勿输入密码或处理支付。", "獲准後點按和滑動會傳到任務視窗，請勿輸入密碼或處理付款。",
          "Once approved, taps and swipes affect the source. Never enter passwords or make payments."
        ))
    }
  }
}
