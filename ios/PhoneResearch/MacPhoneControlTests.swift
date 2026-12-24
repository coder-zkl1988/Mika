#if MIKA_MAC_ASSISTED && DEBUG && os(iOS) && !targetEnvironment(simulator)
import Foundation
import XCTest
import UIKit

/// One authorized USB session. File exchange stays in this runner's private tmp container.
/// No network listener, executable requests, credentials, raw images or screen coordinates.
@MainActor final class MacPhoneControlTests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        // The default XCTest interruption handler can approve an unrelated system permission.
        addUIInterruptionMonitor(withDescription: "Leave system dialogs to the device owner") { _ in true }
    }

    private enum Target: String, Codable {
        case board, calculator, safari, notes, xiaohongshu, douyin
        var bundle: String {
            switch self {
            case .board: "com.hiyoung.harness.ios.pc11board"
            case .calculator: "com.apple.calculator"
            case .safari: "com.apple.mobilesafari"
            case .notes: "com.apple.mobilenotes"
            case .xiaohongshu: "com.xingin.discover"
            case .douyin: "com.ss.iphone.ugc.Aweme"
            }
        }
    }
    private struct Command: Decodable {
        let run: UUID
        let sequence: Int
        let op: String
        let target: Target?
        let frame: UUID?
        let element: String?
        let text: String?
        let expires: Double
    }
    private struct Item: Codable, Equatable {
        let id: String
        let role: String
        let label: String
        let enabled: Bool
        let operations: [String]
    }
    private struct Page: Equatable {
        let items: [Item]
        let bounds: [CGRect]
        let orientation: Int
    }
    private struct Reply: Encodable {
        let sequence: Int
        let status: String
        var target: Target?
        var frame: UUID?
        var items: [Item]?
        var changed: Bool?
        var textMatched: Bool?
        var mayHaveActed = false
    }
    private enum Blocked: String, Error { case targetChanged, privateScreen, stale, invalid, unavailable, timeout, uncertain }
    private let nonce = String(Int.random(in: 200000...899999))
    private var target: Target?
    private var application: XCUIApplication?
    private var last: (id: UUID, page: Page, time: ContinuousClock.Instant)?
    private var acted = false
    private var lifetime = ContinuousClock.now
    private var typed = false
    private let turnLimit: Duration = .seconds(45)

    func testUSBSession() throws {
        let env = ProcessInfo.processInfo.environment
        guard let id = env["MIKA_MAC_USB_RUN"].flatMap(UUID.init(uuidString:)),
              Bundle.main.bundleIdentifier == "com.hiyoung.harness.ios.research.macusb.xctrunner" else {
            throw XCTSkip("Start a Mac-assisted USB session from a trusted desktop.")
        }
        continueAfterFailure = false
        lifetime = .now.advanced(by: .seconds(300))
        let temp = FileManager.default.temporaryDirectory
        let stem = "mika-usb-" + id.uuidString.lowercased() + "-"
        var files: [URL] = []
        defer {
            last = nil
            if target == .board, application?.state == .runningForeground { application?.terminate() }
            for file in files { try? FileManager.default.removeItem(at: file) }
        }
        func reply(_ result: Reply) throws {
            let file = temp.appending(path: stem + String(result.sequence) + ".out")
            let data = try JSONEncoder().encode(result)
            guard data.count <= 24576 else { throw Blocked.unavailable }
            try data.write(to: file, options: [.atomic, .completeFileProtection])
            files.append(file)
        }
        try reply(Reply(sequence: 0, status: "ready"))
        for sequence in 1...36 {
            let path = temp.appending(path: stem + String(sequence) + ".in")
            let idle = ContinuousClock.now.advanced(by: .seconds(90))
            var next: Command?
            while .now < idle && .now < lifetime {
                if FileManager.default.fileExists(atPath: path.path) {
                    guard let size = try path.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                          size <= 4096 else { return }
                    if let bytes = try? Data(contentsOf: path), bytes.count == size,
                       let request = try? JSONDecoder().decode(Command.self, from: bytes) {
                        // devicectl can still be finalizing the copied file. Clean it only after
                        // the next numbered request has arrived, never during this transfer.
                        for file in files { try? FileManager.default.removeItem(at: file) }
                        files = [path]
                        next = request
                        break
                    }
                }
                RunLoop.current.run(until: .init(timeIntervalSinceNow: 0.06))
            }
            guard let cmd = next, cmd.run == id, cmd.sequence == sequence else { return }
            if cmd.op == "stop" { return }
            acted = false
            do {
                try deadline(cmd)
                let response = try perform(cmd)
                try reply(response)
            } catch {
                let reason = (error as? Blocked) ?? .unavailable
                let status = acted ? "uncertain" : reason.rawValue
                try reply(Reply(sequence: sequence, status: status, mayHaveActed: acted))
                // Leave the result available until the host acknowledges it. Never re-dispatch.
                let ack = temp.appending(path: stem + String(sequence + 1) + ".in")
                let until = ContinuousClock.now.advanced(by: .seconds(7))
                while .now < until && !FileManager.default.fileExists(atPath: ack.path) {
                    RunLoop.current.run(until: .init(timeIntervalSinceNow: 0.1))
                }
                try? FileManager.default.removeItem(at: ack)
                return
            }
        }
    }

    private func deadline(_ cmd: Command) throws {
        let remaining = cmd.expires - Date().timeIntervalSince1970
        guard remaining > 0, remaining <= 32, ContinuousClock.now < lifetime,
              UIApplication.shared.isProtectedDataAvailable else { throw Blocked.timeout }
    }

    private func bind(_ requested: Target, command: Command) throws {
        guard target == nil else { throw Blocked.invalid }
        let app = XCUIApplication(bundleIdentifier: requested.bundle)
        target = requested
        application = app
        switch requested {
        case .board:
            app.launchEnvironment = ["MIKA_QA_NONCE": nonce]
            try deadline(command)
            acted = true
            app.launch()
        case .calculator:
            try deadline(command)
            acted = true
            app.activate()
        case .safari, .notes, .xiaohongshu, .douyin:
            // Owner opens the exact page. Never launch, type, tap or navigate in these apps.
            guard app.state == .runningForeground else { throw Blocked.targetChanged }
        }
        guard app.wait(for: .runningForeground, timeout: 6) else { throw Blocked.targetChanged }
        if requested == .board && !app.staticTexts["MIKA  " + nonce].firstMatch.waitForExistence(timeout: 4) {
            throw Blocked.targetChanged
        }
    }

    private func requireActive(_ app: XCUIApplication, _ current: Target) throws {
        guard app.state == .runningForeground, UIApplication.shared.isProtectedDataAvailable,
              ContinuousClock.now < lifetime else { throw Blocked.targetChanged }
        guard !app.alerts.firstMatch.exists, !app.secureTextFields.firstMatch.exists,
              !XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.firstMatch.exists
        else { throw Blocked.privateScreen }
        if current == .board && !app.staticTexts["MIKA  " + nonce].firstMatch.exists { throw Blocked.targetChanged }
    }

    private func observe(_ app: XCUIApplication, _ current: Target) throws -> Page {
        try requireActive(app, current)
        let root = try app.snapshot()
        var items: [Item] = []
        var bounds: [CGRect] = []
        var examined = 0
        var budget = 6400
        func append(_ role: String, _ label: String, _ node: XCUIElementSnapshot, _ actions: [String] = []) {
            let short = String(label.prefix(120))
            guard !short.isEmpty, short.utf8.count <= budget, items.count < 42 else { return }
            budget -= short.utf8.count
            items.append(Item(id: "e" + String(items.count + 1), role: role, label: short,
                              enabled: node.isEnabled, operations: node.isEnabled ? actions : []))
            bounds.append(node.frame.integral)
        }
        func walk(_ node: XCUIElementSnapshot, depth: Int) throws {
            examined += 1
            guard depth <= 45, examined <= 1800 else { throw Blocked.unavailable }
            let role = node.elementType
            if role == .secureTextField || role == .alert || role == .sheet { throw Blocked.privateScreen }
            if role == .keyboard || role == .statusBar { return }
            let label = node.label.trimmingCharacters(in: .whitespacesAndNewlines)
            let visible = !node.frame.isEmpty && root.frame.intersects(node.frame) && root.frame.contains(CGPoint(x: node.frame.midX, y: node.frame.midY))
            if visible {
                if current != .board && ["验证码", "密码", "支付", "付款", "转账", "verification code", "password", "passcode", "payment"].contains(where: { label.localizedCaseInsensitiveContains($0) }) {
                    throw Blocked.privateScreen
                }
                switch role {
                case .staticText:
                    if current == .board {
                        if label.hasPrefix("TAP ") || label.hasPrefix("Row ") { append("text", label, node) }
                    } else if current != .calculator { append("text", label, node) }
                case .button:
                    if current == .board {
                        if label == "Test tap" { append("button", label, node, ["tap"]) }
                    } else { append("button", label, node) }
                case .textField:
                    if current == .board { append("field", "Test input", node, typed ? [] : ["tap", "type"]) }
                case .scrollView:
                    if current == .board { append("list", "Test list", node, ["scroll"]) }
                case .link:
                    if current != .board { append("link", label, node) }
                case .webView, .other:
                    // WebKit can use an accessibility group for a visible heading.
                    if current == .safari, !label.isEmpty, label.count <= 120,
                       !items.contains(where: { $0.label == label }) { append("text", label, node) }
                default: break
                }
            }
            for child in node.children { try walk(child, depth: depth + 1) }
        }
        try walk(root, depth: 0)
        guard !items.isEmpty, app.state == .runningForeground else { throw Blocked.unavailable }
        if current == .board {
            guard let state = items.first(where: { $0.role == "text" && $0.label.hasPrefix("TAP ") })?.label else {
                throw Blocked.targetChanged
            }
            items = items.map { item in
                let actions: [String]
                switch item.role {
                case "button": actions = state.hasPrefix("TAP 0 ") ? ["tap"] : []
                case "list": actions = state.hasPrefix("TAP 1 ") && !state.hasSuffix("EDIT") && !typed ? ["scroll"] : []
                case "field":
                    if typed || !state.hasPrefix("TAP 1   LIST 1 ") { actions = [] }
                    else { actions = state.hasSuffix("EDIT") ? ["type"] : ["tap"] }
                default: return item
                }
                let permitted = actions.filter { item.operations.contains($0) }
                return Item(id: item.id, role: item.role, label: item.label, enabled: !permitted.isEmpty, operations: permitted)
            }
        }
        return Page(items: items, bounds: bounds, orientation: XCUIDevice.shared.orientation.rawValue)
    }

    // Read only the fixture's explicit state while UIKit settles. Never repeat the gesture.
    private func waitForBoard(_ app: XCUIApplication, _ cmd: Command, state: String) throws {
        try deadline(cmd)
        let timeout = min(3, cmd.expires - Date().timeIntervalSince1970)
        guard timeout > 0, app.staticTexts[state].firstMatch.waitForExistence(timeout: timeout) else {
            throw Blocked.uncertain
        }
        try deadline(cmd)
        try requireActive(app, .board)
    }

    private func perform(_ cmd: Command) throws -> Reply {
        if cmd.op == "start", let requested = cmd.target { try bind(requested, command: cmd) }
        guard let target, let app = application else { throw Blocked.invalid }
        var matched: Bool?
        if cmd.op != "read" && cmd.op != "start" {
            guard target == .board, let previous = last, previous.id == cmd.frame,
                  previous.time.duration(to: .now) < turnLimit,
                  let index = previous.page.items.firstIndex(where: { $0.id == cmd.element }),
                  previous.page.items[index].operations.contains(cmd.op) else { throw Blocked.stale }
            last = nil
            let item = previous.page.items[index]
            let fresh = try observe(app, target)
            guard previous.page == fresh else { throw Blocked.stale }
            let control: XCUIElement
            switch item.role {
            case "button": control = app.buttons["Test tap"].firstMatch
            case "field": control = app.textFields["Test input"].firstMatch
            case "list": control = app.scrollViews.firstMatch
            default: throw Blocked.invalid
            }
            guard control.isHittable && control.isEnabled else { throw Blocked.stale }
            try deadline(cmd)
            try requireActive(app, target)
            switch cmd.op {
            case "tap":
                if item.role == "button" && !fresh.items.contains(where: { $0.label.hasPrefix("TAP 0 ") }) { throw Blocked.stale }
                acted = true
                control.tap()
                try waitForBoard(app, cmd, state: item.role == "button" ? "TAP 1   LIST 0   IDLE" : "TAP 1   LIST 1   EDIT")
            case "scroll":
                guard let direction = cmd.text, direction == "up" || direction == "down" else { throw Blocked.invalid }
                acted = true
                if direction == "up" { control.swipeUp() } else { control.swipeDown() }
                if direction == "up" { try waitForBoard(app, cmd, state: "TAP 1   LIST 1   IDLE") }
            case "type":
                guard !typed, let text = cmd.text, !text.isEmpty, text.utf8.count <= 160,
                      text.rangeOfCharacter(from: .controlCharacters) == nil,
                      fresh.items.contains(where: { $0.label.hasSuffix("   EDIT") }) else { throw Blocked.invalid }
                acted = true
                control.typeText(text)
                if text == "你好" { try waitForBoard(app, cmd, state: "TAP 1   LIST 1   MATCH") }
                matched = app.textFields.firstMatch.value as? String == text
                guard matched == true else { throw Blocked.uncertain }
                typed = true
            default: throw Blocked.invalid
            }
            let page = try observe(app, target)
            let changed = page != fresh
            guard changed || matched == true else { throw Blocked.uncertain }
            return capture(page, command: cmd, changed: changed, matched: matched)
        }
        return capture(try observe(app, target), command: cmd, changed: nil, matched: nil)
    }

    private func capture(_ page: Page, command: Command, changed: Bool?, matched: Bool?) -> Reply {
        let id = UUID()
        last = (id, page, .now)
        return Reply(sequence: command.sequence, status: "observed", target: target, frame: id,
                     items: page.items, changed: changed, textMatched: matched, mayHaveActed: acted)
    }
}
#endif
