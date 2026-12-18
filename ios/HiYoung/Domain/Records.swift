import Foundation
import CryptoKit
import UniformTypeIdentifiers

enum HiError: LocalizedError, Equatable {
    case invalidServer, invalidResponse, serviceDisabled, refused, expired, network, missingModel
    case unsupported, fileTooLarge, corruptFile, missingFile, limit, interrupted, keychain, noReply
    case server(Int), detail(String)

    var errorDescription: String? {
        switch self {
        case .invalidServer: "请输入有效的 HTTPS 企业服务地址。"
        case .invalidResponse: "服务返回的数据与 iYoung 不兼容。"
        case .serviceDisabled: "此服务尚未开启企业登录。"
        case .refused: "未取得授权，请确认账号权限。"
        case .expired: "登录已过期，请重新登录。"
        case .network: "暂时无法连接服务，请检查网络或企业服务地址。"
        case .missingModel: "请先登录企业账号或配置个人模型。"
        case .unsupported: "当前模型不支持这类附件，请换用支持的模型。"
        case .fileTooLarge: "单个附件不能超过 200 MB。"
        case .corruptFile: "附件校验未通过，请重新下载。"
        case .missingFile: "附件原件尚未下载。请联网下载后重试。"
        case .limit: "会话或附件超出同步限制。请新建对话后重试。"
        case .interrupted: "连接提前结束，请重试。"
        case .keychain: "无法访问系统钥匙串，请解锁设备后重试。"
        case .noReply: "模型没有返回文字，请检查模型设置。"
        case .server(let status): "服务暂时无法完成请求（HTTP \(status)）。"
        case .detail(let message): message
        }
    }

    static func message(_ error: Error) -> String {
        if let error = error as? HiError { return error.localizedDescription }
        if error is URLError { return HiError.network.localizedDescription }
        if error is DecodingError { return HiError.invalidResponse.localizedDescription }
        if error is CancellationError { return "已取消" }
        return "操作失败，请检查文件权限或设备存储空间后重试。"
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var fingerprint: String { Data(SHA256.hash(data: Data(utf8))).base64URL }
    func isHex(_ count: Int) -> Bool {
        utf8.count == count && utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

enum Identifier {
    static func make() -> String { UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "") }
    static var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
}

struct Attachment: Codable, Hashable, Sendable, Identifiable {
    static let maxSize: Int64 = 200 * 1024 * 1024
    let name: String
    let size: Int64
    let sha256: String
    var id: String { sha256 + ":" + name }
    var sizeLabel: String { ByteCountFormatter.string(fromByteCount: size, countStyle: .file) }
    var type: UTType { UTType(filenameExtension: (name as NSString).pathExtension) ?? .data }
    var symbol: String {
        if type.conforms(to: .image) { return "photo" }
        if type.conforms(to: .pdf) { return "doc.richtext" }
        if type.conforms(to: .audio) { return "waveform" }
        if type.conforms(to: .movie) { return "film" }
        return "doc.text"
    }
    func validate() throws {
        guard (0...Self.maxSize).contains(size) else { throw HiError.fileTooLarge }
        guard sha256.isHex(64), !["", ".", ".."].contains(name.trimmed), name.unicodeScalars.count <= 255,
              !name.contains("/"), !name.contains("\\"), name.rangeOfCharacter(from: .controlCharacters) == nil
        else { throw HiError.corruptFile }
    }
}

struct VisibleMessage: Codable, Equatable, Sendable {
    enum Role: String, Codable, Sendable { case user, assistant }
    let role: Role
    let text: String
    let files: [Attachment]

    init(_ role: Role, _ text: String, files: [Attachment] = []) {
        self.role = role
        self.text = text
        self.files = files
    }

    enum CodingKeys: CodingKey { case role, text, files }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(try c.decode(Role.self, forKey: .role), try c.decode(String.self, forKey: .text),
                  files: try c.decodeIfPresent([Attachment].self, forKey: .files) ?? [])
    }
}

struct ChatLine: Codable, Identifiable, Equatable, Sendable {
    var id = Identifier.make()
    let body: VisibleMessage
}

struct RemoteThread: Codable, Sendable, Equatable {
    let id: String
    let revision: Int64
    let updated: Int64
    let title: String
    let messages: [VisibleMessage]
    let deleted: Bool

