import Foundation
import UIKit

/// Callback storage belongs to Rust until the callback returns. Discard unrestricted diagnostic text.
private func runnerEvent(_ rawID: UnsafePointer<CChar>?, _ kind: Int32, _ payload: UnsafePointer<CChar>?) {
    guard let rawID, strnlen(rawID, 37) == 36, let id = UUID(uuidString: String(cString: rawID)),
          (1...4).contains(kind) else { return }
    let ticket: String?
    if kind == 1, let payload, strnlen(payload, 345) == 344 { ticket = String(cString: payload) }
    else { ticket = nil }
    let issue: DeveloperIssue?
    if kind == 3, let payload, strnlen(payload, 513) < 513 {
        issue = DeveloperIssue(code: String(cString: payload))
    } else { issue = nil }
    Task { @MainActor in InputSample.active?.receive(id, kind: kind, ticket: ticket, issue: issue) }
}

struct InputEvidence: Encodable {
    let initiated = "manual-input"
    let started = Date()
    let initialPowerOff: Bool
    let wifiAtStart: String
    let devRoute: Bool
    var leftForeground = false
    var backgroundGranted = false
    var ticketMatched = false
    var endPowerOff = false
    var wifiAtReturn = "unknown"
    var problem: DeveloperIssue?
    var status = "preparing"
    var cleanup = "not-started"
    var finished: Date?
}

@MainActor final class InputSample: ObservableObject {
    enum Failure: Error { case denied }
    fileprivate private(set) static var active: InputSample?
    @Published private(set) var running = false
    @Published private(set) var label: String?
    @Published private(set) var description = "未执行"
    @Published private(set) var locked = false
    private var challenge: StandaloneReceipt.Challenge?
    private var report: InputEvidence?
    private var background = UIBackgroundTaskIdentifier.invalid
    private var handle: UInt64 = 0
    private var deadline: Task<Void, Never>?
    private var returned = false
    private var stopping = false
    private var started: ContinuousClock.Instant?
    private var authorization: UUID?
    private var reason: String?

