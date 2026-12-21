import Foundation

struct MCPBoundTool: Sendable {
    let server: MCPServerConfig
    let token: String?
    /// Custom header values read from the Keychain. They are sent with every call and never stored in `server`.
    var headers: [String: String] = [:]
    let tool: MCPToolInfo

    var functionName: String {
        let raw = "mcp__\(server.id.prefix(6))__\(tool.name)"
            .replacingOccurrences(of: #"[^a-zA-Z0-9_-]"#, with: "_", options: .regularExpression)
        return String(raw.prefix(64))
    }

    static func assignUniqueNames(_ tools: [MCPBoundTool]) -> [(name: String, bound: MCPBoundTool)] {
        var used = Set<String>()
        var result: [(String, MCPBoundTool)] = []
        for tool in tools {
            let base = tool.functionName
            var candidate = base
            var suffix = 2
            while !used.insert(candidate).inserted {
                let tag = "_\(suffix)"
                candidate = String(base.prefix(max(1, 64 - tag.count))) + tag
                suffix += 1
            }
            result.append((candidate, tool))
        }
        return result
    }

    func openAIToolDefinition(named overrideName: String? = nil) -> [String: Any] {
        var params: [String: Any] = ["type": "object", "properties": [:]]
        if let data = tool.inputSchemaJSON.data(using: .utf8),
           let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            params = parsed
        }
        return [
            "type": "function",
            "function": [
                "name": overrideName ?? functionName,
                "description": tool.description.isEmpty ? tool.name : String(tool.description.prefix(500)),
                "parameters": params,
            ] as [String: Any],
        ]
    }
}

private actor SSEBridge {
    private var endpoint: URL?
    private var endpointWaiter: CheckedContinuation<URL, Error>?
    private var pending: CheckedContinuation<Data, Error>?
    private var expected: Int?
    private var buffered: Data?
    private var failure: Error?

    func waitForEndpoint() async throws -> URL {
        if let endpoint { return endpoint }
        if let failure { throw failure }
        return try await withCheckedThrowingContinuation { cont in
            endpointWaiter = cont
        }
    }

    func deliverEndpoint(_ url: URL) {
        if endpoint == nil { endpoint = url }
        if let waiter = endpointWaiter {
            endpointWaiter = nil
            waiter.resume(returning: url)
        }
    }

    // The two requests in a session are sequential. The SSE reply can precede the POST's 202.
    func expect(_ id: Int) {
        expected = id
        buffered = nil
    }

    func deliverMessage(id: Int, data: Data) {
        guard expected == id else { return }
        expected = nil
        if let waiter = pending {
            pending = nil
            waiter.resume(returning: data)
        } else {
            buffered = data
        }
    }

    func waitForMessage() async throws -> Data {
        if let buffered { return buffered }
        if let failure { throw failure }
        return try await withCheckedThrowingContinuation { pending = $0 }
    }

    func failAll(_ error: Error) {
        if failure == nil { failure = error }
        if let waiter = endpointWaiter {
            endpointWaiter = nil
            waiter.resume(throwing: error)
        }
        pending?.resume(throwing: error)
        pending = nil
    }
}

// AsyncBytes.lines drops empty lines, but an empty line terminates an SSE event.
private struct MCPEventReader {
    private var line = Data()
    private var lastWasCR = false
    private var event = ""
    private var payload = Data()

    mutating func consume(_ byte: UInt8) -> (name: String, data: Data)? {
        defer { lastWasCR = byte == 13 }
        if byte == 10 && lastWasCR { return nil }
        guard byte == 10 || byte == 13 else { line.append(byte); return nil }
        if line.isEmpty {
            defer { event = ""; payload = Data() }
            return payload.isEmpty ? nil : (event, payload)
        }
        defer { line.removeAll(keepingCapacity: true) }
        if line.starts(with: "event:".utf8) {
            event = String(decoding: line.dropFirst(6), as: UTF8.self).trimmed
        } else if line.starts(with: "data:".utf8) {
            if !payload.isEmpty { payload.append(10) }
            payload.append(contentsOf: line.dropFirst(line.dropFirst(5).first == 32 ? 6 : 5))
        }
        return nil
    }
}

