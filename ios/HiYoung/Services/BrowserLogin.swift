import Foundation
import Network
import SafariServices
import SwiftUI

/// Use the existing Harness loopback contract. Only the system browser presents credentials.
struct LoginBrowser: UIViewControllerRepresentable {
    let url: URL
    let close: () -> Void

    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        let close: () -> Void
        init(_ close: @escaping () -> Void) { self.close = close }
        func safariViewControllerDidFinish(_ controller: SFSafariViewController) { close() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(close) }
    func makeUIViewController(context: Context) -> SFSafariViewController {
        let controller = SFSafariViewController(url: url)
        controller.delegate = context.coordinator
        controller.dismissButtonStyle = .cancel
        return controller
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

enum CallbackResult: Equatable {
    case approved(String), denied
}

@MainActor
final class BrowserLogin {
    private var listener: NWListener?
    private var connections: [ObjectIdentifier:NWConnection] = [:]
    private var ticket: CheckedContinuation<String,Error>?
    private var ready: CheckedContinuation<UInt16,Error>?
    private var timeout: Task<Void,Never>?
    private var expectedID = ""
    private var expectedState = ""
    private var callbackPort: UInt16 = 0
    private var closed = false

    nonisolated static func nonce() throws -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw HiError.keychain }
        return Data(bytes).base64URL
    }

    nonisolated static func parse(_ header: String, port: UInt16, authID: String, state: String) -> CallbackResult? {
        let lines = header.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        let hosts = lines.filter { $0.lowercased().hasPrefix("host:") }
        guard parts.count == 3, parts[0] == "GET", hosts.count == 1,
              String(hosts[0].dropFirst(5)).trimmed == "127.0.0.1:\(port)",
              let request = URLComponents(string: String(parts[1])), request.scheme == nil, request.host == nil,
              request.path == "/dsh/callback", request.fragment == nil else { return nil }
        let items = request.queryItems ?? []
        guard Set(items.map(\.name)).count == items.count,
              items.first(where: { $0.name == "state" })?.value == state,
              items.first(where: { $0.name == "auth_id" })?.value == authID else { return nil }
        let ticket = items.first(where: { $0.name == "identity_ticket" })?.value
        if items.contains(where: { $0.name == "error" }) { return ticket == nil ? .denied : nil }
        guard let ticket, (1...256).contains(ticket.count) else { return nil }
        return .approved(ticket)
    }

    func login(origin: URL, api: HarnessAPI, present: (AuthorizationRequest) -> Void) async throws -> EnterpriseSession {
        defer { cancel() }
        let verifier = try Self.nonce()
        expectedState = try Self.nonce()
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let server = try NWListener(using: parameters)
        listener = server
        callbackPort = try await withCheckedThrowingContinuation { continuation in
            ready = continuation
            server.stateUpdateHandler = { [weak self] status in
                Task { @MainActor in
                    guard let self else { return }
                    switch status {
                    case .ready:
                        guard let port = self.listener?.port?.rawValue else { self.finish(.network); return }
                        self.ready?.resume(returning: port)
                        self.ready = nil
                    case .failed: self.finish(.network)
                    default: break
                    }
                }
            }
            server.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in self?.accept(connection) }
            }
            expire(after: 10)
            server.start(queue: .main)
        }
        timeout?.cancel()
        try Task.checkCancellation()
        let auth = try await api.authorize(origin: origin,
            redirect: "http://127.0.0.1:\(callbackPort)/dsh/callback", verifier: verifier, state: expectedState)
        try Task.checkCancellation()
        guard !closed else { throw CancellationError() }
        expectedID = auth.id
        let value = try await withCheckedThrowingContinuation { continuation in
            ticket = continuation
            expire(after: auth.timeout)
            present(auth)
        }
        timeout?.cancel()
        try Task.checkCancellation()
        return try await api.exchange(origin: origin, auth: auth, ticket: value, verifier: verifier)
    }

    private func expire(after seconds: TimeInterval) {
        timeout?.cancel()
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.finish(.detail(L10n.text("授权已超时，请重新登录。", "授權已逾時，請重新登入。", "Authorization timed out. Please sign in again.")))
        }
    }

    func cancel() { finish(nil) }
    private func finish(_ issue: HiError?) {
        guard !closed else { return }
        closed = true
        timeout?.cancel()
        listener?.cancel()
        connections.values.forEach { $0.cancel() }
        connections.removeAll()
        let error: Error = issue.map { $0 as Error } ?? CancellationError()
        ready?.resume(throwing: error)
        ready = nil
        ticket?.resume(throwing: error)
        ticket = nil
    }

    private func accept(_ connection: NWConnection) {
        guard !closed, ticket != nil, connections.count < 8 else { connection.cancel(); return }
        connections[ObjectIdentifier(connection)] = connection
        connection.start(queue: .main)
        read(connection, data: Data())
        Task { [weak self, weak connection] in
            try? await Task.sleep(for: .seconds(5))
            if let connection { self?.close(connection) }
        }
    }

    private func close(_ connection: NWConnection) {
        connections.removeValue(forKey: ObjectIdentifier(connection))
        connection.cancel()
    }

    private func read(_ connection: NWConnection, data: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] incoming, _, eof, error in
            Task { @MainActor in
                guard let self, !self.closed else { return }
                let data = data + (incoming ?? Data())
                guard error == nil, data.count <= 16384 else { self.close(connection); return }
                guard data.range(of: Data("\r\n\r\n".utf8)) != nil else {
                    if eof { self.close(connection) } else { self.read(connection, data: data) }
                    return
                }
                let result = Self.parse(String(decoding: data, as: UTF8.self), port: self.callbackPort,
                                        authID: self.expectedID, state: self.expectedState)
                let status = result == nil ? "400 Bad Request" : "200 OK"
                let text = result == nil ? L10n.text("此链接已失效", "此連結已失效", "This link is no longer valid")
                    : L10n.text("请返回\(AppName.localized)查看授权结果", "請返回\(AppName.localized)查看授權結果", "Return to \(AppName.localized) to see the result.")
                let page = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nCache-Control: no-store\r\nContent-Length: \(text.utf8.count)\r\nConnection: close\r\n\r\n\(text)"
                connection.send(content: Data(page.utf8), completion: .contentProcessed { _ in connection.cancel() })
                if let result, let continuation = self.ticket {
                    self.ticket = nil
                    self.listener?.cancel()
                    switch result {
                    case .approved(let value): continuation.resume(returning: value)
                    case .denied: continuation.resume(throwing: HiError.refused)
                    }
                }
            }
        }
    }
}
