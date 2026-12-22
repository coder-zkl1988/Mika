import Foundation
import ImageIO
import UIKit

struct WindowReply: Decodable, Sendable {
  struct Item: Decodable, Identifiable, Sendable {
    let room, source: String
    var id: String { room }
    let created: Double
  }
  let items: [Item]?
  let mode, code, image, result, room: String?
  let frame: Int?
  let requested, finished, interactive: Bool?
  static func decode(_ bytes: Data) throws -> Self {
    guard bytes.count <= 1_500_000 else { throw HiError.limit }
    return try JSONDecoder().decode(Self.self, from: bytes)
  }
}

struct WindowTarget: Codable, Sendable {
  let room, key: String
  let source: String
  let expires: Date
  var cloudBrowser: Bool { source == "browser" }
  static func credential() -> String {
    UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "")
  }
}

struct WindowGesture {
  static func normalized(_ point: CGPoint, bounds: CGSize, image: CGSize) -> CGPoint? {
    guard image.width > 0, image.height > 0, bounds.width > 0, bounds.height > 0 else { return nil }
    let ratio = min(bounds.width / image.width, bounds.height / image.height)
    let x = (point.x - bounds.width / 2) / (ratio * image.width) + 0.5
    let y = (point.y - bounds.height / 2) / (ratio * image.height) + 0.5
    guard (0...1).contains(x), (0...1).contains(y) else { return nil }
    return CGPoint(x: x, y: y)
  }
}

@MainActor @Observable final class WindowSession {
  var image: UIImage?
  var interactive = false
  var mode = "waiting"
  var code = ""
  var result = ""
  var requested = false
  var finished = false
  var frame = 0
  var title = ""
  var connecting = false
  private var target: WindowTarget?
  private var local: LocalDesktop?
  private var lan: URLSession?
  private var job: Task<Void, Never>?
  private var epoch = UUID()
  private var command: [String: Any]?
  private var lastFrame = Date.distantPast
  private var context = UUID()
  var currentRoom: String? { target?.room }
  var device: Bool { target?.cloudBrowser == false }
  var viaRelay: Bool { local == nil }
  var mayControl: Bool {
    interactive && mode == "control" && image != nil && !finished
      && Date().timeIntervalSince(lastFrame) < 4
  }