struct MCPClient: Sendable {
    private static let maxResponseBytes = 4 * 1024 * 1024
    let http: HTTPClient
    init(http: HTTPClient = .shared) { self.http = http }

    private func endpointURL(_ config: MCPServerConfig) throws -> URL {
        try Server.address(config.url, allowPath: true)
    }

    /// Custom header values arrive separately from the config because they are secrets kept in the
    /// Keychain. `config.headers` only carries the names, so its values are never read here.
    func testConnection(_ config: MCPServerConfig, token: String?, headers: [String: String] = [:]) async throws -> MCPHealth {
        let url = try endpointURL(config)
        let initialize = try Self.initializeBody()
        let listTools = try Self.requestBody(id: 2, method: "tools/list", params: [:])
        if config.transport == .sse {
            return try await withLegacySSESession(url: url, config: config, token: token, headers: headers) { postURL, bridge in
                let initReply = try await self.sseRPC(url: postURL, bridge: bridge, config: config, token: token,
                                                      headers: headers, id: 1, body: initialize)
                let serverInfo = (initReply["serverInfo"] as? [String: Any])?["name"] as? String
                try await self.notify(url: postURL, config: config, token: token, headers: headers,
                                           sessionID: nil, method: "notifications/initialized")
                let toolsReply = try await self.sseRPC(url: postURL, bridge: bridge, config: config, token: token,
                                                       headers: headers, id: 2, body: listTools)
                return MCPHealth(ok: true, message: nil, serverName: serverInfo,
                                 tools: try Self.decodeTools(from: toolsReply), checkedAt: Date())
            }
        }
        let initReply = try await rpc(
            url: url, config: config, token: token, headers: headers, sessionID: nil, id: 1, body: initialize
        )
        let sessionID = initReply.sessionID
        let serverInfo = (initReply.result["serverInfo"] as? [String: Any])?["name"] as? String
        try await notify(url: url, config: config, token: token, headers: headers, sessionID: sessionID,
                              method: "notifications/initialized")
        let toolsReply = try await rpc(url: url, config: config, token: token, headers: headers, sessionID: sessionID,
                                       id: 2, body: listTools)
        return MCPHealth(ok: true, message: nil, serverName: serverInfo,
                         tools: try Self.decodeTools(from: toolsReply.result), checkedAt: Date())
    }

    struct ToolResult: Sendable {
        let text: String
        let isError: Bool
    }

    func callTool(_ config: MCPServerConfig, token: String?, headers: [String: String] = [:], name: String, arguments: [String: Any]) async throws -> ToolResult {
        let url = try endpointURL(config)
        let initialize = try Self.initializeBody()
        let call = try Self.requestBody(id: 2, method: "tools/call", params: ["name": name, "arguments": arguments])
        if config.transport == .sse {
            return try await withLegacySSESession(url: url, config: config, token: token, headers: headers) { postURL, bridge in
                _ = try await self.sseRPC(url: postURL, bridge: bridge, config: config, token: token,
                                          headers: headers, id: 1, body: initialize)
                try await self.notify(url: postURL, config: config, token: token, headers: headers,
                                           sessionID: nil, method: "notifications/initialized")
                let callReply = try await self.sseRPC(url: postURL, bridge: bridge, config: config, token: token,
                                                      headers: headers, id: 2, body: call)
                return Self.formatToolResult(callReply)
            }
        }
        let initReply = try await rpc(
            url: url, config: config, token: token, headers: headers, sessionID: nil, id: 1, body: initialize
        )
        try await notify(url: url, config: config, token: token, headers: headers, sessionID: initReply.sessionID,
                              method: "notifications/initialized")
        let callReply = try await rpc(
            url: url, config: config, token: token, headers: headers, sessionID: initReply.sessionID, id: 2, body: call
        )
        return Self.formatToolResult(callReply.result)
    }

    /// JSON for one JSON-RPC message. Callers encode before a `@Sendable` closure is formed: `Data` is
    /// Sendable, while the `[String: Any]` parameters never are.
    private static func requestBody(id: Int?, method: String, params: [String: Any]?) throws -> Data {
        var message: [String: Any] = ["jsonrpc": "2.0", "method": method]
        if let id { message["id"] = id }
        if let params { message["params"] = params }
        return try JSONSerialization.data(withJSONObject: message)
    }

