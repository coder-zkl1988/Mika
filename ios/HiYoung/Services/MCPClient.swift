import Foundation

struct MCPBoundTool: Sendable {
    let server: MCPServerConfig
    let token: String?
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
    private var pending: [Int: CheckedContinuation<Data, Error>] = [:]
    private var buffered: [Int: Data] = [:]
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

    func deliverMessage(id: Int, data: Data) {
        if let waiter = pending.removeValue(forKey: id) {
            waiter.resume(returning: data)
        } else {
            buffered[id] = data
        }
    }

    func waitForMessage(id: Int) async throws -> Data {
        if let data = buffered.removeValue(forKey: id) { return data }
        if let failure { throw failure }
        return try await withCheckedThrowingContinuation { cont in
            pending[id] = cont
        }
    }

    func fail(id: Int, error: Error) {
        if let waiter = pending.removeValue(forKey: id) {
            waiter.resume(throwing: error)
        }
    }

    func failAll(_ error: Error) {
        if failure == nil { failure = error }
        if let waiter = endpointWaiter {
            endpointWaiter = nil
            waiter.resume(throwing: error)
        }
        let waiters = pending
        pending.removeAll()
        for waiter in waiters.values {
            waiter.resume(throwing: error)
        }
    }
}

struct MCPClient: Sendable {
    private static let maxResponseBytes = 4 * 1024 * 1024
    let http: HTTPClient
    init(http: HTTPClient = .shared) { self.http = http }

    private func endpointURL(_ config: MCPServerConfig) throws -> URL {
        try Server.address(config.url, allowPath: true)
    }

    func testConnection(_ config: MCPServerConfig, token: String?) async throws -> MCPHealth {
        let url = try endpointURL(config)
        let initParams: [String: Any] = [
            "protocolVersion": "2025-03-26",
            "capabilities": [:] as [String: Any],
            "clientInfo": ["name": "WanDot-iOS", "version": AppBuildInfo.versionName],
        ]
        if config.transport == .sse {
            return try await withLegacySSESession(url: url, config: config, token: token) { postURL, bridge in
                let initReply = try await self.sseRPC(url: postURL, bridge: bridge, config: config, token: token,
                                                      id: 1, method: "initialize", params: initParams)
                let serverInfo = (initReply["serverInfo"] as? [String: Any])?["name"] as? String
                _ = try? await self.notify(url: postURL, config: config, token: token, sessionID: nil, method: "notifications/initialized")
                let toolsReply = try await self.sseRPC(url: postURL, bridge: bridge, config: config, token: token,
                                                       id: 2, method: "tools/list", params: [:])
                return MCPHealth(ok: true, message: nil, serverName: serverInfo,
                                 tools: Self.decodeTools(from: toolsReply), checkedAt: Date())
            }
        }
        let initReply = try await rpc(
            url: url, config: config, token: token, sessionID: nil, id: 1,
            method: "initialize", params: initParams
        )
        let sessionID = initReply.sessionID
        let serverInfo = (initReply.result["serverInfo"] as? [String: Any])?["name"] as? String
        _ = try? await notify(url: url, config: config, token: token, sessionID: sessionID, method: "notifications/initialized")
        let toolsReply = try await rpc(url: url, config: config, token: token, sessionID: sessionID, id: 2,
                                       method: "tools/list", params: [:])
        return MCPHealth(ok: true, message: nil, serverName: serverInfo,
                         tools: Self.decodeTools(from: toolsReply.result), checkedAt: Date())
    }

    struct ToolResult: Sendable {
        let text: String
        let isError: Bool
    }

