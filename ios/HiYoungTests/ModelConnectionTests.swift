import Foundation
import UIKit
import XCTest
@testable import WanDot

private enum StubReply: @unchecked Sendable {
    case http(Int, Data)
    case failure(URLError)
}

/// Answers every request of one URLSession from a closure, leaving the simulator's network untouched.
private final class StubTransport: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: (@Sendable (URLRequest, Data?) -> StubReply)?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let body = request.httpBody ?? Self.read(request.httpBodyStream)
        switch Self.handler?(request, body) ?? .failure(URLError(.notConnectedToInternet)) {
        case .http(let status, let data):
            let response = HTTPURLResponse(url: request.url ?? URL(string: "https://stub.invalid")!, statusCode: status,
                                           httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json", "x-encrypted-param": "fixture-media"])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let error):
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    private static func read(_ stream: InputStream?) -> Data? {
        guard let stream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }
}

private let pongReply = #"{"jsonrpc":"2.0","id":2,"result":{"content":[{"type":"text","text":"pong"}]}}"#

private struct RecordedRequest: Equatable {
    let method: String
    let url: String
    let headers: [String: String]
    let body: String
}

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [RecordedRequest] = []

    var requests: [RecordedRequest] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        items.removeAll()
    }

    func record(_ request: URLRequest, body: Data?) {
        let item = RecordedRequest(method: request.httpMethod ?? "", url: request.url?.absoluteString ?? "",
                                   headers: request.allHTTPHeaderFields ?? [:],
                                   body: String(decoding: body ?? Data(), as: UTF8.self))
        lock.lock()
        defer { lock.unlock() }
        items.append(item)
    }
}

/// Personal model connection test, profile names and MCP custom headers: validation, where secrets
/// live, and that a saved secret never follows a changed server origin.
final class ModelConnectionTests: XCTestCase {
    private let recorder = Recorder()

    override func tearDown() {
        StubTransport.handler = nil
        super.tearDown()
    }

