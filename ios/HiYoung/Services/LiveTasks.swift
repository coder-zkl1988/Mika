import ActivityKit
import Foundation
import SwiftUI

@MainActor @Observable final class LiveTasks {
  typealias Item = Activity<LiveAttributes>
  private var tokens = [UUID: Task<Void, Never>]()
  private var delayed: Task<Void, Never>?
  private var active = [String: Item]()
  private var phase = [String: LiveAttributes.ContentState]()
  private var references = [String: String]()
  private var stopHandler: (() -> Void)?
  var confirming = false
  var enabled = !UserDefaults.standard.bool(forKey: "live.disabled") {
    didSet {
      UserDefaults.standard.set(!enabled, forKey: "live.disabled")
      if !enabled { clear() }
    }
  }
  nonisolated private static func finish(_ id: String) async {
    guard let current = Item.activities.first(where: { $0.id == id }) else { return }
    await current.end(nil, dismissalPolicy: .immediate)
  }
  nonisolated private static func update(
    _ id: String, _ content: ActivityContent<LiveAttributes.ContentState>
  ) async {
    guard let current = Item.activities.first(where: { $0.id == id }) else { return }
    await current.update(content)
  }
  static func ticket(_ url: URL) -> UUID? {
    guard url.scheme == "wandot-task", ["stop", "open"].contains(url.host),
      url.pathComponents.count == 2
    else { return nil }
    return UUID(uuidString: url.lastPathComponent)
  }
  func startReply(_ app: AppStore, id: String) {
    delayed?.cancel()
    let generation = app.sendGeneration
    delayed = Task { [weak self, weak app] in
      try? await Task.sleep(for: .seconds(3))
      guard let app, app.sendGeneration == generation, app.generatingID == id, !Task.isCancelled
      else { return }
      self?.show("reply", id: id, state: "running", step: app.replyProgress.steps.count, app: app)
    }
  }
  func progress(_ app: AppStore, thread: String, event: ReplyProgress.Event) {
    guard active["reply"] != nil else { return }
    let state: String
    if case .start(.tool) = event { state = "tool" } else { state = "running" }
    show("reply", id: thread, state: state, step: app.replyProgress.steps.count, app: app)
  }
  private func scope(_ app: AppStore) -> String {
    WebBrowser.scope((app.session?.owner ?? "guest") + "/" + (app.session?.sessionID ?? ""))
  }
  private func storage(_ id: UUID) -> String { "live.ref." + id.uuidString }
  func restore(_ app: AppStore) {
    for item in Item.activities {
      let kind = item.attributes.kind
      let key = storage(item.attributes.ticket)
      if ["cloud", "cloudBrowser"].contains(kind),
        let data = UserDefaults.standard.stringArray(forKey: key),
        data.count == 2, data[0] == scope(app), enabled
      {
        active[kind] = item
        references[kind] = data[1]
        watch(item, id: data[1], app: app)
      } else {
        UserDefaults.standard.removeObject(forKey: key)
        Task { [id = item.id] in await Self.finish(id) }
      }
    }
  }
  func show(_ kind: String, id: String, state: String, step: Int = 0, app: AppStore) {
    guard enabled, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    let value = LiveAttributes.ContentState(phase: state, step: step)
    let content = ActivityContent(
      state: value, staleDate: Date().addingTimeInterval(kind == "cloud" ? 900 : 120))
    if let item = active[kind], references[kind] == id {
      guard phase[kind] != value else { return }
      phase[kind] = value
      Task { [id = item.id] in await Self.update(id, content) }
      return
    }
    end(kind)
    let attributes = LiveAttributes(ticket: UUID(), kind: kind)
    guard
      let item =
        (try? Item.request(
          attributes: attributes, content: content,
          pushType: ["cloud", "cloudBrowser"].contains(kind) ? .token : nil))
        ?? (try? Item.request(attributes: attributes, content: content, pushType: nil))
    else { return }
    active[kind] = item
    phase[kind] = value
    references[kind] = id
    if ["cloud", "cloudBrowser"].contains(kind) {
      UserDefaults.standard.set([scope(app), id], forKey: storage(attributes.ticket))
      watch(item, id: id, app: app)
    }
  }
  private func watch(_ item: Item, id: String, app: AppStore) {
    let ticket = item.attributes.ticket
    let context = app.generation
    tokens[ticket]?.cancel()
    tokens[ticket] = Task { [weak app, weak self] in
      for await data in item.pushTokenUpdates {
        guard let app, !Task.isCancelled, context == app.generation,
          self?.references[item.attributes.kind] == id
        else { return }
        let token = data.map { String(format: "%02x", $0) }.joined()
        _ = try? await app.windowRequest([
          "action": "activity", "task": id, "token": token, "kind": item.attributes.kind,
        ])
      }
    }
  }
  func end(_ kind: String, id: String? = nil) {
    if let id, references[kind] != id { return }
    if kind == "reply" {
      delayed?.cancel()
      delayed = nil
    }
    guard let item = active.removeValue(forKey: kind) else { return }
    tokens.removeValue(forKey: item.attributes.ticket)?.cancel()
    UserDefaults.standard.removeObject(forKey: storage(item.attributes.ticket))
    references[kind] = nil
    phase[kind] = nil
    Task { [id = item.id] in await Self.finish(id) }
  }
  func clear() {
    delayed?.cancel()
    for kind in Array(active.keys) { end(kind) }
    confirming = false
    stopHandler = nil
  }
  func accept(_ url: URL, app: AppStore, chat: TaskDialogue) {
    guard let ticket = Self.ticket(url),
      let (kind, item) = active.first(where: { $0.value.attributes.ticket == ticket }),
      let id = references[kind]
    else { return }
    app.panel = nil
    app.showDrawer = false
    if kind == "reply" { app.open(id) }
    if kind == "cloud" { chat.openTask(id) }
    if kind == "browser" || kind == "remote" || kind == "cloudBrowser" {
      app.taskStage.minimized = false
    }
    if kind == "cloudBrowser", let saved = WindowSession.saved(app).first(where: { $0.room == id }),
      app.remote.currentRoom != id
    {
      app.remote.start(app: app, source: "browser", resume: saved)
    }
    guard url.host == "stop" else { return }
    stopHandler = { [weak self, weak app] in
      guard let app, let self, self.active[kind]?.id == item.id else { return }
      switch kind {
      case "reply": if app.generatingID == id { app.stopReply() }
      case "cloud":
        Task {
          let context = app.generation
          do {
            let record: FeishuRecord = try await app.feishu("tasks/" + id)
            guard app.generation == context, self.references[kind] == id, record.id == id else {
              return
            }
            let _: FeishuRecord = try await app.feishu(
              "tasks/" + id + "/stop", body: ["version": record.version])
            self.end(kind, id: id)
            chat.begin("我的任务", app)
          } catch { if app.generation == context { app.error = HiError.message(error) } }
        }
      case "cloudBrowser":
        guard self.references[kind] == id, app.remote.currentRoom == id else { return }
        app.stopWindow()
      case "remote":
        guard app.remote.currentRoom == id else { return }
        app.stopWindow()
      case "browser":
        guard app.taskStage.source == .browser, app.webBrowser.current?.id.uuidString == id else {
          return
        }
        app.stopWindow()
      default: return
      }
    }
    confirming = true
  }
  func confirm() {
    stopHandler?()
    stopHandler = nil
  }
}

extension AppStore {
  func windowRequest(_ fields: [String: Any]) async throws -> Data {
    let body = try JSONSerialization.data(withJSONObject: fields)
    let http = api.http
    return try await authorized { session in
      let secure = session.origin.scheme?.lowercased() == "https"
      #if DEBUG
        guard secure || session.origin.host == "127.0.0.1" || session.origin.host == "localhost"
        else { throw HiError.invalidResponse }
      #else
        guard secure else { throw HiError.invalidResponse }
      #endif
      var r = http.request(
        Server.api(session.origin).appending(path: "mobile/task-window"), token: session.access,
        json: body)
      r.timeoutInterval = 15
      return try await http.data(r, limit: 1_500_000)
    }
  }
  func stopWindow(keepCloud: Bool = false) {
    if taskStage.agent != nil { stopReply() }
    remote.stop(self, keepCloud: keepCloud)
    if taskStage.source == .browser {
      webBrowser.visible = false
      webBrowser.current?.web?.pauseAllMediaPlayback(completionHandler: nil)
    }
    taskStage.close()
    live.end("browser")
    live.end("remote")
    if !keepCloud { live.end("cloudBrowser") }
  }
}
