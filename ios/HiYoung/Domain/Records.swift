import Foundation
import CryptoKit
import UniformTypeIdentifiers

enum HiError: LocalizedError, Equatable {
    case invalidServer, invalidResponse, serviceDisabled, refused, expired, network, missingModel
    case unsupported, fileTooLarge, corruptFile, missingFile, limit, interrupted, keychain, noReply
    case server(Int), detail(String)

    var errorDescription: String? {
        switch self {
        case .invalidServer: L10n.text("请输入有效的 HTTPS 服务地址。", "請輸入有效的 HTTPS 服務位址。", "Enter a valid HTTPS server address.")
        case .invalidResponse: L10n.text("服务返回的数据与\(AppName.localized)不兼容。", "服務傳回的資料與\(AppName.localized)不相容。", "The server returned data that \(AppName.localized) cannot read.")
        case .serviceDisabled: L10n.text("此服务尚未开启企业登录。", "此服務尚未開啟企業登入。", "This server has not enabled enterprise sign-in.")
        case .refused: L10n.text("未取得授权，请确认账号权限。", "未取得授權，請確認帳號權限。", "Authorization was not granted. Check your account permissions.")
        case .expired: L10n.text("登录已过期，请重新登录。", "登入已過期，請重新登入。", "Your session has expired. Please sign in again.")
        case .network: L10n.text("暂时无法连接服务，请检查网络后重试。", "暫時無法連線服務，請檢查網路後重試。", "Cannot reach the server right now. Check your connection and try again.")
        case .missingModel: L10n.text("请先登录企业账号或配置个人模型。", "請先登入企業帳號或設定個人模型。", "Sign in with an enterprise account or configure a personal model first.")
        case .unsupported: L10n.text("当前模型不支持这类附件，请换用支持的模型。", "目前模型不支援這類附件，請改用支援的模型。", "The current model does not support this kind of attachment. Switch to a model that does.")
        case .fileTooLarge: L10n.text("单个附件不能超过 200 MB。", "單個附件不能超過 200 MB。", "Each attachment must be 200 MB or smaller.")
        case .corruptFile: L10n.text("附件校验未通过，请重新下载。", "附件校驗未通過，請重新下載。", "The attachment failed verification. Download it again.")
        case .missingFile: L10n.text("附件原件尚未下载。请联网下载后重试。", "附件原件尚未下載。請連網下載後重試。", "The original attachment has not been downloaded. Go online, download it, and try again.")
        case .limit: L10n.text("会话或附件超出同步限制。请新建对话后重试。", "會話或附件超出同步限制。請新建對話後重試。", "The chat or its attachments exceed sync limits. Start a new chat and try again.")
        case .interrupted: L10n.text("连接提前结束，请重试。", "連線提前結束，請重試。", "The connection ended early. Please try again.")
        case .keychain: L10n.text("无法访问系统钥匙串，请解锁设备后重试。", "無法存取系統鑰匙圈，請解鎖裝置後重試。", "Cannot access the keychain. Unlock the device and try again.")
        case .noReply: L10n.text("模型没有返回文字，请检查模型设置。", "模型沒有傳回文字，請檢查模型設定。", "The model returned no text. Check the model settings.")
        case .server(let status): L10n.text("服务暂时无法完成请求（HTTP \(status)）。", "服務暫時無法完成請求（HTTP \(status)）。", "The server could not complete the request (HTTP \(status)).")
        case .detail(let message): message
        }
    }

    static func message(_ error: Error) -> String {
        if let error = error as? HiError { return error.localizedDescription }
        if let failure = error as? MCPHTTPHeader.Failure { return failure.message }
        if error is URLError { return HiError.network.localizedDescription }
        if error is DecodingError { return HiError.invalidResponse.localizedDescription }
        if error is CancellationError { return L10n.text("已取消", "已取消", "Canceled") }
        return L10n.text("操作失败，请检查文件权限或设备存储空间后重试。", "操作失敗，請檢查檔案權限或裝置儲存空間後重試。", "The operation failed. Check file permissions or device storage and try again.")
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
    var projectID: String?
    var totalUsage: TokenUsage?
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
    var total: Int { input + output }
}

struct SavedTask: Codable, Equatable, Sendable, Identifiable {
    var id = Identifier.make()
    var title: String
    var text: String
    var fillIn: Bool?

    var isTemplate: Bool {
        fillIn == true && !TaskTemplate.fields(text).isEmpty
    }
}

enum TaskTemplate {
    static let maxFields = 12
    static let nameMax = 40
    private static let pattern = #"\{\{([^{}\r\n]{1,40})\}\}"#

    static func validName(_ name: String) -> Bool {
        let trimmed = name.trimmed
        return !trimmed.isEmpty && trimmed.count <= nameMax &&
            !trimmed.contains(where: { $0 == "{" || $0 == "}" || $0 == "\r" || $0 == "\n" })
    }

    static func fields(_ prompt: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = prompt as NSString
        let matches = regex.matches(in: prompt, range: NSRange(location: 0, length: ns.length))
        var seen = Set<String>()
        var result: [String] = []
        for match in matches where match.numberOfRanges > 1 {
            let name = ns.substring(with: match.range(at: 1)).trimmed
            if !name.isEmpty && seen.insert(name).inserted {
                result.append(name)
            }
        }
        return result
    }

