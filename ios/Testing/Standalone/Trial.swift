import Foundation

/// Two signed fixtures and a single bounded, synthetic operation. URLs never carry credentials.
enum Trial {
    static let hostID = "com.hiyoung.harness.ios.pc11start"
    static let boardID = "com.hiyoung.harness.ios.pc11board"
    static let hostScheme = "wandot-pc11-start"
    static let boardScheme = "wandot-pc11-board"
    static let ttl: Duration = .seconds(45)

    // LocalDevVPN's default tunnel interface and its destination are different /32 addresses.
    static let developerPeer = "10.7.0.1"
    static func localTunnel(name: String, ipv4: UInt32) -> Bool {
        let suffix = name.dropFirst(4)
        return ipv4 == 0x0A070101 && name.hasPrefix("utun") && !suffix.isEmpty &&
            suffix.utf8.allSatisfy { (48...57).contains($0) }
    }

    struct Request: Equatable {
        let id: UUID
        let rows: Int
        let readScreen: Bool
        init(id: UUID = UUID(), rows: Int = Int.random(in: 12...39), readScreen: Bool = false) {
            self.id = id
            self.rows = rows
            self.readScreen = readScreen
        }
        var url: URL {
            let action = readScreen ? "display" : "sum"
            return URL(string: "\(boardScheme)://\(action)/\(id.uuidString)/\(rows)")!
        }
        var expected: Int { rows * (rows + 1) / 2 }
        var code: String { String(100000 + UInt32(id.uuidString.prefix(8), radix: 16)! % 900000) }
    }

    enum Power: String, Codable, Sendable { case battery, charging, full, unknown }

    struct Supply: Equatable, Codable {
        let onOpen: Power
        let active: Power
        let beforeReply: Power
        let interrupted: Bool

        // The URL callback can arrive before this app resumes. Record that observation for
        // diagnostics, then require battery throughout the active computation and return.
        var onBattery: Bool { active == .battery && beforeReply == .battery && !interrupted }
    }

    struct Receipt: Equatable {
        let id: UUID
        let sum: Int
        let supply: Supply
        let marker: Int
        init(id: UUID, sum: Int, supply: Supply, marker: Int = 0) {
            self.id = id
            self.sum = sum
            self.supply = supply
            self.marker = marker
        }
        var url: URL {
            let status = "\(supply.onOpen.rawValue)/\(supply.active.rawValue)/\(supply.beforeReply.rawValue)"
            return URL(string: "\(hostScheme)://result/\(id.uuidString)/\(sum)/\(marker)/\(status)/\(supply.interrupted ? 1 : 0)")!
        }
    }

    static func request(_ url: URL, from source: String?) -> Request? {
        guard source == hostID, url.pathComponents.count == 3,
              let id = UUID(uuidString: url.pathComponents[1]),
              let rows = Int(url.pathComponents[2]), (12...39).contains(rows) else { return nil }
        let candidate = Request(id: id, rows: rows, readScreen: url.host == "display")
        return url.absoluteString == candidate.url.absoluteString ? candidate : nil
    }

    static func receipt(_ url: URL, from source: String?, matching request: Request, age: Duration) -> Receipt? {
        let path = url.pathComponents
        guard source == boardID, age >= .zero, age < ttl, path.count == 8,
              let marker = Int(path[3]),
              request.readScreen ? (100000...999999).contains(marker) : marker == 0,
              let onOpen = Power(rawValue: path[4]), let active = Power(rawValue: path[5]),
              let beforeReply = Power(rawValue: path[6]), path[7] == "0" || path[7] == "1" else { return nil }
        let supply = Supply(onOpen: onOpen, active: active, beforeReply: beforeReply, interrupted: path[7] == "1")
        let candidate = Receipt(id: request.id, sum: request.expected, supply: supply, marker: marker)
        return url.absoluteString == candidate.url.absoluteString ? candidate : nil
    }
}

struct RunEvidence: Codable {
    let id: UUID
    let initiated: String
    let started: Date
    let initialPowerOff: Bool
    let devRoute: Bool
    let bridgePresent: Bool
    let rows: Int
    var leftForeground = false
    var returned = false
    var boardSupply: Trial.Supply?
    var boardPowerOff = false
    var endPowerOff = false
    var output: Int?
    var elapsed: Double?
    var finished: Date?
    var status = "pending"
    var backgroundGranted = false
    var backgroundSample: Double?
    var problem: DeveloperIssue?
    var screen = "not-requested"
    var cleanup = "not-started"
    var wifiPathAtStart: String?
    var wifiPathAtReturn: String?
    var wifiAtStart = "unknown"
    var wifiAtReturn = "unknown"
    var code: String { Trial.Request(id: id, rows: rows).code }
    var roundTrip: Bool {
        guard let elapsed, elapsed > 0, elapsed < 45, (12...39).contains(rows) else { return false }
        return leftForeground && returned && status == "verified" && output == rows * (rows + 1) / 2
    }
    var independent: Bool {
        (initiated == "manual" || initiated == "manual-screen") && initialPowerOff && boardPowerOff && endPowerOff && roundTrip
    }
    var readConfirmed: Bool {
        guard let sample = backgroundSample, let elapsed, sample > 0, sample < elapsed else { return false }
        return initiated == "manual-screen" && independent && screen == "matched" && cleanup == "confirmed" &&
            bridgePresent && backgroundGranted
    }
}

/// Only allowlisted diagnoses can leave the native boundary. No raw service strings in reports or UI.
enum DeveloperIssue: String, Codable, Sendable {
    case record, pairing, tunnel, ddi, runner, session, receipt, service, cleanup, unknown

    init(code: String?) {
        switch code?.split(separator: ":", maxSplits: 1).first {
        case "ERR_PHONE_PAIRING_REQUIRED": self = .pairing
        case "ERR_PHONE_TUNNEL": self = .tunnel
        case "ERR_PHONE_DDI_REQUIRED": self = .ddi
        case "ERR_PHONE_RUNNER_NOT_INSTALLED": self = .runner
        case "ERR_PHONE_XCTEST_SESSION": self = .session
        case "ERR_PHONE_RUNNER_PROTOCOL": self = .receipt
        case "ERR_PHONE_CORE_SERVICE_UNAVAILABLE": self = .service
        case "ERR_PHONE_STOP_UNCONFIRMED": self = .cleanup
        default: self = .unknown
        }
    }

    var hint: String {
        switch self {
        case .record: "未能读取本地配对文件"
        case .pairing: "请核对本机的 Remote Pairing 授权"
        case .tunnel: "本机开发者隧道未接通"
        case .ddi: "设备开发者服务或镜像未就绪"
        case .runner: "请核对已签名的测试执行器和目标应用"
        case .session: "测试会话断开，请先核对手机上的操作结果"
        case .receipt: "执行器回执未通过核对"
        case .service: "当前设备无法提供所需的读屏服务"
        case .cleanup: "连接清理未确认，请退出测试应用"
        case .unknown: "连接未就绪，未确认操作结果"
        }
    }
}