  static func savedKey(_ app: AppStore) -> String {
    "window." + WebBrowser.scope((app.session?.owner ?? "") + "/" + (app.session?.sessionID ?? ""))
  }
  static func saved(_ app: AppStore) -> [WindowTarget] {
    guard app.session != nil else { return [] }
    return ((try? app.keychain.read([WindowTarget].self, key: savedKey(app))) ?? []).filter {
      $0.expires > Date()
    }
  }
  func start(
    app: AppStore, room: String? = nil, source: String, desktop: LocalDesktop? = nil,
    url: String? = nil, goal: String = "", resume: WindowTarget? = nil
  ) {
    app.stopWindow(keepCloud: resume != nil)
    context = app.generation
    interactive = false
    mode = "waiting"
    image = nil
    frame = 0
    code = ""
    result = ""
    requested = false
    finished = false
    connecting = true
    local = desktop
    if let desktop {
      let config = URLSessionConfiguration.ephemeral
      config.httpShouldSetCookies = false
      config.httpCookieStorage = nil
      config.connectionProxyDictionary = [:]
      config.urlCache = nil
      config.urlCredentialStorage = nil
      lan = URLSession(configuration: config, delegate: DesktopTrust(desktop), delegateQueue: nil)
    }
    let id = epoch
    let secret = resume?.key ?? WindowTarget.credential()
    title =
      source == "browser"
      ? L10n.text("云端浏览器", "雲端瀏覽器", "Cloud browser")
      : desktop != nil
        ? L10n.text("局域网", "區域網路", "Local network") : L10n.text("云端中转", "雲端中繼", "Cloud relay")
    app.taskStage.show(.remote)
    app.panel = nil
    app.showDrawer = false
    job = Task { [weak app] in
      guard let app else { return }
      do {
        try self.check(id, app)
        var active: WindowTarget
        if let url {
          let opened = try await self.send(
            ["action": "open", "source": "browser", "url": url, "goal": goal, "key": secret],
            app: app)
          try self.check(id, app)
          guard let created = opened.room else { throw HiError.invalidResponse }
          active = WindowTarget(
            room: created, key: secret, source: source, expires: Date().addingTimeInterval(900))
          try app.keychain.write(
            Array(([active] + Self.saved(app)).prefix(4)), key: Self.savedKey(app))
        } else {
          active =
            resume
            ?? WindowTarget(
              room: room ?? "lan", key: secret, source: source,
              expires: Date().addingTimeInterval(900))
        }
        self.target = active
        if resume != nil { self.command = ["op": "release"] }
        var first = !active.cloudBrowser
        while !Task.isCancelled {
          try self.check(id, app)
          var fields: [String: Any] = [
            "action": first ? "join" : "pull", "room": active.room, "key": active.key,
          ]
          if !first, let command = self.command {
            fields["command"] = command
            self.command = nil
          }
          let reply = try await self.send(fields, app: app)
          try self.check(id, app)
          guard let mode = reply.mode, ["waiting", "watch", "control"].contains(mode) else {
            throw HiError.invalidResponse
          }
          self.interactive = reply.interactive == true
          self.mode = self.command?["op"] as? String == "release" ? "watch" : mode
          self.code = reply.code ?? ""
          self.requested = reply.requested == true
          self.connecting = false
          self.finished = reply.finished == true
          if let content = reply.result { self.result = content }
          if let encoded = reply.image, mode != "waiting", let frame = reply.frame, frame > 0 {
            if frame != self.frame || self.image == nil {
              guard let data = Data(base64Encoded: encoded), data.count <= 450000,
                let src = CGImageSourceCreateWithData(data as CFData, nil),
                CGImageSourceGetType(src) as String? == "public.jpeg",
                let info = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                let w = info[kCGImagePropertyPixelWidth] as? Int,
                let h = info[kCGImagePropertyPixelHeight] as? Int, (1...2048).contains(w),
                (1...2048).contains(h),
                let picture = UIImage(data: data)
              else { throw HiError.invalidResponse }
              self.image = picture
              self.frame = frame
              self.lastFrame = Date()
            }
          } else {
            self.image = nil
          }
          app.live.show(
            active.cloudBrowser ? "cloudBrowser" : "remote", id: active.room,
            state: self.finished
              ? "done" : mode == "waiting" || self.requested ? "waiting" : "running", app: app)
          if self.finished { break }
          first = false
          try await Task.sleep(
            for: .milliseconds(self.image == nil ? 450 : self.local == nil ? 320 : 165))
        }
      } catch {
        guard self.epoch == id, !Task.isCancelled else { return }
        self.mode = "ended"
        self.image = nil
        self.connecting = false
        self.command = nil
        self.finished = true
        app.live.end("remote")
      }
    }
  }
  private func check(_ id: UUID, _ app: AppStore) throws {
    guard !Task.isCancelled, epoch == id, context == app.generation, app.taskStage.source == .remote
    else { throw HiError.interrupted }
  }
  private func send(_ fields: [String: Any], app: AppStore) async throws -> WindowReply {
    if let local, let lan {
      return try await Self.direct(local, lan, JSONSerialization.data(withJSONObject: fields))
    }
    return try WindowReply.decode(await app.windowRequest(fields))
  }
  nonisolated private static func direct(_ local: LocalDesktop, _ lan: URLSession, _ payload: Data)
    async throws -> WindowReply
  {
    guard let url = URL(string: "https://\(local.host):\(local.port)/task-view") else {
      throw HiError.invalidServer
    }
    var r = URLRequest(url: url, timeoutInterval: 5)
    r.httpMethod = "POST"
    r.httpBody = payload
    r.setValue("application/json", forHTTPHeaderField: "Content-Type")
    let (bytes, response) = try await lan.bytes(for: r, delegate: DesktopTrust(local))
    try HTTPClient.check(response)
    guard (1...1_500_000).contains(response.expectedContentLength) else { throw HiError.limit }
    var data = Data()
    data.reserveCapacity(Int(response.expectedContentLength))
    for try await byte in bytes {
      guard data.count < 1_500_000 else { throw HiError.limit }
      data.append(byte)
    }
    return try WindowReply.decode(data)
  }
  func control(_ op: String, from: CGPoint? = nil, to: CGPoint? = nil, expected: Int? = nil) {
    guard !finished else { return }
    if op == "release" {
      command = ["op": op]
      mode = "watch"
      requested = false
      return
    }
    guard command == nil else { return }
    if op == "take" && interactive && mode == "watch" {
      command = ["op": op]
      requested = true
      return
    }
    guard mayControl, let expected, expected > 0, frame - expected <= 4 else { return }
    var data: [String: Any] = ["op": op, "frame": expected, "nonce": WindowTarget.credential()]
    if let from {
      data["x"] = from.x
      data["y"] = from.y
    }
    if let to {
      data["x2"] = to.x
      data["y2"] = to.y
    }
    command = data
  }
  func stop(_ app: AppStore, keepCloud: Bool = false) {
    epoch = UUID()
    job?.cancel()
    job = nil
    image = nil
    command = nil
    result = ""
    requested = false
    connecting = false
    let transport = lan
    let peer = local
    let ref = target
    target = nil
    lan = nil
    local = nil
    guard let ref, context == app.generation else {
      transport?.invalidateAndCancel()
      return
    }
    let fields: [String: Any] = ["action": "close", "room": ref.room, "key": ref.key]
    if ref.cloudBrowser {
      if keepCloud {
        if mode == "control" || mode == "watch" {
          let session = app.generation
          Task {
            if app.generation == session {
              _ = try? await app.windowRequest([
                "action": "pull", "key": ref.key, "room": ref.room, "command": ["op": "release"],
              ])
            }
          }
        }
        return
      }
      try? app.keychain.write(
        Self.saved(app).filter { $0.room != ref.room }, key: Self.savedKey(app))
    }
    let generation = app.generation
    Task { [weak app] in
      if let transport, let peer {
        _ = try? await Self.direct(peer, transport, JSONSerialization.data(withJSONObject: fields))
        transport.invalidateAndCancel()
      } else if let app, generation == app.generation {
        _ = try? await app.windowRequest(fields)
      }
    }
  }
}
