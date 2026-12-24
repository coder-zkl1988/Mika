import XCTest

@testable import WanDot

final class DeviceLinkTests: XCTestCase {
    private let pin = String(repeating: "a", count: 64)
    private let ticket = String(repeating: "b", count: 64)
    func testAccountInvitationBindsCodePeerAndDeadline() throws {
        let now = Date(timeIntervalSince1970: 0)
        let data = ["name": "Desktop", "id": String(repeating: "c", count: 64), "pin": pin, "ticket": ticket]
        let row = try XCTUnwrap(DesktopInvitation(["invitation": data, "ttl": 60], now: now))
        XCTAssertTrue(row.matches(ticket, pin, now: now))
        XCTAssertFalse(row.matches(ticket, ticket, now: now))
        XCTAssertFalse(row.matches(pin, pin, now: now))
        XCTAssertFalse(row.matches(ticket, pin, now: now.addingTimeInterval(60)))
        XCTAssertNil(DesktopInvitation(["invitation": data, "ttl": 61], now: now))
        XCTAssertNil(DesktopInvitation(["invitation": ["name": "Computer"], "ttl": 60], now: now))
    }

    func testPrivateEndpointAndFingerprint() {
        for host in ["192.168.1.20", "10.0.0.2", "172.16.1.1"] {
            XCTAssertNotNil(LocalDesktop(host + ":4455#" + pin))
        }
        for host in ["1.2.3.4", "127.0.0.1", "172.32.0.1", "192.168.0.256", "192.168.01.1", "server.local"] {
            XCTAssertNil(LocalDesktop(host + ":4455#" + pin))
        }
        XCTAssertNil(LocalDesktop("192.168.1.2:443#short"))
    }
    @MainActor func testBothApprovalsAndTicketRequiredForRelay() {
        let link = DeviceLink()
        let offer: ChannelJSON = ["type": "offer", "ticket": ticket, "pin": pin, "name": "Test"]
        XCTAssertEqual(link.handle(offer, target: nil)["type"] as? String, "waiting")
        let check: ChannelJSON = ["type": "check", "ticket": ticket, "approved": true]
        _ = link.handle(check, target: nil)
        XCTAssertFalse(link.connected)
        link.approve()
        _ = link.handle(["type": "connected", "ticket": ticket], target: nil)
        XCTAssertFalse(link.connected)
        _ = link.handle(check, target: nil)
        XCTAssertTrue(link.connected)
        XCTAssertFalse(link.direct)
        link.startSharing()
        XCTAssertFalse(link.sharingPending)
        let message: ChannelJSON = ["type": "message", "text": "test", "id": "1", "ticket": ticket]
        _ = link.handle(message, target: nil)
        _ = link.handle(message, target: nil)
        XCTAssertEqual(link.lines.count, 1)
        _ = link.handle(["type": "disconnect", "ticket": "other"], target: nil)
        XCTAssertTrue(link.connected)
        _ = link.handle(["type": "disconnect", "ticket": ticket], target: nil)
        XCTAssertTrue(link.lines.isEmpty)
        XCTAssertFalse(link.paired)
    }
}

