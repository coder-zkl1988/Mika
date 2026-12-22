import SwiftUI

// Only the authenticated dialogue endpoint supplies these controls. No transcript serialization.
struct DialogueCard: Decodable, Sendable {
  struct Choice: Decodable, Sendable {
    let label, token, style: String
    let symbol, name, reference, badge, tone: String?
  }
  struct Panel: Decodable, Sendable {
    struct Row: Decodable, Sendable { let symbol, text, tone: String }
    let heading: String
    let rows: [Row]
    let result: String?
  }
  let panel: Panel?
  struct Schedule: Decodable, Sendable {
    let task, time, zone, place, recipient: String
    let `repeat`: String
    let next, notice, caption: String?
    let device: Bool
  }
  let schedule: Schedule?
  let title, body, kind: String
  let actions: [Choice]
  let id, refresh: String?
  let poll: Bool?
  let files: [FeishuRecord.File]?
}

@MainActor @Observable final class TaskDialogue {
  struct Turn: Identifiable {
    let id = UUID().uuidString
    let text: String
    let token: String?
    var readTask: String?
    let zone = TimeZone.current.identifier
  }
  var turn: Turn?
  var card: DialogueCard?
  var failed = false
  var busy = false
  var prompt: DialogueCard.Choice?
  var answer = ""
  var original = ""
  var visible: Bool { turn != nil }
  static func matches(_ text: String) -> Bool {
    !text.contains("\n") && !text.contains("？") && !text.contains("?")
      && text.range(
        of:
          #"^(?!.*(?:[吗呢么嘛]$|怎么|如何|是什么|为什么|能否|可不可以))(?:(?:云端任务|飞书任务|任务助手|飞书助手|/task|/任务|任务中心|我的任务|我的云端任务|任务进度|查看任务|飞书任务进度|异常任务|补发结果|停止任务|查看云端任务|我的计划|查看计划|我的云端计划|飞书计划|暂停计划|恢复计划|取消计划)$|^(?:请帮我|帮我|请)?(?:飞书任务|创建(?:一个)?(?:云端)?任务|新建任务|云端任务|云端执行|飞书执行|/task(?: |$)|/任务|飞书计划|新建计划|创建(?:一个)?(?:定时)?计划|定时任务|创建定时任务|(?:每天|每日|每周[一二三四五六日天1-7]|今天|明天|后天) *(?:早上|上午|中午|下午|晚上|凌晨)? *(?:[0-9]{1,2}|十二|十一|十|[一二三四五六七八九两])(?:点|时|:|：)|(?:每天|每日|每周[一二三四五六日天1-7])(?:提醒|整理|汇总|总结|发送|生成|检查|统计|推送)))"#,
        options: .regularExpression) != nil
  }
  @discardableResult func begin(_ text: String, _ app: AppStore) -> Bool {
    guard !busy, !app.restoringBackup else { return false }
    close()
    original = text == "/task" ? "" : text
    turn = Turn(text: text, token: nil)
    return true
  }
  func close() {
    turn = nil
    card = nil
    original = ""
    answer = ""
    prompt = nil
    failed = false
    busy = false
  }
  func openTask(_ id: String) {
    close()
    turn = Turn(text: "", token: nil, readTask: id)
  }
  func send(_ token: String, text: String = "") {
    guard !busy else { return }
    prompt = nil
    failed = false
    busy = true
    turn = Turn(text: text, token: token)
  }
  func load(_ app: AppStore, _ request: Turn) async {
    guard app.session != nil, turn?.id == request.id, !Task.isCancelled else { return }
    busy = true
    let generation = app.generation
    let thread = app.currentID
    do {
      var data: [String: Any] = ["text": request.text, "zone": request.zone]
      if let target = request.readTask { data["readTask"] = target }
      if let token = request.token { data["token"] = token }
      let result: DialogueCard = try await app.feishu("dialogue", body: data, key: request.id)
      guard !Task.isCancelled, app.generation == generation, thread == app.currentID,
        turn?.id == request.id
      else { return }
      if result.kind == "task", let id = result.id {
        if result.poll == true || result.actions.contains(where: { $0.symbol == "answer" }) {
          app.live.show(
            "cloud", id: id,
            state: result.actions.contains(where: { $0.symbol == "answer" })
              ? "waiting" : "running", app: app)
        } else {
          app.live.end("cloud", id: id)
        }
      }
      card = result
      answer = ""
      busy = false
    } catch {
      guard !Task.isCancelled, turn?.id == request.id else { return }
      busy = false
      failed = true
    }
  }
}