    func callTool(_ config: MCPServerConfig, token: String?, name: String, arguments: [String: Any]) async throws -> ToolResult {
        let url = try endpointURL(config)
        let initParams: [String: Any] = [
            "protocolVersion": "2025-03-26",
            "capabilities": [:] as [String: Any],
            "clientInfo": ["name": "WanDot-iOS", "version": AppBuildInfo.versionName],
        ]
        if config.transport == .sse {
            return try await withLegacySSESession(url: url, config: config, token: token) { postURL, bridge in
                _ = try await self.sseRPC(url: postURL, bridge: bridge, config: config, token: token,
                                          id: 1, method: "initialize", params: initParams)
                _ = try? await self.notify(url: postURL, config: config, token: token, sessionID: nil, method: "notifications/initialized")
                let callReply = try await self.sseRPC(url: postURL, bridge: bridge, config: config, token: token,
                                                      id: 2, method: "tools/call",
                                                      params: ["name": name, "arguments": arguments])
                return Self.formatToolResult(callReply)
            }
        }
        let initReply = try await rpc(
            url: url, config: config, token: token, sessionID: nil, id: 1,
            method: "initialize", params: initParams
        )
        _ = try? await notify(url: url, config: config, token: token, sessionID: initReply.sessionID, method: "notifications/initialized")
        let callReply = try await rpc(
            url: url, config: config, token: token, sessionID: initReply.sessionID, id: 2,
            method: "tools/call",
            params: ["name": name, "arguments": arguments]
        )
        return Self.formatToolResult(callReply.result)
    }

