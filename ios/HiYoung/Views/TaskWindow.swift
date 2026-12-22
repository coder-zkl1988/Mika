import SwiftUI
import WebKit

struct WindowLayout {
  let bounds: CGSize
  let scale: CGFloat
  let minimized: Bool
  var size: CGSize {
    let width = min(
      max(0, bounds.width - 20), minimized ? 62 : max(214, min(560, bounds.width * scale)))
    let height = min(
      max(0, bounds.height - 20), minimized ? 54 : max(210, min(width * 1.38, bounds.height * 0.74))
    )
    return CGSize(width: width, height: height)
  }
  func position(right: Bool, y: CGFloat, delta: CGSize = .zero) -> CGPoint {
    let w = max(0, bounds.width - size.width - 20)
    let h = max(0, bounds.height - size.height - 20)
    return CGPoint(
      x: 10 + min(w, max(0, (right ? w : 0) + delta.width)),
      y: 10 + min(h, max(0, y * h + delta.height)))
  }
  func snap(right: Bool, y: CGFloat, delta: CGSize) -> (Bool, CGFloat) {
    let point = position(right: right, y: y, delta: delta)
    let h = bounds.height - size.height - 20
    return (point.x + size.width / 2 >= bounds.width / 2, h > 0 ? (point.y - 10) / h : y)
  }
}

@MainActor @Observable final class TaskStage {
  enum Source { case browser, remote }
  var agent: BrowserAgent?
  var finishedTab: UUID?
  var manualNotice = false
  var source: Source?
  var minimized = false
  var full = false
  var right = true
  var heightFraction: CGFloat = 0.1
  var scale: CGFloat = 0.66
  var visible: Bool { source != nil }
  func show(_ kind: Source) {
    finishedTab = nil
    manualNotice = false
    source = kind
    minimized = false
    full = false
  }
  func close() {
    finishedTab = nil
    manualNotice = false
    source = nil
    minimized = false
    full = false
  }
}

