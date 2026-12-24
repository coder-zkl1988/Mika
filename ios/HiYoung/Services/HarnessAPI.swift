import Foundation
import CryptoKit

struct EnterpriseSession: Codable, Equatable, Sendable {
    let origin: URL
    let tenant: String
    let user: String
    let tenantName: String
    let name: String
    let access: String
    let refresh: String
    let expires: Date
    let refreshExpires: Date
    let sessionID: String
    var owner: String { "\(origin.absoluteString)\n\(tenant)\n\(user)".fingerprint }
}

enum PersonalEffort: String, Codable, CaseIterable, Sendable {
    case automatic = ""
    case none, minimal, low, medium, high, xhigh, max

    var label: String {
        switch self {
        case .automatic: L10n.text("默认", "預設", "Default")
        case .none: L10n.text("关闭", "關閉", "Off")
        case .minimal: L10n.text("最低", "最低", "Minimal")
        case .low: L10n.text("低", "低", "Low")
        case .medium: L10n.text("中", "中", "Medium")
        case .high: L10n.text("高", "高", "High")
        case .xhigh: L10n.text("极高", "極高", "Extra high")
        case .max: L10n.text("最大", "最大", "Max")
        }
    }

    var parameter: String? { self == .automatic ? nil : rawValue }
}

struct PersonalModel: Codable, Equatable, Sendable {
    let base: URL
    let name: String
    let key: String
    let vision: Bool
    // Optional for older Keychain entries. Only the active endpoint retains credentials.
    var effortByModel: [String: String]?

    static func preferenceKey(_ base: URL, _ name: String) -> String {
        "\(base.absoluteString)\n\(name)".fingerprint
    }

    var effort: PersonalEffort {
        get {
            let raw = effortByModel?[Self.preferenceKey(base, name)] ?? ""
            return PersonalEffort(rawValue: raw) ?? .automatic
        }
        set {
            var values = effortByModel ?? [:]
            values[Self.preferenceKey(base, name)] = newValue.parameter
            effortByModel = values.isEmpty ? nil : values
        }
    }

    var choice: ModelChoice {
        ModelChoice(id: name, label: name, vision: vision, efforts: PersonalEffort.allCases.compactMap(\.parameter))
    }
}

struct Server {
    private static let testOrigin = "https://harness.sy.soyoung.com"
    static let enterprise: URL = {
        #if DEBUG && targetEnvironment(simulator)
        if let fixture = ProcessInfo.processInfo.environment["WANDOT_UI_FIXTURE"],
           let local = try? address(fixture), local.scheme == "http", local.host() == "127.0.0.1", local.port != nil {
            return local
        }
        #endif
        #if DEBUG || TESTING
        return URL(string: testOrigin)!
        #else
        return URL(string: "https://harness.soyoung.com")!
        #endif
    }()

    // Only the test gateway can advertise the old alias. Open the configured origin in all cases.
    static func loginPage(origin: URL, id: String, advertised: String) throws -> URL {
        let path = "/desktop-login?auth_id=" + id
        let expected = origin.absoluteString + path
        guard UUID(uuidString: id) != nil,
              advertised == expected || (origin.absoluteString == testOrigin && advertised == "https://harness-test.sy.soyoung.com" + path),
              let url = URL(string: expected) else { throw HiError.invalidResponse }
        return url
    }

    static func address(_ text: String, allowPath: Bool = false) throws -> URL {
        guard var parts = URLComponents(string: text.trimmed), let scheme = parts.scheme?.lowercased(),
              let host = parts.host?.lowercased(), !host.isEmpty, parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil, !text.contains("\\"),
              !text.trimmed.contains(where: { $0.isWhitespace }),
              allowPath || parts.path.isEmpty || parts.path == "/" else { throw HiError.invalidServer }
        #if DEBUG && targetEnvironment(simulator)
        let local = scheme == "http" && host == "127.0.0.1"
        #else
        let local = false
        #endif
        guard scheme == "https" || local else { throw HiError.invalidServer }
        parts.host = host
        parts.scheme = scheme
        if scheme == "https", parts.port == 443 { parts.port = nil }
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        guard let url = parts.url else { throw HiError.invalidServer }
        return url
    }
    static func api(_ origin: URL) -> URL { origin.appending(path: "api/v1/dsh") }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct HTTPClient: Sendable {
    static let shared = HTTPClient()
    let urlSession: URLSession

    init(configuration: URLSessionConfiguration = .ephemeral, proxy: ProxyAddress? = nil) {
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 75
        configuration.timeoutIntervalForResource = 1200
        if let proxy {
            configuration.connectionProxyDictionary = proxy.connectionDictionary
        }
        urlSession = URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }

    static func withProxy(_ proxy: ProxyAddress?) -> HTTPClient {
        HTTPClient(proxy: proxy)
    }

    static func check(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw HiError.invalidResponse }
        switch http.statusCode {
        case 200..<300: return
        case 401: throw HiError.expired
        case 403: throw HiError.refused
        case 413: throw HiError.limit
        default: throw HiError.server(http.statusCode)
        }
    }

