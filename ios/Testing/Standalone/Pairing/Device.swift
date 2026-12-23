import Foundation
import Security
import SwiftUI
import UIKit

enum PairSource { case local, file(URL) }

/// Only this QA bundle's device-local, non-synchronizing keychain item. No account lookup.
private enum LocalRecord {
    static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: Trial.hostID + ".remote-pairing",
         kSecAttrAccount as String: "single-device-v1", kSecAttrSynchronizable as String: false]
    }
    static func present() throws -> Bool {
        let status = SecItemCopyMatching(query as CFDictionary, nil)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw PairEnvelope.Failure.invalid }
        return status == errSecSuccess
    }
    static func save(_ data: Data) throws {
        var entry = query
        entry[kSecValueData as String] = data
        entry[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        guard SecItemAdd(entry as CFDictionary, nil) == errSecSuccess else { throw PairEnvelope.Failure.invalid }
    }
    static func read() throws -> Data {
        var request = query
        request[kSecReturnData as String] = true
        var output: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &output) == errSecSuccess,
              let value = output as? Data, (1...65536).contains(value.count) else { throw PairEnvelope.Failure.invalid }
        return value
    }
    static func remove() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw PairEnvelope.Failure.invalid }
    }
}

private struct PairReport: Encodable {
    let id: UUID
    let started: Date
    let mode: String
    var stage = "waiting"
    var received = false
    var remembered = false
    var portSource = "not-requested"
    var defaultPort = false
    var finished: Date?
    var wifiAtReturn = "unknown"
    var tunnelReached = false
    var verified = false
    var lockdownReady = false
    var ddiMounted = false
    var appsConfirmed = false
    var cleanup = "not-started"
    var issue: DeveloperIssue?
    var powerOff = false
    var wifiPath = "unknown"
    var route = "loopback"
}

@MainActor final class PairSession: ObservableObject {
    static let shared = PairSession()
    @Published private(set) var message = "尚未接收配对记录"
    @Published private(set) var busy = false
    @Published private(set) var present = false
    @Published private(set) var remembered = false
    @Published private(set) var verified = false
    @Published private(set) var needsReview = false
    private var record: Data?
    private var expiry: ContinuousClock.Instant?
    private var expireTask: Task<Void, Never>?
    private var report: PairReport?
    private var confirmedPort: (port: UInt16, vpn: Bool, until: ContinuousClock.Instant)?
    func portForTrial(vpn: Bool) -> UInt16 {
        guard let confirmedPort, .now < confirmedPort.until, confirmedPort.vpn == vpn else { return 49152 }
        return confirmedPort.port
    }
    private var job: Task<Void, Never>?
    private let offerURL = URL.documentsDirectory.appending(path: "rp-offer.json")
    private let resultURL = URL.documentsDirectory.appending(path: "rp-status.json")

    private init() {
        remembered = (try? LocalRecord.present()) == true
        present = remembered
        if remembered { message = "已在本机保存，待验证" }
    }

    private func persist() {
        report?.remembered = remembered
        guard let report else { return }
        do {
            try JSONEncoder().encode(report).write(to: resultURL, options: [.atomic, .completeFileProtection])
        } catch { message = "无法保存本次诊断" }
    }

    private func wipeTemporary() {
        expireTask?.cancel()
        expireTask = nil
        if let size = record?.count { record?.resetBytes(in: 0..<size) }
        record = nil
        expiry = nil
        present = remembered
    }