struct TaskDialogueCard: View {
  @Environment(AppStore.self) private var app
  @Environment(\.scenePhase) private var scene
  @Bindable var chat: TaskDialogue
  @State private var document: ResultDocument?
  @State private var filename = ""
  @State private var exporting = false
  @State private var downloadError = false
  @State private var downloading = false
  @State private var linking = false
  @State private var measured: CGFloat = 260
  private var schedule: DialogueCard.Schedule? { chat.failed ? nil : chat.card?.schedule }
  private var more: [DialogueCard.Choice] {
    guard schedule != nil || chat.card?.kind == "task", !chat.failed,
      let actions = chat.card?.actions,
      actions.contains(where: { $0.style == "primary" || $0.style == "input" })
    else { return [] }
    return actions.filter { $0.style == "normal" || $0.style == "danger" }
  }
  private func visibleActions(_ card: DialogueCard) -> [DialogueCard.Choice] {
    let hidden = Set(more.map(\.token))
    let items = card.actions.filter { !hidden.contains($0.token) }
    guard card.kind == "review" else { return items }
    return items.filter { $0.style != "primary" } + items.filter { $0.style == "primary" }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        FeishuMark(size: 22)
        Text(
          chat.card?.kind == "task" && chat.card?.panel != nil
            ? L10n.text("我的任务", "我的任務", "My tasks")
            : chat.card?.title ?? L10n.text("飞书任务", "飛書任務", "Feishu tasks")
        )
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(Brand.ink.opacity(0.74))
        .lineLimit(2)
        Spacer()
        if chat.busy { ProgressView() }
        if !more.isEmpty {
          Menu {
            ForEach(more, id: \.token) { action in
              Button(action.label, role: action.style == "danger" ? .destructive : nil) {
                chat.send(action.token)
              }
            }
          } label: {
            Image(systemName: "ellipsis").frame(width: 44, height: 44)
          }
          .accessibilityLabel(L10n.text("更多操作", "更多操作", "More actions")).disabled(chat.busy)
        }
        Button {
          chat.close()
        } label: {
          Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(
            .secondary
          ).frame(width: 26, height: 26).background(Brand.fill, in: Circle()).frame(
            width: 44, height: 44
          ).contentShape(Rectangle())
        }.accessibilityLabel(L10n.text("关闭", "關閉", "Close")).accessibilityIdentifier(
          "dialogue.close")
      }
      ScrollView {
        VStack(alignment: .leading, spacing: 8) {
          if app.session == nil {
            Button(L10n.text("登录企业账号", "登入企業帳號", "Sign in to enterprise")) { app.present(.account) }
              .buttonStyle(CardPrimary())
          } else if chat.failed {
            CardFact(
              text:
                L10n.text(
                  "暂时无法确认状态，请先查看任务或计划。", "暫時無法確認狀態，請先查看任務或計畫。",
                  "Check your tasks or plans before trying again."), symbol: "warning",
              tone: "warning")
            if !chat.original.isEmpty { Text(chat.original).textSelection(.enabled) }
            Button(L10n.text("查看任务和计划", "查看任務和計畫", "Tasks and plans")) { chat.begin("/task", app) }
              .buttonStyle(CardPrimary())
            Button(Panel.channels.title) { app.present(.channels) }
          } else if let card = chat.card {
            if let schedule {
              ScheduleSummary(plan: schedule)
            } else if let panel = card.panel {
              DialogueSummary(panel: panel)
            } else if !card.body.isEmpty {
              if ["warning", "disabled"].contains(card.kind) {
                CardFact(text: card.body, symbol: "warning", tone: "warning")
              } else if card.kind == "link" {
                CardFact(text: card.body, symbol: "destination")
              } else {
                Text(card.body).foregroundStyle(.secondary).textSelection(.enabled).padding(
                  .bottom, 4)
              }
            }
            if card.kind == "link" {
              Button(L10n.text("绑定飞书", "綁定飛書", "Link Feishu")) { linking = true }.buttonStyle(
                CardPrimary())
            }
            if let prompt = chat.prompt {
              TextField(prompt.label, text: $chat.answer, axis: .vertical).textFieldStyle(
                .roundedBorder
              ).lineLimit(1...3).accessibilityIdentifier("dialogue.input")
              HStack {
                Button(L10n.text("取消", "取消", "Cancel")) {
                  chat.prompt = nil
                  chat.answer = ""
                }
                Spacer()
                Button(prompt.label) { chat.send(prompt.token, text: chat.answer.trimmed) }
                  .buttonStyle(CardPrimary()).disabled(chat.answer.trimmed.isEmpty)
                  .accessibilityIdentifier("dialogue.submit")
              }
            } else {
              if let id = card.id, let files = card.files {
                ForEach(files, id: \.file_id) { file in
                  Button {
                    downloading = true
                    downloadError = false
                    Task {
                      defer { downloading = false }
                      do {
                        let data = try await app.feishuFile(id, file: file)
                        guard chat.card?.id == id else { return }
                        document = ResultDocument(data)
                        filename = file.name
                        exporting = true
                      } catch { downloadError = true }
                    }
                  } label: {
                    HStack(spacing: 10) {
                      Image(systemName: "doc.text").foregroundStyle(CardPalette.accent)
                      Text(file.name).lineLimit(2).truncationMode(.middle).multilineTextAlignment(
                        .leading)
                      Spacer(minLength: 4)
                      if downloading {
                        ProgressView().controlSize(.small)
                      } else {
                        Image(systemName: "arrow.down.circle").foregroundStyle(CardPalette.accent)
                      }
                    }.frame(minHeight: 24).cardInset(Brand.ink.opacity(0.55))
                  }.buttonStyle(.plain).accessibilityLabel(file.name).disabled(downloading)
                }
                if downloadError { Text(L10n.text("下载失败", "下載失敗", "Download failed")) }
              }
              DialogueActions(kind: card.kind, items: visibleActions(card)) { action in
                if action.style == "input" { chat.prompt = action } else { chat.send(action.token) }
              }
            }
          } else {
            Text(chat.original)
          }
        }.frame(maxWidth: .infinity, alignment: .leading).disabled(chat.busy)
          .onGeometryChange(for: CGFloat.self) {
            $0.size.height
          } action: {
            measured = $0
          }
      }.frame(height: min(330, measured)).scrollBounceBehavior(.basedOnSize)
        .id(chat.failed ? nil : (chat.card?.id ?? chat.turn?.id))
    }.font(.subheadline).padding(.horizontal, 16).padding(.bottom, 16).functionSurface().padding(
      .bottom, 6
    )
    .sheet(isPresented: $linking, onDismiss: { chat.begin("/task", app) }) {
      NavigationStack {
        FeishuPanel().toolbar {
          ToolbarItem(placement: .confirmationAction) {
            Button(L10n.text("完成", "完成", "Done")) { linking = false }
          }
        }
      }
    }
    .fileExporter(
      isPresented: $exporting, document: document, contentType: .data, defaultFilename: filename
    ) { _ in document = nil }
    .task(id: chat.turn?.id) {
      if let request = chat.turn, !chat.failed { await chat.load(app, request) }
    }
    .task(
      id: scene == .active && !app.showDrawer && chat.prompt == nil && !chat.busy && !chat.failed
        && chat.card?.poll == true ? chat.card?.refresh : nil
    ) {
      guard scene == .active, !app.showDrawer, chat.prompt == nil, !chat.busy, !chat.failed,
        chat.card?.poll == true, let token = chat.card?.refresh
      else { return }
      do { try await Task.sleep(for: .seconds(5)) } catch { return }
      chat.send(token)
    }
  }
}