    func request(_ url: URL, token: String? = nil, json: Data? = nil) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("WanDot-iOS/0.1", forHTTPHeaderField: "User-Agent")
        if let token, !token.isEmpty {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        if let json {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = json
        }
        return request
    }

    func data(_ request: URLRequest, limit: Int = 4 * 1024 * 1024) async throws -> Data {
        let (bytes, response) = try await urlSession.data(for: request)
        try Self.check(response)
        guard bytes.count <= limit else { throw HiError.limit }
        return bytes
    }
}

struct AuthorizationRequest: Identifiable, Equatable, Sendable {
    let id: String
    let url: URL
    let timeout: TimeInterval
}

struct HarnessAPI: Sendable {
    let http: HTTPClient
    init(http: HTTPClient = .shared) { self.http = http }

    func authorize(origin: URL, redirect: String, verifier: String, state: String) async throws -> AuthorizationRequest {
        struct Config: Decodable {
            let client_id: String?
            let contract_version: String?
            let enabled: Bool
        }
        let root = Server.api(origin)
        var request = http.request(root.appending(path: "config"))
        request.timeoutInterval = 12
        let config = try JSONDecoder().decode(Config.self, from: await http.data(request))
        guard config.enabled else { throw HiError.serviceDisabled }
        guard config.client_id == "dsh-desktop", ["0.4.0","0.5.0"].contains(config.contract_version ?? "")
        else { throw HiError.invalidResponse }
        let body = try JSONEncoder().encode([
            "client_id":"dsh-desktop", "device_name":"WanDot iPhone",
            "client_version":Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0",
            "redirect_uri":redirect, "state":state, "code_challenge":verifier.fingerprint,
            "code_challenge_method":"S256"
        ])
        struct Reply: Decodable { let auth_id: String; let authorize_url: String; let expires_in: Int }
        let data = try await http.data(http.request(root.appending(path: "authorizations"), json: body))
        let reply = try JSONDecoder().decode(Reply.self, from: data)
        guard reply.expires_in > 0 else { throw HiError.invalidResponse }
        let page = try Server.loginPage(origin: origin, id: reply.auth_id, advertised: reply.authorize_url)
        return AuthorizationRequest(id: reply.auth_id, url: page, timeout: Double(min(300, reply.expires_in)))
    }

    func exchange(origin: URL, auth: AuthorizationRequest, ticket: String, verifier: String) async throws -> EnterpriseSession {
        try await token(origin, fields: ["grant_type":"identity_ticket", "identity_ticket":ticket,
                                        "auth_id":auth.id, "code_verifier":verifier])
    }

    func refresh(_ previous: EnterpriseSession) async throws -> EnterpriseSession {
        let next = try await token(previous.origin, fields: ["grant_type":"refresh_token", "refresh_token":previous.refresh])
        guard next.owner == previous.owner, next.sessionID == previous.sessionID else { throw HiError.expired }
        return next
    }

