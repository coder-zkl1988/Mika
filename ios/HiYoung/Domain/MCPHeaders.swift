import Foundation

/// One row of the custom header editor. The value is a secret: it lives in the Keychain and is never
/// written into `MCPServerConfig`, the workspace file, a default backup or diagnostics.
struct MCPHeaderField: Identifiable, Equatable, Sendable {
    var id = Identifier.make()
    var name = ""
    var value = ""
}

/// Custom HTTP headers for MCP servers. Names are ordinary configuration; values are secrets.
enum MCPHTTPHeader {
    static let maxCount = 16
    static let maxNameBytes = 128
    static let maxValueBytes = 4_096

    /// Headers the client sets itself. Replacing them would break framing, routing or the MCP session,
    /// so `Authorization` has to come from the Bearer Token field instead.
    static let reserved: Set<String> = [
        "accept", "authorization", "connection", "content-encoding", "content-length", "content-type",
        "expect", "host", "keep-alive", "mcp-protocol-version", "mcp-session-id", "proxy-connection",
        "te", "trailer", "transfer-encoding", "upgrade",
    ]

    enum Failure: Error, Equatable, Sendable {
        case emptyName, emptyValue(String), invalidName(String), reserved(String), duplicate(String)
        case invalidValue(String), tooMany

        /// Says what is wrong. It names the header but never repeats a value.
        var message: String {
            switch self {
            case .emptyName:
                L10n.text("请填写请求头名称。", "請填寫請求標頭名稱。", "Enter a header name.")
            case .emptyValue:
                L10n.text("请求头「\(subject)」还没有填写值。", "請求標頭「\(subject)」還沒有填寫值。", "Header “\(subject)” has no value.")
            case .invalidName:
                L10n.text("请求头名称「\(subject)」不合法：只能使用字母、数字和 !#$%&'*+-.^_`|~。",
                          "請求標頭名稱「\(subject)」不合法：只能使用字母、數字和 !#$%&'*+-.^_`|~。",
                          "Header name “\(subject)” is invalid: use letters, digits and !#$%&'*+-.^_`|~ only.")
            case .reserved:
                L10n.text("「\(subject)」由客户端自动设置，不能自定义。Authorization 请填写上方的 Bearer Token。",
                          "「\(subject)」由用戶端自動設定，不能自訂。Authorization 請填寫上方的 Bearer Token。",
                          "“\(subject)” is set by the app and cannot be customized. Use the Bearer Token field for Authorization.")
            case .duplicate:
                L10n.text("请求头「\(subject)」重复了。", "請求標頭「\(subject)」重複了。", "Header “\(subject)” is duplicated.")
            case .invalidValue:
                L10n.text("请求头「\(subject)」的值无法发送：不能包含换行、控制字符或非 ASCII 字符（如中文、表情）。",
                          "請求標頭「\(subject)」的值無法傳送：不能包含換行、控制字元或非 ASCII 字元（如中文、表情）。",
                          "The value of “\(subject)” cannot be sent: it must not contain line breaks, control characters or non-ASCII text.")
            case .tooMany:
                L10n.text("最多添加 \(maxCount) 个请求头。", "最多新增 \(maxCount) 個請求標頭。", "Add up to \(maxCount) headers.")
            }
        }

        /// The header this failure is about, short enough to show inline.
        private var subject: String {
            switch self {
            case .emptyName, .tooMany: ""
            case .emptyValue(let name), .invalidName(let name), .reserved(let name), .duplicate(let name), .invalidValue(let name):
                String(name.trimmed.prefix(40))
            }
        }
    }

    private static let punctuation: Set<Character> = ["!", "#", "$", "%", "&", "'", "*", "+", "-", ".", "^", "_", "`", "|", "~"]

    /// RFC 7230 `tchar` only: ASCII letters, digits and the listed punctuation.
    static func isValidName(_ name: String) -> Bool {
        let trimmed = name.trimmed
        guard !trimmed.isEmpty, trimmed.utf8.count <= maxNameBytes else { return false }
        return trimmed.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || punctuation.contains($0)) }
    }

    /// Tab and printable ASCII only. A line break here would split or forge the next header.
    static func isValidValue(_ value: String) -> Bool {
        let trimmed = value.trimmed
        guard !trimmed.isEmpty, trimmed.utf8.count <= maxValueBytes else { return false }
        return trimmed.unicodeScalars.allSatisfy { $0.value == 0x09 || (0x20...0x7E).contains($0.value) }
    }

    /// Validates one header and returns the trimmed pair.
    static func validated(name rawName: String, value rawValue: String) throws -> (name: String, value: String) {
        let name = rawName.trimmed
        guard !name.isEmpty else { throw Failure.emptyName }
        guard isValidName(name) else { throw Failure.invalidName(name) }
        guard !reserved.contains(name.lowercased()) else { throw Failure.reserved(name) }
        let value = rawValue.trimmed
        guard !value.isEmpty else { throw Failure.emptyValue(name) }
        guard isValidValue(value) else { throw Failure.invalidValue(name) }
        return (name, value)
    }

    /// Turns editor rows into name → value. Rows that were never filled in are skipped.
    static func resolve(_ fields: [MCPHeaderField]) throws -> [String: String] {
        let filled = fields.filter { !$0.name.trimmed.isEmpty || !$0.value.trimmed.isEmpty }
        guard filled.count <= maxCount else { throw Failure.tooMany }
        return try collect(filled.map { ($0.name, $0.value) })
    }

    /// Re-validates an already-resolved set before it is stored in the Keychain or put on the wire.
    static func checked(_ headers: [String: String]) throws -> [String: String] {
        guard headers.count <= maxCount else { throw Failure.tooMany }
        return try collect(headers.map { ($0.key, $0.value) })
    }

    private static func collect(_ pairs: [(name: String, value: String)]) throws -> [String: String] {
        var result: [String: String] = [:]
        for (rawName, rawValue) in pairs {
            let pair = try validated(name: rawName, value: rawValue)
            guard !result.keys.contains(where: { $0.caseInsensitiveCompare(pair.name) == .orderedSame }) else {
                throw Failure.duplicate(pair.name)
            }
            result[pair.name] = pair.value
        }
        return result
    }
}