private struct ScheduleSummary: View {
  let plan: DialogueCard.Schedule
  @Environment(\.colorScheme) private var scheme
  private let accent = CardPalette.accent
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(plan.task).font(.title3.bold()).fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
      VStack(alignment: .leading, spacing: 5) {
        ViewThatFits(in: .horizontal) {
          HStack(spacing: 9) {
            frequency
            Spacer(minLength: 8)
            clockTime
          }
          VStack(alignment: .leading, spacing: 6) {
            frequency
            clockTime
          }
        }
        Text(
          plan.caption
            ?? [plan.next.map { L10n.text("下次 ", "下次 ", "Next ") + $0 }, plan.zone].compactMap {
              $0
            }
            .joined(separator: " · ")
        )
        .font(.caption).foregroundStyle(Brand.ink.opacity(0.68)).fixedSize(
          horizontal: false, vertical: true)
      }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(
        .vertical, 10
      )
      .background(
        accent.opacity(scheme == .dark ? 0.14 : 0.065), in: RoundedRectangle(cornerRadius: 14))
      ViewThatFits(in: .horizontal) {
        HStack(spacing: 12) {
          location
          Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
          destination
        }
        VStack(alignment: .leading, spacing: 8) {
          location
          destination
        }
      }.font(.subheadline).foregroundStyle(Brand.ink.opacity(0.82))
      if let notice = plan.notice { Text(notice).font(.caption).foregroundStyle(.secondary) }
    }.padding(.bottom, 5)
  }
  private var frequency: some View {
    HStack(spacing: 8) {
      Image(systemName: "clock").font(.title3.weight(.medium)).foregroundStyle(accent)
      Text(plan.repeat).font(.subheadline.weight(.semibold)).foregroundStyle(accent)
    }
  }
  private var clockTime: some View {
    Text(plan.time).font(.system(.title2, design: .rounded, weight: .bold)).monospacedDigit()
  }
  private var location: some View {
    Label(plan.place, systemImage: plan.device ? "desktopcomputer" : "cloud")
  }
  private var destination: some View { Label(plan.recipient, systemImage: "paperplane") }
}