struct TaskWindow: View {
  @Environment(AppStore.self) private var app
  @Environment(\.accessibilityReduceMotion) private var reduce
  @Environment(\.scenePhase) private var phase
  @GestureState private var drag = CGSize.zero
  @GestureState private var zoom: CGFloat = 1
  @State private var work: Task<Void, Never>?
  @State private var proposal: WebPageAction?
  @State private var problem: String?
  @State private var ask = false
  @State private var revision = UUID()
  @State private var request = ""
  @FocusState private var focused: Bool
  private var stage: TaskStage { app.taskStage }
  private var browser: WebBrowser { app.webBrowser }
  private var local: Bool { stage.source == .browser }
  private var controlling: Bool { local && stage.agent != nil }
  private var title: String {
    local ? browser.current?.link?.url.host() ?? Panel.web.title : app.remote.title
  }
  var body: some View {
    GeometryReader { proxy in
      let layout = WindowLayout(
        bounds: proxy.size, scale: max(0.5, min(1, stage.scale * zoom)), minimized: stage.minimized)
      let p = layout.position(right: stage.right, y: stage.heightFraction, delta: drag)
      let compact = stage.minimized || (!stage.full && layout.size.height < 165)
      VStack(spacing: 0) {
        if compact {
          Button {
            stage.minimized = false
            if layout.size.height < 165 && !layout.minimized { expand() }
          } label: {
            Image(systemName: local ? "globe" : "display").font(.title2).foregroundStyle(
              CardPalette.accent
            ).frame(maxWidth: .infinity, maxHeight: .infinity)
          }.accessibilityLabel(title).accessibilityIdentifier("task.restore").simultaneousGesture(
            move(layout))
        } else {
          HStack(spacing: 0) {
            Image(systemName: "line.3.horizontal").font(.caption).padding(.leading, 10)
            Text(verbatim: title).font(.caption.weight(.medium)).lineLimit(1).truncationMode(
              .middle
            ).padding(.leading, 6).frame(maxWidth: .infinity, alignment: .leading)
            icon("minus", "task.minimize", L10n.text("收起", "收起", "Minimize")) {
              cancel()
              stage.full = false
              if !local && (app.remote.mode == "control" || app.remote.requested) {
                app.remote.control("release")
              }
              stage.minimized = true
            }
            icon(
              stage.full
                ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
              "task.expand", L10n.text("切换大小", "切換大小", "Toggle size")
            ) { expand() }
            icon("xmark", "task.close", L10n.text("结束预览", "結束預覽", "End preview")) { close() }
          }.frame(height: 44).contentShape(Rectangle()).simultaneousGesture(move(layout))
          Divider()
          if local, let tab = browser.current, let web = tab.web {
            WebCanvas(view: web).id(ObjectIdentifier(web)).allowsHitTesting(
              work == nil && proposal == nil && !controlling)
            if tab.loading || work != nil || controlling { ProgressView().progressViewStyle(.linear) }
            if stage.manualNotice {
              Text(L10n.text("自动操作已停止，请手动处理。", "自動操作已停止，請手動處理。", "Automation stopped. Continue manually."))
                .font(.caption).padding(.horizontal, 6).padding(.top, 4)
            }
            if ask {
              HStack {
                TextField(L10n.text("让 AI 操作网页", "讓 AI 操作網頁", "Ask AI to act"), text: $request)
                  .focused($focused).textFieldStyle(.roundedBorder).accessibilityIdentifier(
                    "task.goal"
                  ).onSubmit { propose(tab) }
                icon(
                  "arrow.up.circle.fill", "task.propose",
                  L10n.text("预览操作", "預覽操作", "Preview action")
                ) { propose(tab) }.disabled(request.trimmed.isEmpty || work != nil)
              }.padding(.leading, 10)
              Text(
                L10n.text(
                  "模型会收到控件名称和要求，每步确认后执行。", "模型會收到控制項名稱和要求，每步確認後執行。",
                  "Your model sees control labels and your request. Approve each action.")
              ).font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 10)
            }
            HStack(spacing: 0) {
              icon("chevron.left", "task.back", L10n.text("后退", "返回", "Back")) {
                cancel()
                web.goBack()
              }.disabled(!tab.back)
              Spacer()
              Button {
                if controlling || ask || work != nil {
                  cancel()
                } else {
                  ask = true
                  focused = true
                }
              } label: {
                Label(
                  controlling || ask || work != nil
                    ? L10n.text("接管", "接管", "Take over") : L10n.text("操作网页", "操作網頁", "Ask AI"),
                  systemImage: controlling || ask || work != nil ? "hand.raised" : "sparkles"
                ).font(.footnote.weight(.medium)).lineLimit(1).frame(minHeight: 44)
              }.accessibilityIdentifier("task.assist")
              Spacer()
              resize
            }.padding(.horizontal, 4)
          } else if !local {
            RemoteCanvas(session: app.remote)
          } else {
            Color.clear.onAppear { if local { expand() } }
          }
        }
      }
      .frame(
        width: stage.full ? proxy.size.width : compact ? 62 : layout.size.width,
        height: stage.full ? proxy.size.height : compact ? 54 : layout.size.height
      )
      .background(Brand.paper).clipShape(.rect(cornerRadius: stage.full ? 0 : 18))
      .overlay(RoundedRectangle(cornerRadius: stage.full ? 0 : 18).strokeBorder(Brand.hair))
      .simultaneousGesture(
        MagnifyGesture().updating($zoom) { v, z, _ in
          if !stage.full && !stage.minimized && !local { z = v.magnification }
        }.onEnded { v in
          if !stage.full && !stage.minimized && !local {
            stage.scale = max(0.5, min(1, stage.scale * v.magnification))
          }
        }
      )
      .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
      .offset(x: stage.full ? 0 : p.x, y: stage.full ? 0 : p.y)
      .animation(reduce ? nil : .snappy(duration: 0.24), value: stage.minimized)
      .animation(reduce ? nil : .snappy(duration: 0.24), value: stage.right)
    }.buttonStyle(.plain)
      .onAppear {
        if local {
          browser.visible = true
          if let tab = browser.current {
            app.live.show("browser", id: tab.id.uuidString, state: "running", app: app)
          }
        }
      }
      .onDisappear {
        cancel()
        if local {
          browser.visible = false
          browser.current?.web?.pauseAllMediaPlayback(completionHandler: nil)
        }
        if !local && app.remote.mode == "control" { app.remote.control("release") }
      }
      .onChange(of: phase) { if phase != .active { cancel() } }
      .onChange(of: browser.current?.id) {
        if !controlling || browser.current?.automating != true { cancel() }
      }
      .onChange(of: app.currentID) { if controlling { cancel() } }
      .onChange(of: browser.prompt?.id) { if local && browser.prompt != nil { expand() } }
      .alert(
        L10n.text("确认网页操作", "確認網頁操作", "Review web action"),
        isPresented: Binding(get: { proposal != nil }, set: { if !$0 { proposal = nil } }),
        presenting: proposal
      ) { action in
        Button(L10n.text("接管", "接管", "Take over"), role: .cancel) { cancel() }
        Button(L10n.text("执行", "執行", "Run")) { run(action) }
      } message: {
        Text(verbatim: ($0.url.host() ?? "") + "\n" + $0.description)
      }
      .alert(
        L10n.text("浏览器", "瀏覽器", "Browser"),
        isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
      ) {
        Button("OK") {}
      } message: {
        Text(problem ?? "")
      }
  }
  private func icon(_ symbol: String, _ id: String, _ label: String, action: @escaping () -> Void)
    -> some View
  {
    Button(action: action) {
      Image(systemName: symbol).frame(width: 44, height: 44).contentShape(Rectangle())
    }.accessibilityLabel(label).accessibilityIdentifier(id)
  }
  private func move(_ layout: WindowLayout) -> some Gesture {
    DragGesture(minimumDistance: 6).updating($drag) { v, state, _ in state = v.translation }.onEnded
    { v in
      (stage.right, stage.heightFraction) = layout.snap(
        right: stage.right, y: stage.heightFraction, delta: v.translation)
    }
  }
  private var resize: some View {
    icon("arrow.up.backward.and.arrow.down.forward", "task.resize", L10n.text("缩放", "縮放", "Resize"))
    { stage.scale = stage.scale > 0.78 ? 0.6 : 0.94 }
    .simultaneousGesture(
      DragGesture(minimumDistance: 6).updating($zoom) { v, s, _ in
        s = max(0.5, 1 + v.translation.height / 280)
      }.onEnded { v in
        stage.scale = min(1, max(0.5, stage.scale * (1 + v.translation.height / 280)))
      })
  }
  private func cancel() {
    if controlling { app.stopReply() }
    stage.manualNotice = false
    revision = UUID()
    work?.cancel()
    work = nil
    proposal = nil
    ask = false
    focused = false
  }
  private func expand() {
    cancel()
    if local {
      app.stopWindow()
      app.present(.web)
    } else {
      stage.full.toggle()
    }
  }
  private func close() {
    cancel()
    app.stopWindow()
  }
  private func propose(_ tab: WebTab) {
    guard !request.trimmed.isEmpty, work == nil, phase == .active else { return }
    focused = false
    let id = revision
    work = Task {
      defer { if revision == id { work = nil } }
      do {
        let action = try await tab.propose(request.trimmed, using: app)
        guard revision == id, local, tab === browser.current else { return }
        app.live.show("browser", id: tab.id.uuidString, state: "waiting", app: app)
        proposal = action
      } catch { if revision == id { problem = HiError.message(error) } }
    }
  }
  private func run(_ action: WebPageAction) {
    guard let tab = browser.current, phase == .active, local else { return }
    let id = revision
    work = Task {
      defer {
        if revision == id {
          work = nil
          ask = false
        }
      }
      do {
        app.live.show("browser", id: tab.id.uuidString, state: "running", app: app)
        try await tab.perform(action)
        request = ""
      } catch { if revision == id { problem = HiError.message(error) } }
    }
  }
}
