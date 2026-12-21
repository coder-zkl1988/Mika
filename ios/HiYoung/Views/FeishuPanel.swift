import SwiftUI
import UniformTypeIdentifiers

struct ResultDocument: FileDocument {
  static var readableContentTypes: [UTType] { [.data] }
  let data: Data
  init(_ data: Data) { self.data = data }
  init(configuration: ReadConfiguration) throws {
    data = configuration.file.regularFileContents ?? Data()
  }
  func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
    FileWrapper(regularFileWithContents: data)
  }
}

struct FeishuPanel: View {
  @Environment(AppStore.self) private var app
  @Environment(\.scenePhase) private var scene
  @State private var account: FeishuAccount?
  @State private var challenge: FeishuChallenge?
  @State private var tasks: [FeishuRecord] = []
  @State private var plans: [FeishuRecord] = []
  @State private var devices: [FeishuDevice] = []
  @State private var taskPages = 1
  @State private var planPages = 1
  @State private var moreTasks = false
  @State private var morePlans = false
  @State private var revision = UUID()
  @State private var target = ""
  @State private var message = ""
  @State private var frequency = "once"
  @State private var date = Date().addingTimeInterval(3600)
  @State private var busy = false
  @State private var error = false
  @State private var showAccount = false
  @State private var editingPlan = false
  @State private var cancelPlan: FeishuRecord?
  @State private var confirmUnbind = false
  @State private var document: ResultDocument?
  @State private var exporting = false
  @State private var filename = ""
  @State private var refreshed: Date?
  private func tr(_ zh: String, _ tw: String, _ en: String) -> String { L10n.text(zh, tw, en) }
  private func stageLabel(_ value: String) -> String {
    switch value {
    case "accepted": return tr("已受理", "已受理", "Accepted")
    case "running": return tr("执行中", "執行中", "Running")
    case "waiting_answer": return tr("等待本人回答", "等待本人回答", "Waiting for your reply")
    case "waiting_device": return tr("等待设备确认", "等待裝置確認", "Waiting for device approval")
    case "resuming": return tr("正在恢复", "正在恢復", "Resuming")
    case "stopping": return tr("已请求停止", "已請求停止", "Stop requested")
    case "stopped": return tr("已停止", "已停止", "Stopped")
    case "succeeded": return tr("执行成功", "執行成功", "Completed")
    case "failed": return tr("失败", "失敗", "Failed")
    case "uncertain": return tr("待核实", "待核實", "Check outcome")
    case "pending": return tr("等待投递", "等待傳送", "Pending")
    case "sending": return tr("发送中", "傳送中", "Sending")
    case "sent": return tr("已发送", "已傳送", "Sent")
    case "blocked": return tr("已拦截", "已攔截", "Blocked")
    case "draft": return tr("待确认", "待確認", "Draft")
    case "active": return tr("已启用", "已啟用", "Active")
    case "paused": return tr("已暂停", "已暫停", "Paused")
    case "cancelled": return tr("已取消", "已取消", "Cancelled")
    case "missed": return tr("已错过", "已錯過", "Missed")
    case "consumed": return tr("已触发", "已觸發", "Triggered")
    case "expired": return tr("已过期", "已過期", "Expired")
    case "rejected": return tr("已拒绝", "已拒絕", "Declined")
    case "REAUTH_REQUIRED": return tr("请重新授权", "請重新授權", "Sign in again")
    case "QUOTA_EXHAUSTED": return tr("请检查剩余额度", "請檢查剩餘額度", "Check your quota")
    case "TEMPORARILY_UNAVAILABLE": return tr("请稍后刷新", "請稍後重新整理", "Try refreshing later")
    case "DEVICE_OFFLINE": return tr("设备不在线", "裝置離線", "Device offline")
    case "SCHEDULE_SKIPPED": return tr("本次计划已跳过", "本次計畫已跳過", "Schedule skipped")
    case "DELIVERY_FAILED": return tr("投递失败", "傳送失敗", "Could not deliver")
    case "RUN_FAILED": return tr("执行失败", "執行失敗", "Execution failed")
    case "QUESTION_EXPIRED": return tr("问题已过期", "問題已過期", "Question expired")
    case "OUTCOME_UNKNOWN": return tr("结果待核实，请勿重复执行", "結果待核實，請勿重複執行", "Check before retrying")
    case "once": return tr("一次", "一次", "Once")
    case "daily": return tr("每天", "每天", "Daily")
    case "weekly": return tr("每周", "每週", "Weekly")
    case "cloud": return tr("云端", "雲端", "Cloud")
    default: return value
    }
  }
  private var newPlan: String { tr("新建计划", "新增計畫", "New schedule") }
  private var previews: [FeishuRecord] { plans.filter { !($0.preview_id ?? "").isEmpty } }
  var body: some View {
    List {
      if let session = app.session {
        Section {
          HStack(spacing: 12) {
            FeishuMark(size: 40)
            VStack(alignment: .leading, spacing: 4) {
              Text(session.name).font(.headline)
              Text(session.tenantName).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            if account?.bound == true {
              Label(tr("已绑定", "已綁定", "Linked"), systemImage: "checkmark.circle.fill").font(
                .caption.weight(.medium)
              ).foregroundStyle(.green)
            }
          }.padding(.vertical, 5)
          if let account {
            if account.bound {
              Button {
                editingPlan.toggle()
              } label: {
                Label(
                  editingPlan ? tr("收起编辑", "收起編輯", "Hide editor") : newPlan,
                  systemImage: editingPlan ? "chevron.up" : "plus.circle.fill")
              }.disabled(busy || error)
            } else if account.state != "active" {
              Text(
                tr(
                  "企业尚未启用飞书，请联系管理员。", "企業尚未啟用飛書，請聯繫管理員。", "Ask your administrator to enable Feishu."
                )
              ).foregroundStyle(.secondary)
            } else if let challenge {
              Text(challenge.directory + " · " + challenge.bot_id).font(.caption).foregroundStyle(
                .secondary)
              Text(
                tr(
                  "复制指令私发给机器人，再引用它的提示回复“确认绑定”。", "複製指令私訊給機器人，再引用提示回覆「确认绑定」。",
                  "Send the copied command to the bot privately. Reply to its prompt with 确认绑定."))
              Button {
                UIPasteboard.general.setItems(
                  [["public.utf8-plain-text": "绑定 " + challenge.code]],
                  options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
              } label: {
                Label(tr("复制绑定指令", "複製綁定指令", "Copy command"), systemImage: "doc.on.doc")
              }
              Text("绑定 " + challenge.code).font(.footnote.monospaced()).textSelection(.enabled)
              if let expiry = ISO8601DateFormatter().date(from: challenge.expires_at) {
                LabeledContent(
                  tr("有效至", "有效至", "Expires"),
                  value: expiry.formatted(date: .omitted, time: .shortened))
              }
              Button(tr("取消绑定请求", "取消綁定請求", "Cancel request")) {
                post("challenges/" + challenge.id + "/cancel", [:])
              }.disabled(busy)
            } else {
              Button(tr("绑定飞书", "綁定飛書", "Link Feishu")) { post("challenges", [:]) }.disabled(
                busy || error)
            }
          } else if !error {
            ProgressView()
          }
          if error {
            Text(
              tr(
                "无法更新，请检查网络、企业授权与飞书登录。", "無法更新，請檢查網路、企業授權與飛書登入。",
                "Check your connection, organization access and Feishu sign-in.")
            ).font(.footnote).foregroundStyle(.secondary)
          }
        } footer: {
          if let refreshed {
            Text(
              tr("上次更新 ", "上次更新 ", "Updated ")
                + refreshed.formatted(date: .omitted, time: .standard))
          }
        }
        if account?.bound == true {
          Group {
            if editingPlan { composer }
            if !previews.isEmpty {
              Section(tr("等待确认", "等待確認", "Review and confirm")) {
                ForEach(previews) { planRow($0) }
              }
            }
            Section(tr("我的任务", "我的任務", "Tasks")) {
              if tasks.isEmpty {
                Label(
                  tr(
                    "在飞书私聊中发送任务，进度和结果会显示在这里。", "在飛書私訊中傳送任務，進度和結果會顯示在這裡。",
                    "Send a task in your Feishu chat to see progress here."),
                  systemImage: "bubble.left"
                ).foregroundStyle(.secondary)
              }
              ForEach(tasks) { taskRow($0) }
              if moreTasks {
                Button(tr("更多任务", "更多任務", "More tasks")) {
                  taskPages += 1
                  Task { await refresh() }
                }
              }
            }
            if morePlans || plans.count > previews.count {
              Section(tr("定时计划", "定時計畫", "Schedules")) {
                ForEach(plans.filter { ($0.preview_id ?? "").isEmpty }) { planRow($0) }
                if morePlans {
                  Button(tr("更多计划", "更多計畫", "More schedules")) {
                    planPages += 1
                    Task { await refresh() }
                  }
                }
              }
            }
          }.disabled(error || busy)
        }
      } else {
        VStack(spacing: 14) {
          FeishuMark(size: 60)
          Text(tr("请先登录企业账号", "請先登入企業帳號", "Sign in to your organization first")).font(.headline)
          Text(
            tr(
              "绑定后可在飞书私聊派发任务，手机离线时云端计划照常执行。", "綁定後可在飛書私訊派發任務，手機離線時雲端計畫照常執行。",
              "Link Feishu to send tasks in chat. Cloud schedules continue while your phone is offline."
            )
          ).foregroundStyle(.secondary).font(.subheadline)
          Button(tr("前往企业账号", "前往企業帳號", "Open account settings")) { showAccount = true }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).tint(
              .blue
            )
            .accessibilityIdentifier("feishu.openAccount")
        }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 28)
          .listRowBackground(Color.clear)
      }
    }
    .navigationDestination(isPresented: $showAccount) { AccountPanel() }
    .toolbar {
      if app.session != nil {
        ToolbarItem(placement: .topBarTrailing) {
          Menu {
            Button {
              Task { await refresh() }
            } label: {
              Label(tr("刷新", "重新整理", "Refresh"), systemImage: "arrow.clockwise")
            }
            if account?.bound == true {
              Button(role: .destructive) {
                confirmUnbind = true
              } label: {
                Label(tr("解除绑定", "解除綁定", "Unlink"), systemImage: "link.badge.minus")
              }
            }
          } label: {
            Label(tr("更多", "更多", "More"), systemImage: "ellipsis.circle")
          }.disabled(busy)
        }
      }
    }
    .confirmationDialog(
      tr("取消后不能恢复", "取消後不能恢復", "Cancel permanently?"),
      isPresented: Binding(get: { cancelPlan != nil }, set: { if !$0 { cancelPlan = nil } }),
      presenting: cancelPlan
    ) { item in
      Button(tr("取消计划", "取消計畫", "Cancel schedule"), role: .destructive) {
        post("plans/" + item.id + "/cancel", ["version": item.version])
      }
    } message: {
      Text($0.text ?? "")
    }
    .navigationTitle(tr("飞书", "飛書", "Feishu"))
    .refreshable { await refresh() }
    .task(id: scene) {
      guard scene == .active else { return }
      while !Task.isCancelled {
        await refresh()
        do { try await Task.sleep(for: .seconds(5)) } catch { return }
      }
    }
    .confirmationDialog(
      tr("解绑将暂停计划", "解除綁定將暫停計畫", "Unlink and pause schedules?"), isPresented: $confirmUnbind
    ) {
      Button(tr("确认解绑", "確認解除綁定", "Unlink"), role: .destructive) {
        post("unbind", ["version": account?.version ?? 0])
      }
    }
    .fileExporter(
      isPresented: $exporting, document: document, contentType: .data, defaultFilename: filename
    ) { _ in document = nil }
  }
  @ViewBuilder private var composer: some View {
    Section(tr("新建计划", "新增計畫", "New schedule")) {
      TextField(tr("任务内容", "任務內容", "Task"), text: $message, axis: .vertical)
      Picker(tr("执行位置", "執行位置", "Run on"), selection: $target) {
        Text(tr("云端", "雲端", "Cloud")).tag("")
        ForEach(devices) { d in Text(d.name + " · " + d.platform + " · " + d.id.prefix(6)).tag(d.id)
        }
      }
      Picker(tr("频率", "頻率", "Frequency"), selection: $frequency) {
        Text(tr("一次", "一次", "Once")).tag("once")
        Text(tr("每天", "每天", "Daily")).tag("daily")
        Text(tr("每周", "每週", "Weekly")).tag("weekly")
      }
      DatePicker(
        TimeZone.current.identifier, selection: $date, displayedComponents: [.date, .hourAndMinute])
      Button(tr("预览计划", "預覽計畫", "Preview")) { create(false) }.disabled(
        message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
          || (!target.isEmpty && !devices.contains { $0.id == target }))
      if !target.isEmpty {
        Text(
          tr(
            "仅在指定设备显示文本，每次均须在该设备确认。", "僅在指定裝置顯示文字，每次均須在該裝置確認。",
            "Show text on this device only. Each request needs local approval."))
        Button(tr("立即请求显示", "立即請求顯示", "Request now")) { create(true) }.disabled(
          message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || (!target.isEmpty && !devices.contains { $0.id == target }))
      }
    }
  }
  private func create(_ now: Bool) {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    let day = formatter.string(from: date)
    formatter.dateFormat = "HH:mm"
    let device = devices.first { $0.id == target }
    guard target.isEmpty || device != nil else {
      error = true
      return
    }
    post(
      now ? "device-tasks" : "plans/preview",
      [
        "text": message, "frequency": frequency, "local_time": formatter.string(from: date),
        "local_date": day, "zone": TimeZone.current.identifier,
        "weekday": (Calendar.current.component(.weekday, from: date) + 5) % 7 + 1,
        "target": device?.target ?? ["kind": "cloud"],
      ])
  }
  private func taskRow(_ item: FeishuRecord) -> some View {
    DisclosureGroup {
      VStack(alignment: .leading, spacing: 10) {
        if let result = item.result, !result.isEmpty {
          Text(result).font(.body).textSelection(.enabled)
        }
        if let reason = item.reason, !reason.isEmpty {
          Text(stageLabel(reason)).font(.footnote).foregroundStyle(.secondary)
        }
        if let detail = item.delivery?.reason, !detail.isEmpty && detail != "DELIVERY_FAILED" {
          Text(stageLabel(detail)).font(.footnote).foregroundStyle(.secondary)
        }
        Text("#" + String(item.id.prefix(8))).font(.caption.monospaced()).foregroundStyle(
          .secondary
        ).textSelection(.enabled)
      }.padding(.vertical, 4)
      if ["accepted", "running", "waiting_answer", "waiting_device"].contains(item.execution ?? "")
      {
        Button(tr("停止", "停止", "Stop")) {
          post("tasks/" + item.id + "/stop", ["version": item.version])
        }
      }
      if let d = item.delivery, d.can_retry {
        Button(tr("仅补发结果", "僅補發結果", "Resend result")) {
          post("tasks/" + item.id + "/redeliver", ["version": item.version, "delivery_id": d.id])
        }
      }
      ForEach(item.files ?? [], id: \.file_id) { file in
        Button(file.name) {
          Task {
            do {
              let bytes = try await app.feishuFile(item.id, file: file)
              filename = (file.name as NSString).lastPathComponent
              document = ResultDocument(bytes)
              exporting = true
            } catch { self.error = true }
          }
        }
      }
    } label: {
      VStack(alignment: .leading, spacing: 6) {
        Text(
          (item.text ?? "").isEmpty == false ? (item.text ?? "") : "#" + String(item.id.prefix(8))
        ).font(.body.weight(.medium)).lineLimit(2)
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 8) { taskBadges(item) }
          VStack(alignment: .leading, spacing: 6) { taskBadges(item) }
        }
      }.padding(.vertical, 4)
    }
  }
  @ViewBuilder private func taskBadges(_ item: FeishuRecord) -> some View {
    CardBadge(
      text: stageLabel(item.execution ?? ""), symbol: "execution",
      tone: CardPalette.tone(item.execution))
    if let d = item.delivery, d.kind == "result" || d.can_retry {
      CardBadge(
        text: tr("投递", "傳送", "Delivery") + " · " + stageLabel(d.status), symbol: "destination",
        tone: CardPalette.tone(d.status))
    }
  }
  private func planRow(_ item: FeishuRecord) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(item.text ?? "").font(.headline)
      if let state = item.state {
        CardBadge(text: stageLabel(state), symbol: "calendar", tone: CardPalette.tone(state))
      }
      VStack(alignment: .leading, spacing: 5) {
        Label(
          [item.frequency.map(stageLabel), item.local_time, item.zone].compactMap { $0 }.joined(
            separator: " · "), systemImage: "clock"
        ).foregroundStyle(CardPalette.accent).font(.subheadline.weight(.medium))
        if let raw = item.next_due_at, let fire = ISO8601DateFormatter().date(from: raw) {
          let zone = TimeZone(identifier: item.zone ?? "") ?? .current
          Text(
            fire.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, timeZone: zone))
          ).font(.caption).foregroundStyle(.secondary)
        }
      }.cardInset()
      if let target = item.target {
        Label(
          target.name ?? stageLabel(target.kind),
          systemImage: target.kind == "device" ? "desktopcomputer" : "cloud"
        ).font(.subheadline)
      }
      Label(tr("本人飞书私聊", "本人飛書私訊", "Your Feishu DM"), systemImage: "paperplane").font(.subheadline)
        .foregroundStyle(.secondary)
      HStack {
        if let preview = item.preview_id, !preview.isEmpty {
          action(item, "confirm", tr("确认", "確認", "Confirm"))
        } else if item.state == "active" {
          action(item, "pause", tr("暂停", "暫停", "Pause"))
        } else if item.state == "draft" {
          action(item, "resume-preview", tr("重新预览", "重新預覽", "Preview again"))
        } else if item.state == "paused" {
          action(item, "resume-preview", tr("预览恢复", "預覽恢復", "Preview resume"))
        } else if item.state == "missed" {
          action(item, "makeup-preview", tr("预览补跑", "預覽補跑", "Preview catch-up"))
        }
        if !["cancelled", "consumed"].contains(item.state ?? "") {
          Button(tr("取消计划", "取消計畫", "Cancel schedule"), role: .destructive) { cancelPlan = item }
        }
      }.buttonStyle(.bordered).controlSize(.regular)
    }
  }
  private func action(_ item: FeishuRecord, _ command: String, _ label: String) -> some View {
    Button(label) {
      post(
        "plans/" + item.id + "/" + command,
        ["version": item.version, "preview_id": item.preview_id ?? ""])
    }
  }
  private func post(_ path: String, _ body: [String: Any]) {
    guard !busy && (!error || path == "unbind") else { return }
    revision = UUID()
    busy = true
    Task {
      do {
        if path == "challenges" {
          challenge = try await app.feishu(path, body: body)
        } else {
          let response: FeishuOK = try await app.feishu(path, body: body)
          if path == "device-tasks", let id = response.task_id,
            (body["target"] as? [String: Any])?["platform"] as? String == "desktop"
          {
            app.deviceLink.taskHint(id)
          }
          if path == "plans/preview" || path == "device-tasks" {
            message = ""
            editingPlan = false
          }
          challenge = nil
        }
        busy = false
        await refresh()
      } catch {
        busy = false
        self.error = true
      }
    }
  }
  private func records(_ resource: String, pages: Int) async throws -> ([FeishuRecord], Bool) {
    var rows: [FeishuRecord] = []
    var cursor: String?
    var seen = Set<String>()
    for _ in 0..<pages {
      let suffix = cursor.map { "?cursor=" + $0 } ?? ""
      let page: FeishuList<FeishuRecord> = try await app.feishu(resource + suffix)
      rows.append(contentsOf: page.items.filter { seen.insert($0.id).inserted })
      guard let next = page.next_cursor, next.count == 32, next.allSatisfy({ $0.isHexDigit }) else {
        return (rows, false)
      }
      cursor = next
    }
    return (rows, true)
  }
  private func refresh() async {
    guard !busy, app.session != nil else { return }
    let request = UUID()
    revision = request
    do {
      let next: FeishuAccount = try await app.feishu("me")
      guard request == revision else { return }
      account = next
      if let challenge, let expiry = ISO8601DateFormatter().date(from: challenge.expires_at),
        expiry <= Date()
      {
        self.challenge = nil
      }
      if next.bound {
        challenge = nil
        let a = try await records("tasks", pages: taskPages)
        let b = try await records("plans", pages: planPages)
        let c: FeishuList<FeishuDevice> = try await app.feishu("devices")
        guard request == revision else { return }
        (tasks, moreTasks) = a
        (plans, morePlans) = b
        devices = c.items
      } else {
        tasks = []
        plans = []
        devices = []
        taskPages = 1
        planPages = 1
      }
      refreshed = Date()
      error = false
    } catch { if !Task.isCancelled && request == revision { self.error = true } }
  }
}