extension DeviceLinkTests {
    @MainActor func testDesktopTasksStreamAndRecoverWithScopedFiles() async throws {
        let origin = try IntegrationTests.fixture()
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = AppStore(directory: root, keychain: Keychain(service: UUID().uuidString))
        try app.guestVault.prepare()
        app.personal = PersonalModel(base: origin.appending(path: "v1"), name: "test-model", key: "", vision: false)
        let desk = DeviceTasks()
        func call(_ path: String, _ body: ChannelJSON? = nil, query: String = "") -> ChannelJSON {
            var frame: ChannelJSON = ["id": UUID().uuidString, "path": path, "query": query]
            frame["body"] = body
            return desk.respond(frame, app: app)
        }
        let first = app.currentID
        let rejected = call("tasks", ["request_id": UUID().uuidString, "goal": "x", "conversation": first])
        XCTAssertEqual(rejected["status"] as? Int, 409)
        let upload = call("uploads", ["name": "memo.txt", "size": 4])
        let file = try XCTUnwrap((upload["body"] as? ChannelJSON)?["upload_id"] as? String)
        XCTAssertEqual(call("uploads/" + file, ["offset": 3, "data": "dGVzdA=="])["status"] as? Int, 400)
        XCTAssertEqual(call("uploads/" + file, ["offset": 0, "data": "dGVzdA=="])["status"] as? Int, 200)
        let key = UUID().uuidString
        let body: ChannelJSON = ["goal": "Summarize", "request_id": key, "attachments": [file]]
        XCTAssertEqual(call("tasks", body)["status"] as? Int, 201)
        XCTAssertEqual(call("tasks", body)["status"] as? Int, 200)
        for _ in 0..<100 {
            let row = call("tasks/" + key)["body"] as? ChannelJSON
            if row?["status"] as? String != "running" { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        let row = try XCTUnwrap(call("tasks/" + key)["body"] as? ChannelJSON)
        XCTAssertEqual(row["status"] as? String, "done")
        XCTAssertFalse((row["answer"] as? String ?? "").isEmpty)
        XCTAssertEqual(app.currentID, first)
        let rows = (call("tasks")["body"] as? ChannelJSON)?["tasks"] as? [ChannelJSON]
        XCTAssertEqual(rows?.count, 1)
        XCTAssertEqual(call("tasks/" + key + "/export", query: "offset=0")["status"] as? Int, 200)
        desk.reset()
        XCTAssertEqual(call("tasks/" + key)["status"] as? Int, 404)
    }
}

extension DeviceLinkTests {
    @MainActor func testPhoneOutboxReturnsOnlySelectedTasksAndAcceptsOneResult() throws {
        let link = DeviceLink()
        link.taskAccess = true
        let box = link.outbox
        XCTAssertTrue(box.share("goal", "snapshot"))
        XCTAssertTrue(box.share("goal", "snapshot"))
        XCTAssertEqual(box.items.count, 1)
        let item = try XCTUnwrap(box.items.first)
        func frame(_ op: String, _ text: String = "") -> ChannelJSON {
            ["id": UUID().uuidString, "path": "phone/" + item.id + "/" + op, "body": ["text": text]]
        }
        XCTAssertEqual(box.respond(frame("received"))["status"] as? Int, 200)
        XCTAssertTrue(box.items[0].received)
        XCTAssertEqual(box.respond(frame("result", "reply"))["status"] as? Int, 200)
        XCTAssertEqual(box.respond(frame("result", "reply"))["status"] as? Int, 200)
        XCTAssertEqual(box.respond(frame("result", "other"))["status"] as? Int, 409)
        XCTAssertEqual(box.items[0].result, "reply")
        link.taskAccess = false
        XCTAssertTrue(box.items.isEmpty)
        XCTAssertEqual(box.respond(frame("result", "late"))["status"] as? Int, 404)
    }

    @MainActor func testTerminalPhoneReceiptCanBeReconciledByTheOriginalRequestID() async throws {
        let origin = try IntegrationTests.fixture()
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = AppStore(directory: root, keychain: Keychain(service: UUID().uuidString))
        try app.guestVault.prepare()
        app.personal = PersonalModel(base: origin.appending(path: "v1"), name: "test-model", key: "", vision: false)
        let suite = "wandot-device-task-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let request = UUID().uuidString
        let body: ChannelJSON = ["goal": "Summarize", "request_id": request]
        func call(_ desk: DeviceTasks, _ path: String, _ body: ChannelJSON? = nil) -> ChannelJSON {
            var frame: ChannelJSON = ["id": UUID().uuidString, "path": path, "query": ""]
            frame["body"] = body
            return desk.respond(frame, app: app)
        }
        let first = DeviceTasks(persistence: defaults, scope: "test-owner")
        XCTAssertEqual(call(first, "tasks", body)["status"] as? Int, 201)
        for _ in 0..<100 {
            let row = call(first, "tasks/" + request)["body"] as? ChannelJSON
            if row?["status"] as? String != "running" { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual((call(first, "tasks/" + request)["body"] as? ChannelJSON)?["status"] as? String, "done")
        first.reset()
        let restored = DeviceTasks(persistence: defaults, scope: "test-owner")
        XCTAssertEqual((call(restored, "tasks/" + request)["body"] as? ChannelJSON)?["status"] as? String, "done")
        XCTAssertEqual(call(restored, "tasks", body)["status"] as? Int, 200)
        let foreign = DeviceTasks(persistence: defaults, scope: "different-owner")
        XCTAssertEqual(call(foreign, "tasks/" + request)["status"] as? Int, 404)
        XCTAssertEqual(call(restored, "tasks", ["request_id": request, "goal": "Summarize", "conversation": UUID().uuidString])["status"] as? Int, 409)
        XCTAssertEqual(((call(restored, "tasks")["body"] as? ChannelJSON)?["tasks"] as? [ChannelJSON])?.count, 0)
        XCTAssertEqual(call(restored, "tasks/" + request + "/answer", ["text": "late"])["status"] as? Int, 404)
        XCTAssertEqual((call(restored, "tasks/" + request)["body"] as? ChannelJSON)?["status"] as? String, "done")
        XCTAssertEqual(call(restored, "tasks", ["goal": "Different", "request_id": request])["status"] as? Int, 409)

        let cancelled = UUID().uuidString
        let cancelledBody: ChannelJSON = ["goal": "Cancel me", "request_id": cancelled]
        XCTAssertEqual(call(restored, "tasks", cancelledBody)["status"] as? Int, 201)
        XCTAssertEqual(call(restored, "tasks/" + cancelled + "/cancel", [:])["status"] as? Int, 200)
        restored.reset()
        let restoredAgain = DeviceTasks(persistence: defaults, scope: "test-owner")
        XCTAssertEqual(call(restoredAgain, "tasks", cancelledBody)["status"] as? Int, 200)
        XCTAssertEqual((call(restoredAgain, "tasks/" + cancelled)["body"] as? ChannelJSON)?["status"] as? String, "cancelled")
    }
}

extension DeviceLinkTests {
    @MainActor func testOnlyScopedReceiptsSupportReadOnlyRecovery() throws {
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let app = AppStore(directory: root, keychain: Keychain(service: UUID().uuidString))
        let suite = "device-receipt-isolation-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let key = UUID().uuidString
        let request: ChannelJSON = ["goal": "Read a fixture", "request_id": key]
        func query(_ desk: DeviceTasks, _ path: String, _ body: ChannelJSON? = nil) -> Int? {
            var frame: ChannelJSON = ["id": UUID().uuidString, "path": path]
            frame["body"] = body
            return desk.respond(frame, app: app)["status"] as? Int
        }
        let access = DeviceTasks(persistence: defaults, scope: "test-owner|test-desktop")
        XCTAssertEqual(query(access, "tasks", request), 201)
        XCTAssertEqual(query(access, "tasks/" + key + "/cancel", [:]), 200)
        access.reset()
        XCTAssertEqual(query(access, "tasks/" + key), 404)
        for scope in [nil, "test-owner|another-desktop", "another-owner|test-desktop"] as [String?] {
            let other = DeviceTasks(persistence: defaults, scope: scope)
            XCTAssertEqual(query(other, "tasks/" + key), 404)
        }
        let restored = DeviceTasks(persistence: defaults, scope: "test-owner|test-desktop")
        XCTAssertEqual(query(restored, "tasks/" + key), 200)
        XCTAssertEqual(query(restored, "tasks/" + key + "/cancel", [:]), 404)
        var edited = request
        edited["conversation"] = UUID().uuidString
        XCTAssertEqual(query(restored, "tasks", edited), 409)
        edited = request
        edited["attachments"] = [UUID().uuidString]
        XCTAssertEqual(query(restored, "tasks", edited), 409)
        restored.forgetReceipts()
        let forgotten = DeviceTasks(persistence: defaults, scope: "test-owner|test-desktop")
        XCTAssertEqual(query(forgotten, "tasks/" + key), 404)
        defaults.set(try JSONSerialization.data(withJSONObject: [key: ["status": "done", "goal": "Read a fixture"]]),
                     forKey: "wandot.device.taskReceipts.v1")
        let legacy = DeviceTasks(persistence: defaults, scope: "test-owner|test-desktop")
        XCTAssertEqual(query(legacy, "tasks/" + key), 404)
        XCTAssertEqual(query(legacy, "tasks", request), 409)
    }
}