    func start(selected: PairSource) {
        guard !running, !locked, Self.active == nil, CoreDeviceProbe.active == nil,
              UIApplication.shared.applicationState == .active, UIApplication.shared.isProtectedDataAvailable,
              UIDevice.current.batteryState == .unplugged else { description = "请先拔线并保持解锁"; return }
        let route = LocalRoute.interfaces()
        report = InputEvidence(initialPowerOff: true, wifiAtStart: route.wifi, devRoute: route.developerVPN)
        running = true
        returned = false
        stopping = false
        reason = nil
        started = .now
        description = "正在准备固定测试"
        do {
            let key = try StandaloneReceipt.Challenge()
            let id = key.id
            authorization = id
            challenge = key
            label = StandaloneReceipt.label(id)
            let config = try JSONSerialization.data(withJSONObject: [
                "runId": id.uuidString.lowercased(), "runnerBundleId": StandaloneReceipt.runner,
                "targetBundleId": StandaloneReceipt.host, "publicKeyBase64": key.publicKey,
                "host": route.developerVPN ? Trial.developerPeer : "127.0.0.1", "port": Int(PairSession.shared.portForTrial(vpn: route.developerVPN)),
                "allowDDIMount": false
            ] as [String: Any])
            try ReadSample.withPairing(selected) { bytes in
                guard !route.developerVPN || LocalRoute.interfaces().developerVPN else { throw Failure.denied }
                Self.active = self
                handle = config.withUnsafeBytes { metadata in
                    bytes.withUnsafeBytes { pairing in
                        dsh_phone_xctest_start_bytes(metadata.bindMemory(to: UInt8.self).baseAddress, metadata.count,
                            pairing.bindMemory(to: UInt8.self).baseAddress, pairing.count, runnerEvent)
                    }
                }
            }
            guard handle != 0 else { throw Failure.denied }
            report?.status = "running"
            report?.cleanup = "pending"
            description = "正在连接本机执行器"
            background = UIApplication.shared.beginBackgroundTask(withName: "Complete fixed PC11 input test") { [weak self] in
                guard let self, self.authorization == id else { return }
                self.stop("expired")
                self.releaseBackground()
            }
            report?.backgroundGranted = background != .invalid
            guard background != .invalid else { stop("no-background"); return }
            persist()
            deadline = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(90)) } catch { return }
                if self?.authorization == id { self?.stop("timeout") }
            }
        } catch {
            if error is CocoaError || error is ReadSample.Failure { report?.problem = .record }
            else { report?.problem = .unknown }
            finish("not-ready", cleanup: "not-started")
        }
    }

    func leaving() {
        guard running, !stopping else { return }
        guard report?.leftForeground == false else { stop("interrupted"); return }
        report?.leftForeground = true
        persist()
    }

    func foreground() {
        guard running else { return }
        if UIDevice.current.batteryState != .unplugged { stop("power-changed"); return }
        if report?.leftForeground == true { returned = true }
    }

    fileprivate func receive(_ id: UUID, kind: Int32, ticket: String?, issue: DeveloperIssue?) {
        guard authorization == id, running, handle != 0 else { return }
        switch kind {
        case 1:
            guard !stopping, reason == nil else { return }
            guard let ticket, let challenge, let started, started.duration(to: .now) < .seconds(90),
                  returned, UIApplication.shared.applicationState == .active,
                  UIApplication.shared.isProtectedDataAvailable, UIDevice.current.batteryState == .unplugged,
                  challenge.accepts(ticket) else { stop("unconfirmed"); return }
            report?.ticketMatched = true
            stop("verified")
        case 2: finish(reason ?? "unconfirmed", cleanup: "confirmed")
        case 3:
            report?.problem = issue
            finish("not-ready", cleanup: "confirmed")
        case 4: finish("unconfirmed", cleanup: "unconfirmed")
        default: break
        }
    }

    func stop(_ outcome: String) {
        guard running, let id = authorization else { return }
        if stopping {
            if outcome != "verified" { reason = outcome }
            return
        }
        reason = outcome
        stopping = true
        description = "正在关闭本机执行器"
        report?.status = "stopping"
        persist()
        challenge = nil
        label = nil
        deadline?.cancel()
        dsh_phone_xctest_stop(handle)
        deadline = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(45)) } catch { return }
            if self?.authorization == id { self?.finish("unconfirmed", cleanup: "unconfirmed") }
        }
    }

    private func releaseBackground() {
        if background != .invalid {
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
    }

    private func finish(_ outcome: String, cleanup: String) {
        deadline?.cancel()
        deadline = nil
        report?.cleanup = cleanup
        report?.finished = .now
        report?.endPowerOff = UIDevice.current.batteryState == .unplugged
        report?.wifiAtReturn = LocalRoute.interfaces().wifi
        if outcome == "verified", report?.endPowerOff == true, report?.ticketMatched == true, cleanup == "confirmed" {
            report?.status = "verified"
            description = "测试页点击、滚动、中文回读通过"
        } else {
            report?.status = outcome == "verified" ? "unconfirmed" : outcome
            description = report?.problem?.hint ?? "未通过，已停止。请勿重复动作。"
        }
        if cleanup == "unconfirmed" {
            report?.problem = .cleanup
            locked = true
            description = "清理未确认，暂停全部验证"
        }
        persist()
        releaseBackground()
        authorization = nil
        challenge = nil
        label = nil
        handle = 0
        running = false
        if Self.active === self { Self.active = nil }
    }

    private func persist() {
        guard let report else { return }
        do {
            try JSONEncoder().encode(report).write(to: URL.documentsDirectory.appending(path: "input-v2.json"),
                options: [.atomic, .completeFileProtection])
        } catch { description = "未能保存操作报告" }
    }
}