    private static func decodeTools(from result: [String: Any]) -> [MCPToolInfo] {
        let rawTools = result["tools"] as? [[String: Any]] ?? []
        return rawTools.compactMap { row in
            guard let name = row["name"] as? String, !name.trimmed.isEmpty else { return nil }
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
        url: URL, config: MCPServerConfig, token: String?,
        body: @Sendable (URL, SSEBridge) async throws -> T
    ) async throws -> T {
        let timeoutSec = TimeInterval(max(10, min(180, config.timeoutSec)))
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = timeoutSec
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        for (k, v) in config.headers where !k.trimmed.isEmpty {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if let token, !token.trimmed.isEmpty {
            req.setValue("Bearer \(token.trimmed)", forHTTPHeaderField: "Authorization")
        }
        let bridge = SSEBridge()
        let session = http.urlSession
        let reader = Task {
            do {
                let (bytes, response) = try await session.bytes(for: req)
                try HTTPClient.check(response)
                var eventName = ""
                var dataLines: [String] = []
                var gotEndpoint = false
                func flush() async throws {
                    guard !dataLines.isEmpty else { eventName = ""; return }
                    let rawText = dataLines.joined(separator: "\n").trimmed
                    let currentEvent = eventName
                    eventName = ""
                    dataLines.removeAll()
                    guard !rawText.isEmpty, rawText != "[DONE]" else { return }
                    if currentEvent == "endpoint" || (!gotEndpoint && !rawText.hasPrefix("{")) {
                        let resolved = URL(string: rawText, relativeTo: url)?.absoluteURL.absoluteString ?? rawText
                        let safeURL = try Server.address(resolved, allowPath: true)
                        gotEndpoint = true
                        await bridge.deliverEndpoint(safeURL)
                        return
                    }
                    let data = Data(rawText.utf8)
                    guard data.count <= Self.maxResponseBytes else { throw HiError.limit }
                    if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let msgID = obj["id"] as? Int {
                        await bridge.deliverMessage(id: msgID, data: data)
                    }
                }
                for try await line in bytes.lines {
                    try Task.checkCancellation()
                    if line.isEmpty {
                        try await flush()
                    } else if line.hasPrefix("event:") {
                        eventName = String(line.dropFirst(6)).trimmed
                    } else if line.hasPrefix("data:") {
                        dataLines.append(String(line.dropFirst(5)).trimmed)
                    }
                }
                try await flush()
                await bridge.failAll(HiError.interrupted)
            } catch {
                await bridge.failAll(error)
            }
        }
        defer { reader.cancel() }
        let endpointTimer = Task {
            try? await Task.sleep(for: .seconds(timeoutSec))
            await bridge.failAll(HiError.network)
        }
        let postURL: URL
        do {
            postURL = try await bridge.waitForEndpoint()
            endpointTimer.cancel()
        } catch {
            endpointTimer.cancel()
            throw error
        }
        return try await body(postURL, bridge)
    }

    private func sseRPC(url: URL, bridge: SSEBridge, config: MCPServerConfig, token: String?,
                        id: Int, method: String, params: [String: Any]) async throws -> [String: Any] {
        let timeoutSec = TimeInterval(max(10, min(180, config.timeoutSec)))
        let req = try buildRequest(url: url, config: config, token: token, sessionID: nil,
                                   body: ["jsonrpc": "2.0", "id": id, "method": method, "params": params])
        let (data, response) = try await http.urlSession.data(for: req)
        try HTTPClient.check(response)
        guard data.count <= Self.maxResponseBytes else { throw HiError.limit }
        if !data.isEmpty,
           let payloadData = extractJSONPayload(from: data, expectedID: id),
           let obj = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any],
           obj["result"] != nil || obj["error"] != nil {
            if let err = obj["error"] as? [String: Any] {
                throw HiError.detail((err["message"] as? String) ?? "MCP server error")
            }
            guard let result = obj["result"] as? [String: Any] else { throw HiError.invalidResponse }
            return result
        }
        let timer = Task {
            try? await Task.sleep(for: .seconds(timeoutSec))
            await bridge.fail(id: id, error: HiError.network)
        }
        defer { timer.cancel() }
        let msgData = try await bridge.waitForMessage(id: id)
        guard msgData.count <= Self.maxResponseBytes,
              let obj = try JSONSerialization.jsonObject(with: msgData) as? [String: Any] else {
            throw HiError.invalidResponse
        }
        if let err = obj["error"] as? [String: Any] {
            throw HiError.detail((err["message"] as? String) ?? "MCP server error")
        }
        guard let result = obj["result"] as? [String: Any] else { throw HiError.invalidResponse }
        return result
    }

    private func buildRequest(url: URL, config: MCPServerConfig, token: String?, sessionID: String?, body: [String: Any]) throws -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = TimeInterval(max(10, min(180, config.timeoutSec)))
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        for (k, v) in config.headers where !k.trimmed.isEmpty {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if let token, !token.trimmed.isEmpty {
            req.setValue("Bearer \(token.trimmed)", forHTTPHeaderField: "Authorization")
        }
        if let sessionID, !sessionID.isEmpty {
            req.setValue(sessionID, forHTTPHeaderField: "Mcp-Session-Id")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        return req
    }

    private func notify(url: URL, config: MCPServerConfig, token: String?, sessionID: String?, method: String) async throws {
        let req = try buildRequest(url: url, config: config, token: token, sessionID: sessionID,
                                   body: ["jsonrpc": "2.0", "method": method])
        _ = try await http.urlSession.data(for: req)
    }

    private func rpc(url: URL, config: MCPServerConfig, token: String?, sessionID: String?,
                     id: Int, method: String, params: [String: Any]) async throws -> (result: [String: Any], sessionID: String?) {
        let req = try buildRequest(url: url, config: config, token: token, sessionID: sessionID,
                                   body: ["jsonrpc": "2.0", "id": id, "method": method, "params": params])
        let (data, response) = try await http.urlSession.data(for: req)
        try HTTPClient.check(response)
        guard data.count <= Self.maxResponseBytes else { throw HiError.limit }
        let httpResp = response as? HTTPURLResponse
        let nextSession = httpResp?.value(forHTTPHeaderField: "Mcp-Session-Id") ?? sessionID
        guard let payloadData = extractJSONPayload(from: data, expectedID: id),
              let obj = try JSONSerialization.jsonObject(with: payloadData) as? [String: Any] else {
            throw HiError.invalidResponse
        }
        if let err = obj["error"] as? [String: Any] {
            throw HiError.detail((err["message"] as? String) ?? "MCP server error")
        }
        guard let result = obj["result"] as? [String: Any] else {
            throw HiError.invalidResponse
        }
        return (result, nextSession)
    }

    private func extractJSONPayload(from data: Data, expectedID: Int) -> Data? {
        guard !data.isEmpty else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        guard text.contains("data:") else { return data }
        var fallback: Data?
        for line in text.components(separatedBy: .newlines) {
            guard line.hasPrefix("data:") else { continue }
            let piece = String(line.dropFirst(5)).trimmed
            guard piece != "[DONE]", !piece.isEmpty else { continue }
            let chunk = Data(piece.utf8)
            guard let obj = try? JSONSerialization.jsonObject(with: chunk) as? [String: Any] else { continue }
            if let msgID = obj["id"] as? Int, msgID == expectedID {
                return chunk
            }
            if obj["result"] != nil || obj["error"] != nil {
                fallback = chunk
            }
        }
        return fallback ?? data
    }
}