    private func stubAPI() -> HarnessAPI {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubTransport.self]
        return HarnessAPI(http: HTTPClient(configuration: configuration))
    }

    private func chatStub(status: Int = 200,
                          body: String = #"{"choices":[{"message":{"role":"assistant","content":"OK"}}]}"#) {
        let recorder = self.recorder
        StubTransport.handler = { request, data in
            recorder.record(request, body: data)
            return .http(status, Data(body.utf8))
        }
    }

    /// A Streamable HTTP server. `initialize` answers with its capabilities, `tools/list` with a
    /// one-tool list and `tools/call` with a plain-text result. `listReply` replaces the tool list,
    /// e.g. with a JSON-RPC error.
    private func mcpStub(listReply: String? = nil) {
        let recorder = self.recorder
        StubTransport.handler = { request, data in
            recorder.record(request, body: data)
            let message = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            switch message?["method"] as? String {
            case "initialize":
                return .http(200, Data(#"{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"2025-03-26","capabilities":{},"serverInfo":{"name":"Stub","version":"1"}}}"#.utf8))
            case "tools/list":
                if let listReply { return .http(200, Data(listReply.utf8)) }
                return .http(200, Data(#"{"jsonrpc":"2.0","id":2,"result":{"tools":[{"name":"echo","description":"Echo","inputSchema":{"type":"object"}}]}}"#.utf8))
            case "tools/call":
                return .http(200, Data(pongReply.utf8))
            default:
                return .http(202, Data())
            }
        }
    }

    @MainActor
    private func makeStore() -> (app: AppStore, root: URL, keys: Keychain) {
        let root = URL.temporaryDirectory.appending(path: "ModelConnection-" + Identifier.make())
        let keys = Keychain(service: "ModelConnection." + Identifier.make())
        return (AppStore(directory: root, keychain: keys, api: stubAPI()), root, keys)
    }

    private func cleanUp(_ root: URL, _ keys: Keychain) {
        for key in ["personal", "personal_profiles", "mcp_tokens", "mcp_headers"] { try? keys.remove(key) }
        try? FileManager.default.removeItem(at: root)
    }

    // MARK: - Header validation

    func testHeaderValidationAcceptsTokensAndRejectsUnsafeInput() throws {
        let valid = try MCPHTTPHeader.resolve([
            MCPHeaderField(name: " X-Api-Key ", value: " abc "),
            MCPHeaderField(name: "x-trace-id", value: "1 2\t3"),
            MCPHeaderField(name: "", value: ""), // never filled in: skipped
        ])
        XCTAssertEqual(valid, ["X-Api-Key": "abc", "x-trace-id": "1 2\t3"])

        func failure(_ fields: [MCPHeaderField]) -> MCPHTTPHeader.Failure? {
            do { _ = try MCPHTTPHeader.resolve(fields); return nil }
            catch let failure as MCPHTTPHeader.Failure { return failure }
            catch { return nil }
        }

        XCTAssertEqual(failure([MCPHeaderField(name: "", value: "v")]), .emptyName)
        XCTAssertEqual(failure([MCPHeaderField(name: "X-Api-Key", value: "  ")]), .emptyValue("X-Api-Key"))
        for name in ["X Api Key", "X-Api-Key:", "名称", "(x)", "a\u{0}b", String(repeating: "a", count: 129)] {
            XCTAssertEqual(failure([MCPHeaderField(name: name, value: "v")]), .invalidName(name.trimmed), "name: \(name.debugDescription)")
        }
        for name in ["Authorization", "authorization", "Host", "Content-Type", "Mcp-Session-Id", "CONTENT-LENGTH"] {
            XCTAssertEqual(failure([MCPHeaderField(name: name, value: "v")]), .reserved(name), "reserved: \(name)")
        }
        XCTAssertEqual(failure([MCPHeaderField(name: "X-A", value: "1"), MCPHeaderField(name: "x-a", value: "2")]), .duplicate("x-a"))

        for value in ["a\r\nX-Injected: 1", "a\nb", "a\rb", "值", "emoji 🙂", "a\u{0}b", "a\u{7F}b", String(repeating: "v", count: 4_097)] {
            XCTAssertEqual(failure([MCPHeaderField(name: "X-Api-Key", value: value)]), .invalidValue("X-Api-Key"),
                           "value: \(value.debugDescription)")
        }

        // A message names the header but never repeats what was typed into its value.
        let secret = "secret-value-123"
        let rejected = failure([MCPHeaderField(name: "X-Api-Key", value: secret + "\r\nX-Injected: 1")])
        XCTAssertEqual(rejected, .invalidValue("X-Api-Key"))
        XCTAssertEqual(rejected?.message.contains(secret), false)
        XCTAssertEqual(rejected?.message.contains("X-Api-Key"), true)

        let many = (1...17).map { MCPHeaderField(name: "X-\($0)", value: "v") }
        XCTAssertEqual(failure(many), .tooMany)
        XCTAssertNoThrow(try MCPHTTPHeader.resolve((1...16).map { MCPHeaderField(name: "X-\($0)", value: "v") }))

        XCTAssertEqual(try MCPHTTPHeader.checked(["X-B": "2", "X-A": "1"]), ["X-A": "1", "X-B": "2"])
        XCTAssertThrowsError(try MCPHTTPHeader.checked(["X-A": "1", "x-a": "2"]))
        XCTAssertThrowsError(try MCPHTTPHeader.checked(["Host": "evil.example"]))
        XCTAssertThrowsError(try MCPHTTPHeader.checked(["X-A": "bad\r\nvalue"]))
        XCTAssertFalse(MCPHTTPHeader.isValidValue(""))
        XCTAssertFalse(MCPHTTPHeader.isValidName(" "))
    }

    func testCredentialOriginIgnoresThePathButNotSchemeHostOrPort() {
        XCTAssertEqual(CredentialOrigin.of("https://EXAMPLE.org:443/v1/"), CredentialOrigin.of("https://example.org/v2"))
        XCTAssertTrue(CredentialOrigin.isSameOrigin("https://example.org/a", "https://example.org/b"))
        XCTAssertFalse(CredentialOrigin.isSameOrigin("https://example.org/a", "https://example.org:8443/a"))
        XCTAssertFalse(CredentialOrigin.isSameOrigin("https://example.org/a", "https://other.example.org/a"))
        XCTAssertFalse(CredentialOrigin.isSameOrigin("https://example.org/a", "not an address"))
        XCTAssertNil(CredentialOrigin.of(""))
    }

    // MARK: - MCP client

    func testMCPRejectsMismatchedRepliesAndMalformedTools() async throws {
        let client = MCPClient(http: stubAPI().http)
        let server = MCPServerConfig(name: "Gateway", url: "https://mcp.example.org/mcp")
        for text in [#"{"jsonrpc":"2.0","id":99,"result":{"tools":[]}}"#,
                     #"data: {"jsonrpc":"2.0","id":1,"result":{"tools":[]}}"#,
                     #"{"jsonrpc":"2.0","id":2,"result":{}}"#] {
            mcpStub(listReply: text)
            do {
                _ = try await client.testConnection(server, token: nil)
                XCTFail("A valid response for tools/list is required")
            } catch HiError.invalidResponse {}
        }
    }

    func testMCPClientSendsOnlyValidatedHeaderValuesFromSecrets() async throws {
        mcpStub()
        let client = MCPClient(http: stubAPI().http)
        var server = MCPServerConfig(name: "Gateway", url: "https://mcp.example.org/mcp")
        // A value an older build left inside the config must never reach the wire.
        server.headers = ["X-Legacy": "plaintext-legacy-value"]

        let health = try await client.testConnection(server, token: "tok", headers: ["X-Api-Key": "header-secret"])
        XCTAssertTrue(health.ok)
        XCTAssertEqual(health.serverName, "Stub")
        XCTAssertEqual(health.tools.map(\.name), ["echo"])
        XCTAssertEqual(recorder.requests.map(\.method), ["POST", "POST", "POST"])
        for request in recorder.requests {
            XCTAssertEqual(request.url, "https://mcp.example.org/mcp")
            XCTAssertEqual(request.headers["X-Api-Key"], "header-secret")
            XCTAssertEqual(request.headers["Authorization"], "Bearer tok")
            XCTAssertEqual(request.headers["Content-Type"], "application/json")
            XCTAssertNil(request.headers["X-Legacy"])
        }
        // The wire format is unchanged: initialize, the initialized notification, then the tool list.
        func message(_ index: Int) throws -> [String: Any] {
            let data = Data(recorder.requests[index].body.utf8)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
        let parameters = try XCTUnwrap(message(0)["params"] as? [String: Any])
        XCTAssertEqual(parameters["protocolVersion"] as? String, "2025-03-26")
        XCTAssertEqual((parameters["clientInfo"] as? [String: Any])?["name"] as? String, "WanDot-iOS")
        let notification = try message(1)
        XCTAssertEqual(notification["method"] as? String, "notifications/initialized")
        XCTAssertNil(notification["params"])
        XCTAssertNil(notification["id"])
        let list = try message(2)
        XCTAssertEqual(list["method"] as? String, "tools/list")
        XCTAssertTrue((list["params"] as? [String: Any])?.isEmpty == true)

        recorder.reset()
        let result = try await client.callTool(server, token: "tok", headers: ["X-Api-Key": "header-secret"],
                                               name: "echo", arguments: ["text": "hi"])
        XCTAssertEqual(result.text, "pong")
        XCTAssertFalse(result.isError)
        let call = try message(2)
        XCTAssertEqual(call["method"] as? String, "tools/call")
        let params = try XCTUnwrap(call["params"] as? [String: Any])
        XCTAssertEqual(params["arguments"] as? [String: String], ["text": "hi"])
        XCTAssertEqual(params["name"] as? String, "echo")

        // Reserved, malformed or duplicated headers are rejected before anything is sent.
        recorder.reset()
        let rejected: [[String: String]] = [
            ["Host": "evil.example"], ["Authorization": "Bearer x"], ["X-Api-Key": "bad\r\nvalue"], ["X-A": "1", "x-a": "2"],
        ]
        for headers in rejected {
            do {
                _ = try await client.testConnection(server, token: "tok", headers: headers)
                XCTFail("Headers \(headers.keys.sorted()) must be rejected")
            } catch {
                let message = HiError.message(error)
                XCTAssertTrue(message.range(of: headers.keys.sorted()[0], options: .caseInsensitive) != nil, message)
                XCTAssertFalse(message.contains("bad\r\nvalue"))
            }
        }
        XCTAssertTrue(recorder.requests.isEmpty)
    }

    // MARK: - Where MCP secrets live

    @MainActor
    func testMCPHeaderValuesStayInKeychainAndOutOfWorkspaceBackupAndDiagnostics() async throws {
        let (app, root, keys) = makeStore()
        defer { cleanUp(root, keys) }
        mcpStub()
        let server = MCPServerConfig(name: "Gateway", url: "https://mcp.example.org/mcp")
        try app.saveMCPServer(server, token: "token-secret", headers: ["X-Api-Key": "header-secret"], retest: false)

        // The workspace keeps the header names; the Keychain alone holds the values.
        XCTAssertEqual(app.workspace.mcpServers.first?.headers, ["X-Api-Key": ""])
        XCTAssertEqual(app.mcpHeaderValues[server.id], ["X-Api-Key": "header-secret"])
        XCTAssertEqual(app.mcpTokens[server.id], "token-secret")
        let onDisk = try String(decoding: Data(contentsOf: app.workspaceFileURL), as: UTF8.self)
        XCTAssertTrue(onDisk.contains("X-Api-Key"))
        XCTAssertFalse(onDisk.contains("header-secret"))
        XCTAssertFalse(onDisk.contains("token-secret"))
        XCTAssertEqual(try keys.read([String: [String: String]].self, key: "mcp_headers")?[server.id], ["X-Api-Key": "header-secret"])

        let (plain, _) = try BackupService.exportArchive(app: app, includeSecrets: false)
        for (_, bytes) in try ZipArchive.decode(plain) {
            let text = String(decoding: bytes, as: UTF8.self)
            XCTAssertFalse(text.contains("header-secret"))
            XCTAssertFalse(text.contains("token-secret"))
        }
        let (withSecrets, _) = try BackupService.exportArchive(app: app, includeSecrets: true)
        let entries = try ZipArchive.decode(withSecrets)
        XCTAssertTrue(String(decoding: entries["mcp_headers.json"] ?? Data(), as: UTF8.self).contains("header-secret"))

        let report = Diagnostics.collect(app: app)
        XCTAssertFalse(report.contains("header-secret"))
        XCTAssertFalse(report.contains("token-secret"))

        let (target, targetRoot, targetKeys) = makeStore()
        defer { cleanUp(targetRoot, targetKeys) }
        target.start()
        let other = MCPServerConfig(name: "Other", url: "https://other.example.org/mcp")
        try target.saveMCPServer(other, token: "other-token", headers: ["X-Other": "other-secret"], retest: false)

        // An archive without secrets brings none in, and the values of servers it drops are forgotten.
        _ = try await BackupService.restore(plain, mode: .replace, into: target)
        XCTAssertNil(target.mcpHeaderValues[server.id])
        XCTAssertNil(target.mcpTokens[server.id])
        XCTAssertNil(target.mcpHeaderValues[other.id])
        XCTAssertNil(target.mcpTokens[other.id])

        _ = try await BackupService.restore(withSecrets, mode: .replace, into: target)
        XCTAssertEqual(target.mcpHeaderValues[server.id], ["X-Api-Key": "header-secret"])
        XCTAssertEqual(target.mcpTokens[server.id], "token-secret")
        XCTAssertEqual(target.workspace.mcpServers.first?.headers, ["X-Api-Key": ""])
        XCTAssertEqual(try targetKeys.read([String: [String: String]].self, key: "mcp_headers")?[server.id],
                       ["X-Api-Key": "header-secret"])
    }

    @MainActor
    func testMCPSecretsDoNotFollowAServerToAnotherOrigin() throws {
        let (app, root, keys) = makeStore()
        defer { cleanUp(root, keys) }
        let first = MCPServerConfig(name: "Gateway", url: "https://one.example.org/mcp")
        try app.saveMCPServer(first, token: "token-secret", headers: ["X-Api-Key": "header-secret"], retest: false)

        // Another path on the same origin is the same server.
        var edited = first
        edited.url = "https://one.example.org/v2/mcp"
        try app.saveMCPServer(edited, token: "token-secret", headers: ["X-Api-Key": "header-secret"], retest: false)
        XCTAssertEqual(app.mcpTokens[first.id], "token-secret")
        XCTAssertEqual(app.mcpHeaderValues[first.id], ["X-Api-Key": "header-secret"])

        // A non-secret change leaves the stored values alone even if the caller sends none.
        edited.allowedTools = ["echo"]
        try app.saveMCPServer(edited, token: nil, retest: false)
        XCTAssertEqual(app.mcpHeaderValues[first.id], ["X-Api-Key": "header-secret"])
        XCTAssertEqual(app.workspace.mcpServers.first?.headers, ["X-Api-Key": ""])

        // A new host: the old secrets are dropped, even when the editor still submits them unchanged.
        edited.url = "https://two.example.org/mcp"
        try app.saveMCPServer(edited, token: "token-secret", headers: ["X-Api-Key": "header-secret"], retest: false)
        XCTAssertNil(app.mcpTokens[first.id])
        XCTAssertNil(app.mcpHeaderValues[first.id])
        XCTAssertEqual(app.workspace.mcpServers.first?.headers, [:])
        XCTAssertNil(try keys.read([String: String].self, key: "mcp_tokens")?[first.id])

        // Entered again for the new host: kept.
        try app.saveMCPServer(edited, token: "token-secret", headers: ["X-Api-Key": "header-secret"],
                              secretsReentered: true, retest: false)
        XCTAssertEqual(app.mcpTokens[first.id], "token-secret")
        XCTAssertEqual(app.mcpHeaderValues[first.id], ["X-Api-Key": "header-secret"])

        // Invalid values change nothing.
        let before = app.mcpHeaderValues
        XCTAssertThrowsError(try app.saveMCPServer(edited, token: "t", headers: ["X-Api-Key": "bad\r\nvalue"], retest: false))
        XCTAssertThrowsError(try app.saveMCPServer(edited, token: "t", headers: ["Host": "x"], retest: false))
        XCTAssertEqual(app.mcpHeaderValues, before)

        try app.deleteMCPServer(id: first.id)
        XCTAssertNil(try keys.read([String: [String: String]].self, key: "mcp_headers")?[first.id])
        XCTAssertNil(try keys.read([String: String].self, key: "mcp_tokens")?[first.id])
    }

    @MainActor
    func testFailedMCPMoveCannotRebindCredentialsOrReuseOldTools() async throws {
        let (app, root, keys) = makeStore()
        defer { cleanUp(root, keys) }
        mcpStub()
        let server = MCPServerConfig(name: "Gateway", url: "https://one.example.org/mcp")
        try app.saveMCPServer(server, token: "first", headers: ["X-Key": "a"], retest: false)
        await app.testMCPServer(server.id)
        XCTAssertEqual(app.boundMCPTools().count, 1)
        var moved = server
        moved.url = "https://two.example.org/mcp"
        app.libraryWritable = false
        XCTAssertThrowsError(try app.saveMCPServer(moved, token: "second", headers: ["X-Key": "b"], secretsReentered: true, retest: false))
        XCTAssertEqual(app.workspace.mcpServers.first?.url, server.url)
        XCTAssertEqual(try keys.read([String: String].self, key: "mcp_tokens")?[server.id], "first")
        XCTAssertEqual(try keys.read([String: [String: String]].self, key: "mcp_headers")?[server.id], ["X-Key": "a"])
        app.libraryWritable = true
        try app.saveMCPServer(moved, token: "second", headers: ["X-Key": "b"], secretsReentered: true, retest: false)
        XCTAssertTrue(app.boundMCPTools().isEmpty)
    }

    @MainActor
    func testLegacyPlaintextHeaderValuesMoveIntoTheKeychainOnLaunch() throws {
        let (app, root, keys) = makeStore()
        defer { cleanUp(root, keys) }
        var server = MCPServerConfig(id: "legacyserver0000000000000000000001", name: "Legacy", url: "https://legacy.example.org/mcp")
        server.headers = ["X-Api-Key": "legacy-secret", "X-Bad": "bad\r\nvalue", "X-Dup": "a", "x-dup": "b"]
        var legacy = WorkspaceSnapshot()
        legacy.mcpServers = [server]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try encoder.encode(legacy).write(to: root.appending(path: "workspace.json"))

        app.start()
        // The valid value moved into the Keychain. The invalid one and the duplicate were dropped
        // instead of being sent, so what remains can always be saved again.
        XCTAssertEqual(app.mcpHeaderValues[server.id], ["X-Api-Key": "legacy-secret", "X-Dup": "a"])
        XCTAssertEqual(app.workspace.mcpServers.first?.headers, ["X-Api-Key": "", "X-Dup": ""])
        let onDisk = try String(decoding: Data(contentsOf: app.workspaceFileURL), as: UTF8.self)
        XCTAssertFalse(onDisk.contains("legacy-secret"))
        XCTAssertEqual(try keys.read([String: [String: String]].self, key: "mcp_headers")?[server.id],
                       ["X-Api-Key": "legacy-secret", "X-Dup": "a"])
    }

    @MainActor
    func testRestoredHeaderValuesAreSanitizedBeforeUse() async throws {
        let (app, root, keys) = makeStore()
        defer { cleanUp(root, keys) }
        mcpStub()
        let server = MCPServerConfig(id: "restored00000000000000000000001", name: "Restored", url: "https://restored.example.org/mcp")
        var snapshot = WorkspaceSnapshot()
        snapshot.mcpServers = [server]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let manifest = BackupManifest(formatVersion: BackupService.currentFormatVersion, appVersion: "test", exportedAt: Date(),
                                      threadCount: 0, memoryCount: 0, skillCount: 0, planCount: 0, projectCount: 0,
                                      attachmentCount: 0, includesSecrets: true)
        let values: [String: [String: String]] = [server.id: ["X-Keep": "kept", "Host": "evil", "X-A": "1", "x-a": "2", "X-Bad": "bad\r\nvalue"]]
        let archive = try ZipArchive.encode([
            "manifest.json": try encoder.encode(manifest),
            "guest_library.json": try encoder.encode(Library()),
            "workspace.json": try encoder.encode(snapshot),
            "mcp_headers.json": try JSONSerialization.data(withJSONObject: values),
        ])

        app.start()
        _ = try await BackupService.restore(archive, mode: .replace, into: app)
        XCTAssertEqual(app.mcpHeaderValues[server.id], ["X-A": "1", "X-Keep": "kept"])
        XCTAssertEqual(app.workspace.mcpServers.first?.headers, ["X-A": "", "X-Keep": ""])
        try app.saveMCPServer(try XCTUnwrap(app.workspace.mcpServers.first), token: nil, retest: false)
        XCTAssertEqual(app.mcpHeaderValues[server.id], ["X-A": "1", "X-Keep": "kept"])
    }

    @MainActor
    func testMergedHeaderValuesOnlyFollowServersThatDidNotMove() async throws {
        let (source, sourceRoot, sourceKeys) = makeStore()
        defer { cleanUp(sourceRoot, sourceKeys) }
        mcpStub()
        let stable = MCPServerConfig(name: "Stable", url: "https://stable.example.org/mcp")
        let moved = MCPServerConfig(name: "Moved", url: "https://old.example.org/mcp")
        let added = MCPServerConfig(name: "Added", url: "https://added.example.org/mcp")
        for server in [stable, moved, added] {
            try source.saveMCPServer(server, token: "token", headers: ["X-Api-Key": "value"], retest: false)
        }
        let (archive, _) = try BackupService.exportArchive(app: source, includeSecrets: true)

        // The target already has two of the servers, and one of them now points somewhere else.
        let (target, targetRoot, targetKeys) = makeStore()
        defer { cleanUp(targetRoot, targetKeys) }
        target.start()
        try target.saveMCPServer(stable, token: nil, retest: false)
        var relocated = moved
        relocated.url = "https://new.example.org/mcp"
        try target.saveMCPServer(relocated, token: nil, retest: false)

        _ = try await BackupService.restore(archive, mode: .merge, into: target)
        XCTAssertEqual(target.mcpHeaderValues[stable.id], ["X-Api-Key": "value"])
        XCTAssertEqual(target.mcpHeaderValues[added.id], ["X-Api-Key": "value"])
        XCTAssertNil(target.mcpHeaderValues[moved.id], "A value archived for another origin must not be attached")
        XCTAssertNil(target.mcpTokens[moved.id])
        XCTAssertEqual(target.mcpTokens[added.id], "token")
        let plain = try BackupService.exportArchive(app: target, includeSecrets: false).data
        _ = try await BackupService.restore(plain, mode: .replace, into: source)
        XCTAssertNil(source.mcpTokens[moved.id])
        XCTAssertNil(source.mcpHeaderValues[moved.id])
        XCTAssertEqual(source.mcpTokens[stable.id], "token")
        XCTAssertEqual(target.workspace.mcpServers.count, 3)
    }

    @MainActor
    func testBoundToolsCarryHeaderValuesToToolCalls() async throws {
        let (app, root, keys) = makeStore()
        defer { cleanUp(root, keys) }
        mcpStub()
        let server = MCPServerConfig(name: "Gateway", url: "https://mcp.example.org/mcp")
        try app.saveMCPServer(server, token: "tok", headers: ["X-Api-Key": "header-secret"], retest: false)
        await app.testMCPServer(server.id)
        let bound = try XCTUnwrap(app.boundMCPTools().first)
        XCTAssertEqual(bound.tool.name, "echo")
        XCTAssertEqual(bound.headers, ["X-Api-Key": "header-secret"])

        recorder.reset()
        let client = MCPClient(http: app.api.http)
        let text = try await client.callTool(bound.server, token: bound.token, headers: bound.headers,
                                             name: bound.tool.name, arguments: ["text": "ping"])
        XCTAssertEqual(text.text, "pong")
        XCTAssertFalse(text.isError)
        XCTAssertEqual(recorder.requests.count, 3)
        XCTAssertTrue(recorder.requests.allSatisfy {
            $0.headers["X-Api-Key"] == "header-secret" && $0.headers["Authorization"] == "Bearer tok"
        })
    }

    // MARK: - Personal model connection test

    @MainActor
    func testPersonalConnectionTestUsesUnsavedValuesAndSavesNothing() async throws {
        let (app, root, keys) = makeStore()
        defer { cleanUp(root, keys) }
        chatStub()
        let result = await app.testPersonalConnection(
            PersonalModelDraft(base: "https://EXAMPLE.org:443/v1/", model: " probe-model ", key: " typed-key ")
        )
        XCTAssertTrue(result.ok, result.message)
        XCTAssertNil(app.personal)
        XCTAssertTrue(app.personalProfiles.isEmpty)

        let request = try XCTUnwrap(recorder.requests.first)
        XCTAssertEqual(recorder.requests.count, 1)
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.url, "https://example.org/v1/chat/completions")
        XCTAssertEqual(request.headers["Authorization"], "Bearer typed-key")
        XCTAssertEqual(request.headers["Content-Type"], "application/json")
        XCTAssertTrue(request.body.contains(#""model":"probe-model""#))
        XCTAssertTrue(request.body.contains(#""stream":false"#))

        let cases: [(status: Int, body: String, shows: String)] = [
            (401, "", "401"), (404, "", "404"), (429, "", "429"), (503, "", "503"), (200, "not json", ""),
        ]
        for sample in cases {
            chatStub(status: sample.status, body: sample.body)
            let outcome = await app.testPersonalConnection(PersonalModelDraft(base: "https://api.example.org/v1", model: "m", key: "k"))
            XCTAssertFalse(outcome.ok, "HTTP \(sample.status)")
            if !sample.shows.isEmpty { XCTAssertTrue(outcome.message.contains(sample.shows), outcome.message) }
        }

        // Invalid input never reaches the network.
        recorder.reset()
        let invalid = [
            PersonalModelDraft(base: "http://api.example.org/v1", model: "m", key: "k"),
            PersonalModelDraft(base: "https://api.example.org/v1", model: "  ", key: "k"),
            PersonalModelDraft(base: "https://api.example.org/v1", model: "m", key: "bad key\n"),
        ]
        for draft in invalid {
            let outcome = await app.testPersonalConnection(draft)
            XCTAssertFalse(outcome.ok)
        }
        XCTAssertTrue(recorder.requests.isEmpty)

        let recorder = self.recorder
        StubTransport.handler = { request, data in
            recorder.record(request, body: data)
            return .failure(URLError(.notConnectedToInternet))
        }
        let offline = await app.testPersonalConnection(PersonalModelDraft(base: "https://api.example.org/v1", model: "m", key: "k"))
        XCTAssertFalse(offline.ok)
    }

    @MainActor
    func testSavedPersonalKeyNeverTravelsToAnotherOrigin() async throws {
        let (app, root, keys) = makeStore()
        defer { cleanUp(root, keys) }
        try app.configurePersonal(base: "https://one.example.org/v1", name: "m", key: "saved-key", vision: false)
        chatStub()
        recorder.reset()

        let moved = PersonalModelDraft(base: "https://two.example.org/v1", model: "m", key: "saved-key")
        let refused = await app.testPersonalConnection(moved)
        XCTAssertFalse(refused.ok)
        XCTAssertTrue(recorder.requests.isEmpty, "Nothing may leave the device for a changed host")

        let otherPort = await app.testPersonalConnection(PersonalModelDraft(base: "https://one.example.org:8443/v1", model: "m", key: "saved-key"))
        XCTAssertFalse(otherPort.ok)
        XCTAssertTrue(recorder.requests.isEmpty)

        // The same origin with another path is still the same server.
        let sameOrigin = await app.testPersonalConnection(PersonalModelDraft(base: "https://one.example.org/v2", model: "m", key: "saved-key"))
        XCTAssertTrue(sameOrigin.ok, sameOrigin.message)
        XCTAssertEqual(recorder.requests.map(\.url), ["https://one.example.org/v2/chat/completions"])

        // Typing the key again is an explicit choice for the new host.
        let retyped = await app.testPersonalConnection(PersonalModelDraft(base: "https://two.example.org/v1", model: "m", key: "saved-key",
                                                                           keyWasReentered: true))
        XCTAssertTrue(retyped.ok, retyped.message)
        XCTAssertEqual(recorder.requests.last?.url, "https://two.example.org/v1/chat/completions")

        // Saving re-binds a stored key only when it was entered again.
        XCTAssertThrowsError(try app.configurePersonal(moved))
        XCTAssertEqual(app.personal?.base.host(), "one.example.org")
        try app.configurePersonal(PersonalModelDraft(base: "https://two.example.org/v1", model: "m", key: "saved-key", keyWasReentered: true))
        XCTAssertEqual(app.personal?.base.host(), "two.example.org")

        // A key that was never stored is free to be used anywhere.
        let fresh = await app.testPersonalConnection(PersonalModelDraft(base: "https://three.example.org/v1", model: "m", key: "brand-new-key"))
        XCTAssertTrue(fresh.ok, fresh.message)
    }

    @MainActor
    func testMessagesNeverRepeatSecrets() async throws {
        let (app, root, keys) = makeStore()
        defer { cleanUp(root, keys) }
        let key = "echo-key-123456"
        chatStub(status: 400, body: #"{"error":{"message":"Incorrect API key provided: echo-key-123456"}}"#)
        let result = await app.testPersonalConnection(PersonalModelDraft(base: "https://api.example.org/v1", model: "m", key: key))
        XCTAssertFalse(result.ok)
        XCTAssertTrue(result.message.contains("400"), result.message)
        XCTAssertTrue(result.message.contains("Incorrect API key provided"), result.message)
        XCTAssertFalse(result.message.contains(key), result.message)

        // An MCP server may echo what it was sent inside its JSON-RPC error.
        mcpStub(listReply: #"{"jsonrpc":"2.0","id":2,"error":{"message":"denied for token mcp-token-9876"}}"#)
        let server = MCPServerConfig(name: "Gateway", url: "https://mcp.example.org/mcp")
        try app.saveMCPServer(server, token: "mcp-token-9876", headers: ["X-Api-Key": "mcp-header-5555"], retest: false)
        await app.testMCPServer(server.id)
        let health = try XCTUnwrap(app.mcpHealth[server.id])
        XCTAssertFalse(health.ok)
        XCTAssertEqual(health.message, "denied for token <redacted>")

        XCTAssertEqual(SecretScrub.remove("x mcp-header-5555 y", secrets: ["", " ", "mcp-header-5555"]), "x <redacted> y")
    }

    // MARK: - Profile names

    @MainActor
    func testProfileNameIsEditableAndPersisted() throws {
        let (app, root, keys) = makeStore()
        defer { cleanUp(root, keys) }
        try app.configurePersonal(PersonalModelDraft(base: "https://api.example.org/v1", model: "m1", key: "k1",
                                                      profileName: "  My\n gateway  "))
        let id = try XCTUnwrap(app.personalProfiles.first?.id)
        XCTAssertEqual(app.personalProfiles.first?.name, "My gateway")

        // Without a typed name a profile is listed under its server host.
        try app.configurePersonal(base: "https://other.example.org/v1", name: "m2", key: "k2", vision: false)
        XCTAssertEqual(app.personalProfiles.first { $0.model == "m2" }?.name, "other.example.org")

        // Saving again without a name keeps the custom one.
        try app.configurePersonal(PersonalModelDraft(base: "https://api.example.org/v1", model: "m1", key: "k1"))
        XCTAssertEqual(app.personalProfiles.first { $0.id == id }?.name, "My gateway")

        XCTAssertTrue(app.renamePersonalProfile(id: id, to: "  Work  "))
        XCTAssertEqual(app.personalProfiles.first { $0.id == id }?.name, "Work")
        let saved = try XCTUnwrap(keys.read([PersonalProviderProfile].self, key: "personal_profiles"))
        XCTAssertEqual(saved.first { $0.id == id }?.name, "Work")

        XCTAssertTrue(app.renamePersonalProfile(id: id, to: String(repeating: "名", count: 60)))
        XCTAssertEqual(app.personalProfiles.first { $0.id == id }?.name.count, PersonalProfileName.maxLength)

        XCTAssertFalse(app.renamePersonalProfile(id: id, to: "   "), "A blank name must not replace the current one")
        XCTAssertEqual(app.personalProfiles.first { $0.id == id }?.name.count, PersonalProfileName.maxLength)
        XCTAssertFalse(app.renamePersonalProfile(id: "missing", to: "x"))

        // Reloading from the same Keychain shows the persisted names.
        let restored = AppStore(directory: root, keychain: keys, api: stubAPI())
        restored.start()
        XCTAssertEqual(restored.personalProfiles.first { $0.id == id }?.name.count, PersonalProfileName.maxLength)
    }
}

// The bot and model share the same isolated URLProtocol. Nothing leaves the simulator.
extension ModelConnectionTests {
    @MainActor func testTelegramPairingToModelReplyAndUnbind() async throws {
        let (app, root, keys) = makeStore()
        try app.guestVault.prepare()
        let link = ChannelLink(platform: .telegram, app: app)
        defer { link.unbind(); cleanUp(root, keys) }
        let token = "123456:" + String(repeating: "Z", count: 24)
        let recorder = self.recorder
        let script = Recorder()
        StubTransport.handler = { request, data in
            recorder.record(request, body: data)
            let reply: String
            switch request.url?.lastPathComponent {
            case "getMe": reply = #"{"ok":true,"result":{"is_bot":true,"id":12,"username":"sample_bot"}}"#
            case "getWebhookInfo": reply = #"{"ok":true,"result":{"url":""}}"#
            case "getUpdates":
                let code = script.requests.first?.body ?? ""
                if code.isEmpty { reply = #"{"ok":true,"result":[]}"# }
                else {
                    // Return duplicates on every poll, plus an unpaired sender and a group post.
                    let messages: [ChannelJSON] = [(1, 42, code), (2, 43, "stranger"), (3, 42, "Hello model"), (4, 42, "@sample_bot group")].map { n, user, text in
                        ["update_id": n, "message": ["from": ["id": user], "chat": ["type": n == 4 ? "group" : "private", "id": user], "text": text]]
                    }
                    return .http(200, try! JSONSerialization.data(withJSONObject: ["ok": true, "result": messages]))
                }
            case "sendMessage": reply = #"{"ok":true,"result":{"message_id":123}}"#
            case "completions": reply = #"{"choices":[{"message":{"role":"assistant","content":"Reply from model"}}]}"#
            default: return .http(400, Data())
            }
            return .http(200, Data(reply.utf8))
        }
        app.personal = PersonalModel(base: URL(string: "https://model.invalid/v1")!, name: "sample", key: "", vision: false)
        app.draft.text = "do not replace"
        link.bind(token: token)
        for _ in 0..<100 where link.code.isEmpty { try await Task.sleep(for: .milliseconds(30)) }
        XCTAssertEqual(link.code.count, 9)
        script.record(URLRequest(url: URL(string: "https://stub.invalid")!), body: Data(link.command.utf8))
        for _ in 0..<150 where link.activity == nil { try await Task.sleep(for: .milliseconds(30)) }
        link.pause()
        XCTAssertEqual(link.binding?.owner, "42")
        XCTAssertEqual(link.binding?.cursor, "5")
        XCTAssertEqual(link.binding?.inbox.count, 0)
        XCTAssertEqual(app.guest.threads.count, 1)
        XCTAssertEqual(app.guest.threads.first?.lines.last?.body.text, "Reply from model")
        XCTAssertEqual(app.draft.text, "do not replace")
        let modelRequests = recorder.requests.filter { $0.url.contains("model.invalid") }
        XCTAssertEqual(modelRequests.count, 1)
        XCTAssertFalse(modelRequests.contains { $0.body.contains(token) || $0.body.contains("stranger") || $0.body.contains("@sample_bot group") })
        let deliveries = recorder.requests.filter { $0.url.hasSuffix("/sendMessage") }
        XCTAssertEqual(deliveries.count, 1)
        XCTAssertTrue(deliveries.first?.body.contains("Reply from model") == true)
        let restored = ChannelLink(platform: .telegram, app: app)
        XCTAssertEqual(restored.binding?.owner, "42")
        XCTAssertFalse(Diagnostics.collect(app: app).contains(token))
        for secrets in [true, false] {
            let zip = try BackupService.exportArchive(app: app, includeSecrets: secrets).data
            for data in try ZipArchive.decode(zip).values { XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(token)) }
        }
        restored.unbind()
        XCTAssertNil(try keys.read(ChannelBinding.self, key: link.key))
    }

    @MainActor func testWechatLoginContextAndRestrictedDestinations() async throws {
        let recorder = self.recorder
        let wire = ChannelWire(http: stubAPI().http)
        StubTransport.handler = { request, data in
            recorder.record(request, body: data)
            let json: String
            switch request.url?.lastPathComponent {
            case "get_bot_qrcode": json = #"{"qrcode":"login-id","qrcode_img_content":"opaque"}"#
            case "get_qrcode_status": json = #"{"status":"confirmed","bot_token":"unit-only","ilink_bot_id":"bot","ilink_user_id":"owner"}"#
            case "getupdates": json = #"{"get_updates_buf":"next","msgs":[{"message_type":1,"message_id":"a","from_user_id":"owner","context_token":"unit-context","item_list":[{"type":1,"text_item":{"text":"test"}}]}]}"#
            case "sendmessage": json = #"{"ret":0}"#
            default: return .http(500, Data())
            }
            return .http(200, Data(json.utf8))
        }
        var bot = try await wire.scan { qr, _ in XCTAssertEqual(qr, "opaque") }
        let (events, cursor) = try await wire.poll(bot)
        XCTAssertEqual(cursor, "next")
        let event = try XCTUnwrap(events.first)
        XCTAssertTrue(bot.permits(event))
        try await wire.send("hello", to: event, bot: bot)
        XCTAssertTrue(recorder.requests.last?.body.contains("unit-context") == true)
        XCTAssertFalse(recorder.requests[0].headers.values.contains("Bearer unit-only"))
        XCTAssertTrue(recorder.requests[2].headers.values.contains("Bearer unit-only"))
        bot.base = "https://weixin.qq.com.invalid"
        do { _ = try await wire.poll(bot); XCTFail("Untrusted iLink host accepted") } catch HiError.invalidServer {}
        XCTAssertEqual(recorder.requests.count, 4)
    }

    @MainActor func testDiscordAndSlackRoutingAndMessageLimits() async throws {
        let wire = ChannelWire(http: stubAPI().http)
        let recorder = self.recorder
        StubTransport.handler = { request, data in
            recorder.record(request, body: data)
            return .http(200, Data(#"{"ok":true,"id":"123"}"#.utf8))
        }
        let event = ChannelEvent(id: "1", sender: "42", room: "43", text: "hi", topic: "99")
        var bot = ChannelBinding(platform: .discord, token: "unit-only", botID: "abc", owner: "42", room: "43")
        try await wire.send(String(repeating: "👋", count: 1200), to: event, bot: bot)
        XCTAssertEqual(recorder.requests.count, 2)
        XCTAssertTrue(recorder.requests.allSatisfy { $0.url.hasSuffix("/channels/43/messages") && $0.body.contains("allowed_mentions") })
        bot.platform = .slack
        try await wire.send("hello", to: event, bot: bot)
        XCTAssertTrue(recorder.requests.last?.body.contains("thread_ts") == true)
        XCTAssertTrue(recorder.requests.last?.url.hasSuffix("chat.postMessage") == true)
        bot.owner = "other"
        do { try await wire.send("forbidden", to: event, bot: bot); XCTFail("Invalid owner accepted") } catch HiError.refused {}
        XCTAssertEqual(recorder.requests.count, 3)
    }
}

extension ModelConnectionTests {
    @MainActor func testChannelPhotoDeliveryDoesNotPassBotTokensToUploadServers() async throws {
        let wire = ChannelWire(http: stubAPI().http)
        let recorder = self.recorder
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).jpegData(withCompressionQuality: 0.8) { image in
            UIColor.red.setFill(); image.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        }
        XCTAssertEqual(try ChannelWire.imageBytes(picture, key: nil), picture)
        StubTransport.handler = { request, data in
            recorder.record(request, body: data)
            switch request.url?.lastPathComponent {
            case "files.getUploadURLExternal": return .http(200, Data(#"{"ok":true,"file_id":"abc","upload_url":"https://files.slack.com/upload"}"#.utf8))
            case "getuploadurl": return .http(200, Data(#"{"ret":0,"upload_param":"example"}"#.utf8))
            case "sendmessage": return .http(200, Data(#"{"ret":0}"#.utf8))
            default: return .http(200, Data(#"{"ok":true,"id":"123"}"#.utf8))
            }
        }
        for platform in MessagePlatform.allCases {
            let bot = ChannelBinding(platform: platform, token: "123456:" + String(repeating: "Z", count: 24), botID: "12", owner: "42", room: "43", context: "test")
            try await wire.sendPhoto(picture, to: bot)
        }
        let uploads = recorder.requests.filter { $0.url.contains("/upload") }
        XCTAssertEqual(uploads.count, 2)
        XCTAssertTrue(uploads.allSatisfy { $0.headers["Authorization"] == nil })
        XCTAssertTrue(recorder.requests.contains { $0.url.hasSuffix("/sendPhoto") && $0.body.contains("photo.jpg") })
        XCTAssertTrue(recorder.requests.contains { $0.url.hasSuffix("/sendmessage") && $0.body.contains("fixture-media") })
        XCTAssertTrue(recorder.requests.contains { $0.url.hasSuffix("/files.completeUploadExternal") && $0.body.contains("abc") })
        XCTAssertTrue(recorder.requests.contains { $0.url.hasSuffix("/channels/43/messages") && $0.body.contains("files[0]") })
    }

    @MainActor func testChannelHistoryBackfillOrdersDirectMessagesAndExcludesOtherSenders() async throws {
        let wire = ChannelWire(http: stubAPI().http)
        StubTransport.handler = { request, _ in
            let body: String
            if request.url?.host() == "discord.com" {
                body = #"[{"channel_id":"43","id":"20","author":{"id":"42"},"content":"second"},{"channel_id":"43","id":"17","author":{"id":"1"},"content":"other"},{"channel_id":"43","id":"3","author":{"id":"42"},"content":"first"}]"#
            } else {
                body = #"{"ok":true,"messages":[{"type":"message","user":"42","ts":"20.100000","text":"second"},{"type":"message","user":"1","ts":"7.100000","text":"other"},{"type":"message","user":"42","ts":"3.100000","text":"first"}]}"#
            }
            return .http(200, Data(body.utf8))
        }
        for platform in [MessagePlatform.slack, .discord] {
            let bot = ChannelBinding(platform: platform, token: "unit-only", botID: "2", team: "team", owner: "42", room: "43", cursor: "1")
            let messages = try await wire.missedDirectMessages(bot)
            XCTAssertEqual(messages.map(\.text), ["first", "second"])
        }
    }

    @MainActor func testSwitchScopeClosesTabsAndDoesNotCarryBinding() throws {
        let (app, root, keys) = makeStore()
        let key = ChannelLink(platform: .discord, app: app).key
        defer { app.channels?.stop(); try? keys.remove(key); cleanUp(root, keys) }
        let saved = ChannelBinding(platform: .discord, token: "test", botID: "bot", owner: "owner", room: "43", enabled: false)
        try keys.write(saved, key: key)
        app.resumeChannels()
        let old = try XCTUnwrap(app.channels?.links.first { $0.platform == .discord })
        XCTAssertEqual(old.binding, saved)
        let first = app.webBrowser
        first.library.bookmarks = [WebLink(title: "Private", url: URL(string: "https://private.invalid")!)]
        app.generation = UUID()
        app.session = EnterpriseSession(origin: URL(string: "https://enterprise.invalid")!, tenant: "tenant", user: "two", tenantName: "test", name: "two", access: "", refresh: "", expires: Date(), refreshExpires: Date(), sessionID: "test")
        app.switchCommunicationScope()
        XCTAssertTrue(app.webBrowser.library.bookmarks.isEmpty)
        XCTAssertNotEqual(first.library.storeID, app.webBrowser.library.storeID)
        XCTAssertTrue(app.channels?.links.allSatisfy { $0.binding == nil } == true)
        old.configure { $0.enabled = true }
        XCTAssertEqual(try keys.read(ChannelBinding.self, key: key), saved)
        app.leave(revoke: false)
        XCTAssertEqual(app.webBrowser.library.bookmarks.first?.title, "Private")
        XCTAssertEqual(app.channels?.links.first(where: { $0.platform == .discord })?.binding, saved)
    }
}

extension ModelConnectionTests {
    @MainActor func testInterruptedDeliveryResumesAtNextChunkWithoutCallingModel() async throws {
        let (app, root, keys) = makeStore()
        let storageKey = ChannelLink(platform: .telegram, app: app).key
        defer { try? keys.remove(storageKey); cleanUp(root, keys) }
        var bot = ChannelBinding(platform: .telegram, token: "123456:" + String(repeating: "Z", count: 24), botID: "9", name: "test_bot", owner: "42", room: "42")
        var event = ChannelEvent(id: "123", sender: "42", room: "42", text: "old request")
        event.pendingText = String(repeating: "A", count: 3800) + "only remaining part"
        event.completedParts = 1
        bot.inbox = [event]
        try keys.write(bot, key: storageKey)
        let link = ChannelLink(platform: .telegram, app: app)
        defer { link.pause() }
        let recorder = self.recorder
        StubTransport.handler = { request, body in
            recorder.record(request, body: body)
            switch request.url?.lastPathComponent {
            case "sendMessage": return .http(200, Data(#"{"ok":true,"result":{}}"#.utf8))
            case "getUpdates": return .http(200, Data(#"{"ok":true,"result":[]}"#.utf8))
            default: return .http(400, Data())
            }
        }
        link.resume()
        for _ in 0..<100 where link.binding?.inbox.isEmpty != true { try await Task.sleep(for: .milliseconds(25)) }
        let sends = recorder.requests.filter { $0.url.hasSuffix("sendMessage") }
        XCTAssertEqual(sends.count, 1)
        XCTAssertTrue(sends.first?.body.contains("only remaining part") == true)
        XCTAssertFalse(sends.first?.body.contains("AAAAA") == true)
        XCTAssertFalse(recorder.requests.contains { $0.url.contains("completions") })
        XCTAssertTrue(link.binding?.inbox.isEmpty == true)
        XCTAssertTrue(app.guest.threads.isEmpty)
    }
}