struct FeishuMark: View {
  let size: CGFloat
  var body: some View {
    Canvas { context, bounds in
      context.scaleBy(x: bounds.width / 40, y: bounds.height / 40)
      var left = Path()
      left.move(to: .init(x: 6, y: 12))
      left.addLine(to: .init(x: 18, y: 15))
      left.addLine(to: .init(x: 24, y: 29))
      left.addLine(to: .init(x: 16, y: 27))
      left.addQuadCurve(to: .init(x: 12, y: 23), control: .init(x: 13, y: 26))
      left.closeSubpath()
      context.fill(left, with: .color(Color(red: 0.13, green: 0.33, blue: 0.85)))
      var wing = Path()
      wing.move(to: .init(x: 14, y: 21))
      wing.addLine(to: .init(x: 27, y: 9))
      wing.addQuadCurve(to: .init(x: 35, y: 7), control: .init(x: 30, y: 7))
      wing.addLine(to: .init(x: 25, y: 26))
      wing.addQuadCurve(to: .init(x: 20, y: 30), control: .init(x: 23, y: 30))
      wing.closeSubpath()
      context.fill(wing, with: .color(Color(red: 0.01, green: 0.51, blue: 0.99)))
      var tail = Path()
      tail.move(to: .init(x: 7, y: 17))
      tail.addLine(to: .init(x: 20, y: 25))
      tail.addQuadCurve(to: .init(x: 33, y: 18), control: .init(x: 28, y: 29))
      tail.addQuadCurve(to: .init(x: 18, y: 32), control: .init(x: 31, y: 34))
      tail.addQuadCurve(to: .init(x: 7, y: 17), control: .init(x: 11, y: 31))
      context.fill(tail, with: .color(Color(red: 0, green: 0.74, blue: 0.63)))
    }.frame(width: size, height: size).background(
      Color.blue.opacity(0.09), in: RoundedRectangle(cornerRadius: size * 0.3)
    ).accessibilityHidden(true)
  }
}
