import Foundation
import UIKit
import XCTest

@testable import WanDot

final class WindowTests: XCTestCase {
  func testGeometryRejectsLetterboxingAndSnapsInsideSafeArea() {
    let box = CGSize(width: 320, height: 450)
    let image = CGSize(width: 100, height: 300)
    XCTAssertNil(WindowGesture.normalized(CGPoint(x: 12, y: 150), bounds: box, image: image))
    XCTAssertEqual(
      WindowGesture.normalized(CGPoint(x: 160, y: 225), bounds: box, image: image),
      CGPoint(x: 0.5, y: 0.5))
    for width in [260, 320, 460, 800] {
      let layout = WindowLayout(
        bounds: CGSize(width: width, height: 460), scale: 0.8, minimized: false)
      let (right, y) = layout.snap(right: true, y: 0, delta: CGSize(width: -999, height: 999))
      XCTAssertFalse(right)
      XCTAssertEqual(y, 1)
      let placement = layout.position(right: right, y: y)
      XCTAssertGreaterThanOrEqual(placement.x, 0)
      XCTAssertLessThanOrEqual(placement.y + layout.size.height, 460)
    }
  }
  @MainActor func testActivityLinksCarryOnlyATicket() {
    let attr = LiveAttributes(ticket: UUID(), kind: "cloud")
    XCTAssertEqual(LiveTasks.ticket(attr.link(stop: true)!), attr.ticket)
    XCTAssertNil(LiveTasks.ticket(URL(string: "https://stop/" + attr.ticket.uuidString)!))
    XCTAssertNil(LiveTasks.ticket(URL(string: "wandot-task://stop/forged")!))
  }
  #if WINDOW_DESKTOP_TEST
    @MainActor func testPinnedDesktopConnection() async throws {
      guard let raw = ProcessInfo.processInfo.environment["WAN_TEST_DESKTOP"],
        let destination = LocalDesktop(raw)
      else { throw XCTSkip("Requires isolated desktop test window") }
      let app = AppStore(
        directory: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
      app.remote.start(app: app, source: "lan", desktop: destination)
      defer { app.stopWindow() }
      for _ in 0..<180 where app.remote.image == nil && !app.remote.finished {
        try await Task.sleep(for: .milliseconds(100))
      }
      XCTAssertFalse(app.remote.connecting)
      XCTAssertEqual(app.remote.mode, "watch")
      XCTAssertNotNil(app.remote.image)
      XCTAssertFalse(app.remote.mayControl)
      XCTAssertGreaterThan(app.remote.frame, 0)
      app.stopWindow()
      XCTAssertNil(app.remote.image)
      try await Task.sleep(for: .seconds(1))
    }

  #endif
  #if WINDOW_CLOUD_TEST
    @MainActor func testCloudBrowser() async throws {
      guard ProcessInfo.processInfo.environment["WAN_TEST_CLOUD"] == "1" else {
        throw XCTSkip("Requires isolated browser worker")
      }
      let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
      let app = AppStore(directory: root, keychain: Keychain(service: UUID().uuidString))
      app.session = EnterpriseSession(
        origin: URL(string: "http://127.0.0.1:49841")!, tenant: "tenant", user: "owner",
        tenantName: "QA", name: "QA", access: "window-fixture", refresh: "unused",
        expires: .distantFuture, refreshExpires: .distantFuture, sessionID: "test")
      defer {
        app.stopWindow()
        try? app.keychain.remove(WindowSession.savedKey(app))
        try? FileManager.default.removeItem(at: root)
      }
      app.remote.start(app: app, source: "browser", url: "https://docs.example.org/")
      for _ in 0..<250 where app.remote.image == nil && !app.remote.finished {
        try await Task.sleep(for: .milliseconds(100))
      }
      XCTAssertEqual(app.remote.result, "Orchid Lab")
      XCTAssertFalse(app.remote.mayControl)
      let saved = try XCTUnwrap(WindowSession.saved(app).first)
      app.stopWindow(keepCloud: true)
      XCTAssertNil(app.remote.image)
      app.remote.start(app: app, source: "browser", resume: saved)
      for _ in 0..<60 where app.remote.image == nil && !app.remote.finished {
        try await Task.sleep(for: .milliseconds(100))
      }
      XCTAssertEqual(app.remote.mode, "watch")
      app.remote.control("take")
      for _ in 0..<80 where !app.remote.mayControl { try await Task.sleep(for: .milliseconds(100)) }
      XCTAssertTrue(app.remote.mayControl)
      app.remote.control("tap", from: CGPoint(x: 0.1, y: 0.1), expected: app.remote.frame)
      for _ in 0..<100 where app.remote.result != "12345" {
        try await Task.sleep(for: .milliseconds(100))
      }
      XCTAssertEqual(app.remote.result, "12345")
      app.stopWindow()
      XCTAssertTrue(WindowSession.saved(app).isEmpty)
      try await Task.sleep(for: .seconds(1))
    }

    @MainActor func testRelayRequiresBothGrantsAndReleases() async throws {
      let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
      let app = AppStore(directory: root, keychain: Keychain(service: UUID().uuidString))
      app.session = EnterpriseSession(
        origin: URL(string: "http://127.0.0.1:49841")!, tenant: "tenant", user: "owner",
        tenantName: "QA", name: "QA", access: "window-fixture", refresh: "unused",
        expires: .distantFuture, refreshExpires: .distantFuture, sessionID: "test")
      func send(_ fields: [String: Any]) async throws -> [String: Any] {
        let response = try await app.windowRequest(fields)
        return try XCTUnwrap(try JSONSerialization.jsonObject(with: response) as? [String: Any])
      }
      let opened = try await send(["action": "create", "source": "android", "interactive": true])
      let room = try XCTUnwrap(opened["room"] as? String)
      let key = try XCTUnwrap(opened["key"] as? String)
      let host: [String: Any] = ["action": "exchange", "room": room, "key": key]
      defer {
        app.stopWindow()
        try? FileManager.default.removeItem(at: root)
      }
      app.remote.start(app: app, room: room, source: "android")
      for _ in 0..<60 where app.remote.code.isEmpty {
        try await Task.sleep(for: .milliseconds(100))
      }
      let joined = try await send(host)
      XCTAssertFalse(app.remote.code.isEmpty)
      XCTAssertEqual(joined["code"] as? String, app.remote.code)
      XCTAssertNil(app.remote.image)
      let frame = UIGraphicsImageRenderer(size: CGSize(width: 110, height: 200)).jpegData(
        withCompressionQuality: 0.5
      ) { c in
        UIColor.systemBlue.setFill()
        c.fill(CGRect(x: 0, y: 0, width: 110, height: 200))
      }.base64EncodedString()
      _ = try await send(
        host.merging(["mode": "watch", "code": app.remote.code, "image": frame, "frame": 1]) {
          _, new in new
        })
      for _ in 0..<50 where app.remote.image == nil {
        try await Task.sleep(for: .milliseconds(100))
      }
      XCTAssertNotNil(app.remote.image)
      XCTAssertFalse(app.remote.mayControl)
      app.remote.control("take")
      var pending = false
      for _ in 0..<40 where !pending {
        try await Task.sleep(for: .milliseconds(100))
        pending = try await send(host)["requested"] as? Bool == true
      }
      XCTAssertTrue(pending)
      _ = try await send(
        host.merging(["mode": "control", "code": app.remote.code, "image": frame, "frame": 2]) {
          _, new in new
        })
      for _ in 0..<50 where !app.remote.mayControl { try await Task.sleep(for: .milliseconds(100)) }
      XCTAssertTrue(app.remote.mayControl)
      app.remote.control("tap", from: CGPoint(x: 0.2, y: 0.4), expected: app.remote.frame)
      var command: [String: Any]?
      for _ in 0..<30 where command == nil {
        try await Task.sleep(for: .milliseconds(100))
        command = try await send(host)["command"] as? [String: Any]
      }
      XCTAssertEqual(command?["op"] as? String, "tap")
      let next = try await send(host)
      XCTAssertNil(next["command"])
      app.remote.control("release")
      try await Task.sleep(for: .seconds(1))
      let released = try await send(host)
      XCTAssertEqual(released["mode"] as? String, "watch")
      app.stopWindow()
      XCTAssertNil(app.remote.image)
      try await Task.sleep(for: .seconds(1))
    }
  #endif
}
