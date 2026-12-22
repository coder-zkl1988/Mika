import Foundation
import Network
import AuthenticationServices
import SwiftUI

/// Use the existing Harness loopback contract. Only the system browser presents credentials.
struct LoginBrowser: UIViewControllerRepresentable {
    @Environment(AppStore.self) private var app

    final class Host: UIViewController, ASWebAuthenticationPresentationContextProviding {
        weak var store: AppStore?
        private var session: ASWebAuthenticationSession?
        private var showing: String?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            update(store?.browser)
        }

        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            view.window ?? ASPresentationAnchor()
        }

        func update(_ request: AuthorizationRequest?) {
            guard showing != request?.id else { return }
            showing = nil
            session?.cancel()
            session = nil
            guard let request, viewIfLoaded?.window != nil else { return }
            // Match the existing portal's desktop launch URL only during this system auth session.
            // Do not register the shared scheme globally or use it to switch enterprise servers.
            let auth = ASWebAuthenticationSession(url: request.mobileURL, callbackURLScheme: "soyoung") { [weak self] url, _ in
                Task { @MainActor in self?.returned(url, id: request.id) }
            }
            auth.presentationContextProvider = self
            session = auth
            showing = request.id
            if !auth.start() {
                Task { @MainActor [weak self] in self?.returned(nil, id: request.id) }
            }
        }

        private func returned(_ url: URL?, id: String) {
            guard showing == id, let store, store.browser?.id == id else { return }
            showing = nil
            session = nil
            // Old pages only send the server origin. Keep listening for a delayed loopback
            // callback or let the user provide the code. The launch URL is never proof of login.
            if let url { store.login?.receive(url) }
            store.browser = nil
        }
    }

    func makeUIViewController(context: Context) -> Host { Host() }
    func updateUIViewController(_ host: Host, context: Context) {
        host.store = app
        host.update(app.browser)
    }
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
        return validate(request.queryItems ?? [], authID: authID, state: state)
    }

    nonisolated static func appCallback(_ url: URL, authID: String, state: String) -> CallbackResult? {
        guard !authID.isEmpty, !state.isEmpty,
              let link = URLComponents(url: url, resolvingAgainstBaseURL: false),
              link.scheme == "soyoung", link.host == "login", link.path.isEmpty,
              link.user == nil, link.password == nil, link.port == nil, link.query == nil,
              let fragment = link.percentEncodedFragment, fragment.utf8.count <= 1024,
              let params = URLComponents(string: "?" + fragment), params.fragment == nil else { return nil }
        return validate(params.queryItems ?? [], authID: authID, state: state)
    }

    nonisolated static func manualCode(_ text: String) -> String? {
        let code = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard code.utf8.count == 43, code.utf8.allSatisfy({
            (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0 == 45 || $0 == 95
        }) else { return nil }
        return code
    }

    nonisolated private static func validate(_ items: [URLQueryItem], authID: String, state: String) -> CallbackResult? {
        guard Set(items.map(\.name)).count == items.count,
              items.first(where: { $0.name == "state" })?.value == state,
              items.first(where: { $0.name == "auth_id" })?.value == authID else { return nil }
        let ticket = items.first(where: { $0.name == "identity_ticket" })?.value
        if items.contains(where: { $0.name == "error" }) { return ticket == nil ? .denied : nil }
        guard let ticket, (1...256).contains(ticket.count) else { return nil }
        return .approved(ticket)
    }

    @discardableResult
    func receive(_ url: URL) -> Bool {
        guard let result = Self.appCallback(url, authID: expectedID, state: expectedState) else { return false }
        return complete(result)
    }

    @discardableResult
    func submit(_ text: String, authID: String) -> Bool {
        guard authID == expectedID, let code = Self.manualCode(text) else { return false }
        return complete(.approved(code))
    }

    private func complete(_ result: CallbackResult) -> Bool {
        guard !closed, let continuation = ticket else { return false }
        ticket = nil
        listener?.cancel()
        timeout?.cancel()
        switch result {
        case .approved(let value): continuation.resume(returning: value)
        case .denied: continuation.resume(throwing: HiError.refused)
        }
        return true
    }

    func login(origin: URL, api: HarnessAPI, exchanging: () -> Void = {}, present: (AuthorizationRequest) -> Void) async throws -> EnterpriseSession {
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
        exchanging()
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
                if let result { _ = self.complete(result) }
            }
        }
    }
}

extension AuthorizationRequest {
    // Only an updated client advertises the app return route. Fragments stay out of HTTP requests.
    var mobileURL: URL {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.fragment = "wandot-ios"
        return parts?.url ?? url
    }
}

struct ManualEnterpriseLogin: View {
    @Environment(AppStore.self) private var app
    let request: AuthorizationRequest
    @State private var code = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(L10n.text("完成企业登录", "完成企業登入", "Finish signing in"), systemImage: "person.badge.key.fill")
                .font(.headline)
            Text(L10n.text(
                "在授权页展开「未能返回客户端？」并复制授权码，返回这里粘贴。请勿发送给他人。",
                "在授權頁展開「未能返回用戶端？」並複製授權碼，返回此處貼上。請勿傳給他人。",
                "On the authorization page, expand the manual sign-in option and copy the code. Paste it here and keep it private."
            )).font(.footnote).foregroundStyle(.secondary)
            SecureField(L10n.text("一次性授权码", "一次性授權碼", "One-time authorization code"), text: $code)
                .textInputAutocapitalization(.never).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("enterprise.code")
            if !code.isEmpty && BrowserLogin.manualCode(code) == nil {
                Text(L10n.text("请复制完整授权码，不要粘贴网址。", "請複製完整授權碼，不要貼上網址。", "Copy the full code, not the URL."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button {
                _ = app.login?.submit(code, authID: request.id)
                code = ""
            } label: {
                Text(L10n.text("完成登录", "完成登入", "Sign in")).frame(maxWidth: .infinity, minHeight: 32)
            }.buttonStyle(.borderedProminent).disabled(BrowserLogin.manualCode(code) == nil)
                .accessibilityIdentifier("enterprise.redeem")
            HStack {
                Button(L10n.text("重新授权", "重新授權", "Restart sign-in")) {
                    app.cancelLogin()
                    app.signIn()
                }
                Spacer()
                Button(L10n.text("取消", "取消", "Cancel")) { app.cancelLogin() }
            }.buttonStyle(.borderless).font(.subheadline)
        }.padding(.vertical, 8)
    }
}