    func validate() throws {
        guard id.isHex(32), revision > 0, updated >= 0, title.unicodeScalars.count <= 512,
              messages.count <= 4096 else { throw HiError.invalidResponse }
        if deleted {
            guard title.isEmpty, messages.isEmpty else { throw HiError.invalidResponse }
        } else {
            guard !title.trimmed.isEmpty, !messages.isEmpty else { throw HiError.invalidResponse }
        }
        var sizes: [String:Int64] = [:]
        for message in messages {
            guard message.files.count <= 64, !message.text.trimmed.isEmpty || !message.files.isEmpty
            else { throw HiError.invalidResponse }
            for file in message.files {
                try file.validate()
                if let size = sizes[file.sha256], file.size != size { throw HiError.corruptFile }
                sizes[file.sha256] = file.size
            }
        }
        guard sizes.count <= 512 else { throw HiError.limit }
    }
}

struct Conversation: Codable, Equatable, Sendable, Identifiable {
    let id: String
    var title: String
    var updated: Int64
    var lines: [ChatLine]
    var pinned = false
    var model = ""
    var isOriginal = true
    var sourceID: String?
    var remoteID: String?
    var revision: Int64 = 0
    var pending = false
    var removing = false
    var archived = false
    var lastUsage: TokenUsage?
    var messages: [VisibleMessage] { lines.map(\.body) }
    var date: Date { Date(timeIntervalSince1970: Double(updated) / 1000) }
    var files: [Attachment] {
        var seen = Set<String>()
        return lines.flatMap(\.body.files).filter { seen.insert($0.id).inserted }
    }
    var hasCloudCopy: Bool { remoteID != nil && !removing }

    init(title: String, id: String = Identifier.make(), cloud: Bool = false) {
        self.id = id
        self.title = title
        updated = Identifier.now
        lines = []
        remoteID = cloud ? Identifier.make() : nil
        pending = cloud
    }

    init(remote: RemoteThread) {
        self.init(title: remote.title)
        updated = remote.updated
        lines = remote.messages.map { ChatLine(body: $0) }
        isOriginal = false
        remoteID = remote.id
        revision = remote.revision
    }

    mutating func touch() {
        updated = Identifier.now
        if remoteID != nil && !removing { pending = true }
        isOriginal = true
    }

    func matches(_ remote: RemoteThread) -> Bool {
        !remote.deleted && remote.title == title && remote.messages == messages
    }
}

struct TokenUsage: Codable, Equatable, Sendable {
    var input: Int
    var output: Int
}

struct SavedTask: Codable, Equatable, Sendable, Identifiable {
    var id = Identifier.make()
    var title: String
    var text: String
}

struct Library: Codable, Sendable, Equatable {
    var cursor: Int64 = 0
    var threads = [Conversation]()
    var modelID: String?
    var effort: String?
    var tasks: [SavedTask]?
    var pendingCount: Int { threads.filter { $0.pending || $0.removing }.count }
}

struct ModelChoice: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let label: String
    let streams: Bool
    let responses: Bool
    let vision: Bool
    let efforts: [String]
    let contextWindow: Int?
    init(id: String, label: String, streams: Bool = true, responses: Bool = false,
         vision: Bool = false, efforts: [String] = [], contextWindow: Int? = nil) {
        self.id = id
        self.label = label
        self.streams = streams
        self.responses = responses
        self.vision = vision
        self.efforts = efforts
        self.contextWindow = contextWindow
    }
}