    static func render(_ prompt: String, values: [String: String]) -> String? {
        let required = fields(prompt)
        guard required.count <= maxFields,
              !required.contains(where: { (values[$0]?.trimmed.isEmpty ?? true) }),
              let regex = try? NSRegularExpression(pattern: pattern) else {
            return nil
        }
        let ns = prompt as NSString
        let matches = regex.matches(in: prompt, range: NSRange(location: 0, length: ns.length))
        let mutable = NSMutableString(string: prompt)
        for match in matches.reversed() where match.numberOfRanges > 1 {
            let key = ns.substring(with: match.range(at: 1)).trimmed
            if let value = values[key]?.trimmed {
                mutable.replaceCharacters(in: match.range, with: value)
            }
        }
        return mutable as String
    }
}

struct Project: Codable, Equatable, Hashable, Identifiable, Sendable {
    static func normalizedName(_ text: String) -> String {
        var name = String(text.trimmed.prefix(80))
        while name.utf16.count > 80 { name.removeLast() }
        return name.trimmed
    }
    var id = Identifier.make()
    var name: String
    var createdAt: Int64 = Identifier.now
    var updatedAt: Int64 = Identifier.now
}

struct UsageRecord: Codable, Equatable, Identifiable, Sendable {
    var id = Identifier.make()
    var timestamp: Date = Date()
    var conversationID: String
    var provider: String
    var model: String
    var input: Int
    var output: Int
    var total: Int { input + output }
}

struct PersonalProviderProfile: Codable, Equatable, Identifiable, Sendable {
    var id = Identifier.make()
    var name: String
    var presetID: String?
    var base: URL
    var model: String
    var key: String
    var vision: Bool
    var responses: Bool = false
    var effort: PersonalEffort = .automatic

    var asPersonalModel: PersonalModel {
        var config = PersonalModel(base: base, name: model, key: key, vision: vision, effortByModel: nil)
        config.effort = effort
        return config
    }
}

struct ProviderPreset: Identifiable, Sendable {
    let id: String
    let name: String
    let baseURL: String
    let defaultModel: String
    let visionDefault: Bool
    let note: String

    static var catalog: [ProviderPreset] { [
        ProviderPreset(id: "openai", name: "OpenAI", baseURL: "https://api.openai.com/v1", defaultModel: "gpt-4o", visionDefault: true, note: "api.openai.com/v1"),
        ProviderPreset(id: "deepseek", name: "DeepSeek", baseURL: "https://api.deepseek.com/v1", defaultModel: "deepseek-chat", visionDefault: false, note: "api.deepseek.com/v1"),
        ProviderPreset(id: "dashscope", name: L10n.text("通义千问（阿里云百炼）", "通義千問（阿里雲百煉）", "Qwen (Alibaba Cloud Model Studio)"), baseURL: "https://dashscope.aliyuncs.com/compatible-mode/v1", defaultModel: "qwen-plus", visionDefault: false, note: "dashscope.aliyuncs.com"),
        ProviderPreset(id: "openrouter", name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", defaultModel: "openai/gpt-4o", visionDefault: true, note: "openrouter.ai/api/v1"),
        ProviderPreset(id: "zhipu", name: L10n.text("智谱 GLM", "智譜 GLM", "Zhipu GLM"), baseURL: "https://open.bigmodel.cn/api/paas/v4", defaultModel: "glm-4-plus", visionDefault: false, note: "open.bigmodel.cn"),
        ProviderPreset(id: "moonshot", name: "Moonshot (Kimi)", baseURL: "https://api.moonshot.cn/v1", defaultModel: "moonshot-v1-8k", visionDefault: false, note: "api.moonshot.cn/v1"),
        ProviderPreset(id: "siliconflow", name: L10n.text("硅基流动 SiliconFlow", "矽基流動 SiliconFlow", "SiliconFlow"), baseURL: "https://api.siliconflow.cn/v1", defaultModel: "Qwen/Qwen2.5-72B-Instruct", visionDefault: false, note: "api.siliconflow.cn/v1"),
        ProviderPreset(id: "custom", name: L10n.text("自定义 OpenAI 兼容接口", "自訂 OpenAI 相容介面", "Custom OpenAI-compatible API"), baseURL: "", defaultModel: "", visionDefault: false, note: "HTTPS + /v1"),
    ] }
}

struct Library: Codable, Sendable, Equatable {
    var cursor: Int64 = 0
    var threads = [Conversation]()
    var modelID: String?
    var visionSelection: String?
    var automaticVisionID: String?
    var analyzeWithMain: Bool?
    var disabledServices: Set<String>?
    var mediaJobs: [String: EnterpriseMediaJob]?
    var effort: String?
    var tasks: [SavedTask]?
    var projects: [Project]?
    // Stored atomically with account chats and task order. Absent in legacy and guest libraries.
    var accountWorkspace: WorkspaceSnapshot?
    var workspaceBase: WorkspaceVersion?
    // The history cursor can lag behind the workspace revision. Absence is not a deletion.
    var pendingThreadFlags: [MobileWorkspace.Thread]?
    var pendingCount: Int { threads.filter { $0.pending || $0.removing }.count }
}

struct ModelChoice: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let label: String
    let streams: Bool
    let responses: Bool
    let vision: Bool
    let tools: Bool?
    let efforts: [String]
    let contextWindow: Int?
    init(id: String, label: String, streams: Bool = true, responses: Bool = false,
         vision: Bool = false, tools: Bool? = nil, efforts: [String] = [], contextWindow: Int? = nil) {
        self.id = id
        self.label = label
        self.streams = streams
        self.responses = responses
        self.vision = vision
        self.tools = tools
        self.efforts = efforts
        self.contextWindow = contextWindow
    }
}