    private static func initializeBody() throws -> Data {
        try requestBody(id: 1, method: "initialize", params: [
            "protocolVersion": "2025-03-26",
            "capabilities": [:] as [String: Any],
            "clientInfo": ["name": "WanDot-iOS", "version": AppBuildInfo.versionName],
        ])
    }

    /// Puts validated custom headers on a request. Reserved names are rejected, so the client's own
    /// Content-Type, Accept, Authorization and session headers cannot be replaced.
    private func applyCustomHeaders(_ headers: [String: String], to request: inout URLRequest) throws {
        for (name, value) in try MCPHTTPHeader.checked(headers) {
            request.setValue(value, forHTTPHeaderField: name)
        }
    }

    private static func decodeTools(from result: [String: Any]) throws -> [MCPToolInfo] {
        guard let rawTools = result["tools"] as? [[String: Any]] else { throw HiError.invalidResponse }
        var seen = Set<String>()
        return try rawTools.map { row in
            guard let name = row["name"] as? String, !name.trimmed.isEmpty, seen.insert(name).inserted else {
                throw HiError.invalidResponse
            }
            let desc = (row["description"] as? String)?.trimmed ?? ""
            let schemaObj = row["inputSchema"] as? [String: Any] ?? ["type": "object", "properties": [:]]
            let schemaData = (try? JSONSerialization.data(withJSONObject: schemaObj)) ?? Data("{}".utf8)
            let schemaJSON = String(decoding: schemaData, as: UTF8.self)
            return MCPToolInfo(name: name, description: desc, inputSchemaJSON: schemaJSON)
        }
    }

    private static func formatToolResult(_ result: [String: Any]) -> ToolResult {
        let isError = result["isError"] as? Bool == true
        if let content = result["content"] as? [[String: Any]] {
            let texts = content.compactMap { $0["text"] as? String }
            if !texts.isEmpty { return ToolResult(text: String(texts.joined(separator: "\n").prefix(16_000)), isError: isError) }
        }
        let raw = (try? JSONSerialization.data(withJSONObject: result)) ?? Data("{}".utf8)
        return ToolResult(text: String(String(decoding: raw, as: UTF8.self).prefix(16_000)), isError: isError)
    }

    private func withLegacySSESession<T: Sendable>(
        url: URL, config: MCPServerConfig, token: String?, headers: [String: String],
        body: @Sendable (URL, SSEBridge) async throws -> T
    ) async throws -> T {
        let timeoutSec = TimeInterval(max(10, min(180, config.timeoutSec)))
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = timeoutSec
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        try applyCustomHeaders(headers, to: &req)
        if let token, !token.trimmed.isEmpty {
            req.setValue("Bearer \(token.trimmed)", forHTTPHeaderField: "Authorization")
        }
        let bridge = SSEBridge()
        let session = http.urlSession
        let reader = Task {
            do {
                let (bytes, response) = try await session.bytes(for: req)
                try HTTPClient.check(response)
                defer { bytes.task.cancel() }
                guard response.mimeType == "text/event-stream" else { throw HiError.invalidResponse }
                var events = MCPEventReader(), size = 0
                for try await byte in bytes {
                    size += 1
                    guard size <= Self.maxResponseBytes else { throw HiError.limit }
                    guard let event = events.consume(byte) else { continue }
                    try Task.checkCancellation()
                    if event.name == "endpoint" {
                        // Session queries are normal here. Never forward credentials to another origin.
                        let raw = String(decoding: event.data, as: UTF8.self).trimmed
                        guard !raw.isEmpty, !raw.contains("\\"), !raw.contains(where: \.isWhitespace),
                              let endpoint = URL(string: raw, relativeTo: url)?.absoluteURL,
                              endpoint.user == nil, endpoint.password == nil, endpoint.fragment == nil,
                              CredentialOrigin.of(endpoint) == CredentialOrigin.of(url) else { throw HiError.invalidServer }
                        await bridge.deliverEndpoint(endpoint)
                    } else if let id = Self.replyID(event.data) {
                        await bridge.deliverMessage(id: id, data: event.data)
                    }
                }
                await bridge.failAll(HiError.interrupted)
            } catch {
                await bridge.failAll(error)
            }
        }
        defer { reader.cancel() }
        return try await withTaskCancellationHandler {
            let endpointTimer = Task {
                try await Task.sleep(for: .seconds(timeoutSec))
                await bridge.failAll(HiError.network)
            }
            defer { endpointTimer.cancel() }
            let postURL = try await bridge.waitForEndpoint()
            endpointTimer.cancel()
            try Task.checkCancellation()
            return try await body(postURL, bridge)
        } onCancel: {
            reader.cancel()
            Task { await bridge.failAll(CancellationError()) }
        }
    }