    private func token(_ origin: URL, fields: [String:String]) async throws -> EnterpriseSession {
        struct Reply: Decodable {
            struct User: Decodable { let id: String; let username: String?; let display_name: String? }
            struct Tenant: Decodable { let id: String; let name: String }
            let user: User
            let tenant: Tenant
            let token_type: String
            let access_token: String
            let refresh_token: String
            let expires_in: Int
            let refresh_expires_in: Int
            let session_id: String
        }
        let start = Date()
        let request = http.request(Server.api(origin).appending(path: "token"), json: try JSONEncoder().encode(fields))
        let reply = try JSONDecoder().decode(Reply.self, from: await http.data(request))
        let name = (reply.user.display_name?.trimmed.isEmpty == false ? reply.user.display_name : reply.user.username) ?? ""
        guard reply.token_type == "Bearer", (1...32768).contains(reply.access_token.utf8.count),
              reply.access_token.utf8.allSatisfy({ (33...126).contains($0) }),
              (1...256).contains(reply.refresh_token.count),
              (1...315_360_000).contains(reply.expires_in), (1...315_360_000).contains(reply.refresh_expires_in),
              [name, reply.tenant.name, reply.tenant.id, reply.user.id, reply.session_id].allSatisfy({ !$0.trimmed.isEmpty && $0.count <= 256 })
        else { throw HiError.invalidResponse }
        return EnterpriseSession(origin: origin, tenant: reply.tenant.id, user: reply.user.id,
                                 tenantName: reply.tenant.name, name: name, access: reply.access_token,
                                 refresh: reply.refresh_token, expires: start.addingTimeInterval(Double(reply.expires_in)),
                                 refreshExpires: start.addingTimeInterval(Double(reply.refresh_expires_in)),
                                 sessionID: reply.session_id)
    }

    func logout(_ session: EnterpriseSession) async throws {
        var request = http.request(Server.api(session.origin).appending(path: "logout"),
                                   json: try JSONEncoder().encode(["refresh_token":session.refresh]))
        request.timeoutInterval = 10
        _ = try await http.data(request)
    }

    func modelCatalog(_ session: EnterpriseSession) async throws -> EnterpriseCatalog {
        var request = http.request(Server.api(session.origin).appending(path: "models"), token: session.access)
        request.setValue("1", forHTTPHeaderField: "X-WanDot-Workspace")
        let data = try await http.data(request)
        struct Envelope: Decodable { let model_routes: EnterpriseRoutes? }
        let routes = try? JSONDecoder().decode(Envelope.self, from: data).model_routes
        return try EnterpriseCatalog(models: Self.decodeModels(data), routes: routes)
    }

    func models(_ session: EnterpriseSession) async throws -> [ModelChoice] {
        try await modelCatalog(session).models
    }

    static func decodeModels(_ data: Data) throws -> [ModelChoice] {
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String:Any],
              object["object"] as? String == "list", let rows = object["data"] as? [[String:Any]]
        else { throw HiError.invalidResponse }
        var unique = Set<String>()
        var choices = [ModelChoice]()
        for row in rows {
            guard let id = row["id"] as? String,
                  id.range(of: "^soyoung:[1-9][0-9]{0,18}$", options: .regularExpression) != nil,
                  Int64(id.dropFirst(8)) != nil, let capabilities = row["capabilities"] as? [String:Any],
                  let streaming = capabilities["streaming"] as? Bool, unique.insert(id).inserted else { continue }
            let label = (row["display_name"] as? String)?.trimmed ?? ""
            let inputs = row["input_modalities"] as? [String]
            let reasoning = row["reasoning"] as? [String:Any]
            let levels = (row["supported_reasoning_levels"] ?? reasoning?["efforts"]) as? [Any] ?? []
            var seen = Set<String>()
            let efforts = levels.compactMap { item -> String? in
                let value = item as? [String:Any]
                guard let name = (item as? String) ?? ((value?["effort"] ?? value?["id"]) as? String),
                      name.range(of: "^[a-zA-Z0-9_.-]{1,64}$", options: .regularExpression) != nil,
                      seen.insert(name).inserted else { return nil }
                return name
            }
            let displayName = label.isEmpty || label == id ? "WanDot #\(id.dropFirst(8))" : String(label.prefix(128))
            choices.append(ModelChoice(id: id, label: displayName, streams: streaming, responses: capabilities["responses"] as? Bool == true,
                vision: inputs?.contains("image") ?? (capabilities["vision"] as? Bool == true),
                tools: capabilities["tools"] as? Bool, efforts: Array(efforts.prefix(32)), contextWindow: row["context_window"] as? Int))
        }
        guard rows.isEmpty || !choices.isEmpty else { throw HiError.invalidResponse }
        return choices
    }
}