    private func keepInMemory(_ value: Data) {
        wipeTemporary()
        record = value.withUnsafeBytes { Data($0) }
        expiry = .now.advanced(by: .seconds(1800))
        present = true
        expireTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(1800)) } catch { return }
            self?.clearSession()
        }
    }

    func clearSession() {
        job?.cancel()
        wipeTemporary()
        verified = false
        confirmedPort = nil
        message = remembered ? "记录仍在本机，需重新验证" : "临时记录已清除"
    }

    func remember() {
        guard !busy, !remembered, !needsReview, let record, let expiry, .now < expiry,
              UIApplication.shared.applicationState == .active, UIApplication.shared.isProtectedDataAvailable else { return }
        do {
            try LocalRecord.save(record)
            remembered = true
            wipeTemporary()
            message = "已存入本机钥匙串，不同步"
            persist()
        } catch { message = "未能保存，未覆盖旧记录" }
    }

    func forget() {
        guard !busy else { return }
        do {
            try LocalRecord.remove()
            remembered = false
            clearSession()
            report = nil
            try? FileManager.default.removeItem(at: resultURL)
            message = "本应用中的记录已清除"
        } catch { message = "请解锁后再次清除" }
    }

    func withRecord(_ body: (inout Data) throws -> Void) throws {
        guard !needsReview, UIApplication.shared.applicationState == .active,
              UIApplication.shared.isProtectedDataAvailable else { throw PairEnvelope.Failure.invalid }
        var bytes: Data
        if let record, let expiry, .now < expiry {
            bytes = record.withUnsafeBytes { Data($0) }
        } else if remembered { bytes = try LocalRecord.read() }
        else { throw PairEnvelope.Failure.invalid }
        defer { bytes.resetBytes(in: bytes.startIndex..<bytes.endIndex) }
        try body(&bytes)
    }

    /// Only a foreground QA launch can receive a USB delivery. It does not install a listener.
    func prepare(checkOnly: Bool, id: UUID, wifi: @escaping @MainActor () -> String) {
        guard !busy, !needsReview, CoreDeviceProbe.active == nil else { return }
        report = PairReport(id: id, started: .now, mode: checkOnly ? "transfer" : "pair")
        guard !present, (try? LocalRecord.present()) == false else {
            report?.stage = "existing"
            message = "已有配对记录或钥匙串不可读，不请求新配对"
            persist()
            return
        }
        busy = true
        verified = false
        message = checkOnly ? "正在测试加密传递" : "等待本机 USB 配对，请留意系统提示"
        persist()
        job = Task { @MainActor in
            let inbox = FileManager.default.temporaryDirectory.appending(path: "rp-\(id.uuidString).bin")
            defer {
                try? FileManager.default.removeItem(at: offerURL)
                try? FileManager.default.removeItem(at: inbox)
                busy = false
                job = nil
                persist()
            }
            do {
                let receiver = try PairEnvelope.Receiver(checkOnly: checkOnly, id: id)
                try JSONEncoder().encode(receiver.offer).write(to: offerURL, options: [.atomic, .completeFileProtection])
                let deadline = ContinuousClock.now.advanced(by: .seconds(280))
                while ContinuousClock.now < deadline {
                    try Task.checkCancellation()
                    if UIApplication.shared.applicationState == .active, UIApplication.shared.isProtectedDataAvailable,
                       let info = try? inbox.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                       info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize,
                       (1...66048).contains(size), let box = try? Data(contentsOf: inbox), box.count == size {
                        try await Task.sleep(for: .milliseconds(180))
                        guard (try? Data(contentsOf: inbox)) == box else { continue }
                        var value = try receiver.open(box)
                        defer { value.resetBytes(in: value.startIndex..<value.endIndex) }
                        try? FileManager.default.removeItem(at: inbox)
                        if checkOnly {
                            guard value == PairEnvelope.sample else { throw PairEnvelope.Failure.invalid }
                            report?.stage = "transfer-ok"
                            message = "加密传递测试通过，未创建配对"
                            return
                        }
                        guard value != PairEnvelope.sample else { throw PairEnvelope.Failure.invalid }
                        keepInMemory(value)
                        report?.received = true
                        await runCheck(wifi: wifi)
                        return
                    }
                    try await Task.sleep(for: .milliseconds(300))
                }
                report?.stage = "timeout"
                message = "等待传递超时，未重试"
            } catch {
                report?.stage = Task.isCancelled ? "cancelled" : "transfer-failed"
                message = "传递未完成，未重试"
            }
        }
    }

    func check(id: UUID = UUID(), wifi: @escaping @MainActor () -> String) {
        guard !busy, !needsReview, CoreDeviceProbe.active == nil else { return }
        report = PairReport(id: id, started: .now, mode: "recheck")
        guard present else {
            report?.stage = "not-ready"
            report?.issue = .record
            report?.finished = .now
            message = "当前没有可用的本机配对记录"
            persist()
            return
        }
        busy = true
        job = Task { @MainActor in
            await runCheck(wifi: wifi)
            busy = false
            job = nil
        }
    }

    func cancel() { job?.cancel() }

    private func runCheck(wifi: @escaping @MainActor () -> String) async {
        let vpn = LocalRoute.interfaces().developerVPN
        let deadline = ContinuousClock.now.advanced(by: .seconds(105))
        let probe = CoreDeviceProbe {
            UIApplication.shared.applicationState == .active && UIApplication.shared.isProtectedDataAvailable && .now < deadline
        }
        verified = false
        report?.route = vpn ? "local-vpn" : "loopback"
        report?.powerOff = UIDevice.current.batteryState == .unplugged
        report?.wifiPath = wifi()
        report?.stage = "discovering"
        report?.cleanup = "pending"
        message = "正在核对本机公布的配对端口"
        persist()
        var issue: DeveloperIssue?
        var selectedPort: UInt16?
        do {
            let local = try await PairDiscovery.localPort()
            try Task.checkCancellation()
            guard UIApplication.shared.applicationState == .active,
                  vpn == LocalRoute.interfaces().developerVPN else { throw PairEnvelope.Failure.invalid }
            let prior = portForTrial(vpn: vpn)
            let usePrior = local.source != "bonjour" && prior != 49152
            let port = usePrior ? prior : local.port
            selectedPort = port
            report?.stage = "verifying"
            report?.portSource = usePrior ? "recently-verified" : local.source
            report?.defaultPort = port == 49152
            message = "正在核对配对授权与开发者服务"
            persist()
            try withRecord { bytes in
                report?.received = true
                try probe.start(pairing: &bytes, host: vpn ? Trial.developerPeer : "127.0.0.1", port: port)
            }
            let found = try await probe.hasInstalledApps([Trial.hostID, Trial.boardID])
            report?.appsConfirmed = found
            if !found { issue = .runner }
        } catch {
            if let code = probe.failureCode { issue = DeveloperIssue(code: code) }
            else if (error as? CoreDeviceProbe.Failure) == .rejected(1) { issue = .pairing }
            else { issue = .unknown }
        }
        do {
            try await probe.stop()
            report?.cleanup = "confirmed"
        } catch {
            report?.cleanup = "unconfirmed"
            issue = .cleanup
            needsReview = true
        }
        report?.tunnelReached = probe.tunnelReached
        report?.verified = probe.pairingVerified
        report?.lockdownReady = probe.lockdownReady
        report?.ddiMounted = probe.ddiMounted
        let remainedOff = report?.powerOff == true && UIDevice.current.batteryState == .unplugged
        report?.powerOff = remainedOff
        report?.finished = Date()
        report?.wifiAtReturn = wifi()
        if Task.isCancelled { issue = issue ?? .unknown }
        if !probe.pairingVerified { issue = issue ?? .pairing }
        if !probe.lockdownReady || !probe.ddiMounted { issue = issue ?? .service }
        report?.issue = issue
        verified = issue == nil && report?.appsConfirmed == true
        report?.stage = verified ? "ready" : (Task.isCancelled ? "cancelled" : "not-ready")
        if verified, let selectedPort {
            confirmedPort = (selectedPort, vpn, .now.advanced(by: .seconds(1800)))
            message = "本机配对及开发者服务验证通过"
        } else if issue == .pairing && !vpn {
            confirmedPort = nil
            message = "本机回环未通过认证，请核对本机服务和开发者 VPN"
        } else { message = (probe.pairingVerified ? "配对已认证。" : "") + (issue ?? .unknown).hint }
        persist()
    }
}