    private func sseRPC(url: URL, bridge: SSEBridge, config: MCPServerConfig, token: String?, headers: [String: String],
                        id: Int, body: Data) async throws -> [String: Any] {
        let timeoutSec = TimeInterval(max(10, min(180, config.timeoutSec)))
        let req = try buildRequest(url: url, config: config, token: token, headers: headers, sessionID: nil, body: body)
        await bridge.expect(id)
        let (data, response) = try await http.urlSession.data(for: req)
        try HTTPClient.check(response)
        guard data.count <= Self.maxResponseBytes else { throw HiError.limit }
        if !data.isEmpty, (response as? HTTPURLResponse)?.statusCode != 202 {
            return try Self.result(data, id: id)
        }
        let timer = Task {
            try await Task.sleep(for: .seconds(timeoutSec))
            await bridge.failAll(HiError.network)
        }
        defer { timer.cancel() }
        return try Self.result(await bridge.waitForMessage(), id: id)
    }

    private func buildRequest(url: URL, config: MCPServerConfig, token: String?, headers: [String: String],
                              sessionID: String?, body: Data) throws -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = TimeInterval(max(10, min(180, config.timeoutSec)))
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        try applyCustomHeaders(headers, to: &req)
        if let token, !token.trimmed.isEmpty {
            req.setValue("Bearer \(token.trimmed)", forHTTPHeaderField: "Authorization")
        }
        if let sessionID, !sessionID.isEmpty {
            req.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
        }
        req.httpBody = body
        return req
    }

    private func notify(url: URL, config: MCPServerConfig, token: String?, headers: [String: String],
                        sessionID: String?, method: String) async throws {
        let req = try buildRequest(url: url, config: config, token: token, headers: headers, sessionID: sessionID,
                                   body: try Self.requestBody(id: nil, method: method, params: nil))
        _ = try await http.data(req)
    }

    private func rpc(url: URL, config: MCPServerConfig, token: String?, headers: [String: String], sessionID: String?,
                     id: Int, body: Data) async throws -> (result: [String: Any], sessionID: String?) {
        let req = try buildRequest(url: url, config: config, token: token, headers: headers, sessionID: sessionID,
                                   body: body)
        let (bytes, response) = try await http.urlSession.bytes(for: req)
        defer { bytes.task.cancel() }
        try HTTPClient.check(response)
        let nextSession = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Mcp-Session-Id") ?? sessionID
        if let nextSession, nextSession.isEmpty || !nextSession.utf8.allSatisfy({ (33...126).contains($0) }) {
            throw HiError.invalidResponse
        }
        let streaming = response.mimeType == "text/event-stream"
        var events = MCPEventReader(), data = Data(), size = 0
        for try await byte in bytes {
            size += 1
            guard size <= Self.maxResponseBytes else { throw HiError.limit }
            if streaming {
                guard let event = events.consume(byte), Self.replyID(event.data) == id else { continue }
                return (try Self.result(event.data, id: id), nextSession)
            }
            data.append(byte)
        }
        return (try Self.result(data, id: id), nextSession)
    }

    private static func replyID(_ data: Data) -> Int? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              obj["jsonrpc"] as? String == "2.0", obj["method"] == nil,
              (obj["result"] != nil) != (obj["error"] != nil),
              let number = obj["id"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number as? Int
    }

    private static func result(_ data: Data, id: Int) throws -> [String: Any] {
        guard replyID(data) == id, let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HiError.invalidResponse
        }
        if let err = obj["error"] as? [String: Any], let message = err["message"] as? String {
            throw HiError.detail(String(message.prefix(512)))
        }
        guard let result = obj["result"] as? [String: Any] else { throw HiError.invalidResponse }
        return result
    }
}
