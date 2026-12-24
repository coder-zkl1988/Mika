import Foundation
import Observation
import SwiftUI

struct DesktopInvitation: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let ticket: String
    let pin: String
    let expires: Date
    var code: String { String(LocalDesktop.digest(Data((pin + ":" + ticket).utf8)).prefix(8)).uppercased() }
    func matches(_ ticket: String, _ pin: String, now: Date = .now) -> Bool {
        expires > now && self.ticket == ticket && self.pin == pin
    }
    init?(_ response: ChannelJSON, now: Date = .now) {
        guard let row = response["invitation"] as? [String: String], let ttl = response["ttl"] as? Int, (1...60).contains(ttl),
              let name = row["name"], !name.isEmpty, name.count <= 80, name.rangeOfCharacter(from: .controlCharacters) == nil,
              let id = row["id"], let ticket = row["ticket"], let pin = row["pin"],
              [id, ticket, pin].allSatisfy({ $0.isHex(64) }) else { return nil }
        self.id = id; self.name = name; self.ticket = ticket; self.pin = pin; self.expires = now.addingTimeInterval(Double(ttl))
    }
}

@MainActor @Observable final class AccountDiscovery {
    private var scope = ""
    private var instance = ""
    private var lease = ""
    private var foregroundEpoch = 0
    private var decision: (DesktopInvitation, Int)?
    private var consent: (DesktopInvitation, Bool)?
    private(set) var pending: DesktopInvitation?
    private(set) var online = false
    private(set) var visible = true
    private static func token() -> String { LocalDesktop.digest(Data((UUID().uuidString + UUID().uuidString).utf8)) }

    func reset(_ account: EnterpriseSession?) {
        decision = nil; consent = nil; pending = nil; online = false
        scope = account.map { LocalDesktop.digest(Data($0.owner.utf8)) } ?? ""
        lease = Self.token()
        guard !scope.isEmpty else { instance = ""; visible = false; return }
        let key = "accountPresence.instance." + scope
        instance = UserDefaults.standard.string(forKey: key) ?? Self.token()
        UserDefaults.standard.set(instance, forKey: key)
        visible = UserDefaults.standard.object(forKey: "accountPresence.visible." + scope) as? Bool ?? true
    }
    func setVisible(_ value: Bool) {
        guard !scope.isEmpty else { return }
        UserDefaults.standard.set(value, forKey: "accountPresence.visible." + scope)
        visible = value
        if !value { pending = nil; consent = nil; decision = nil; online = false }
    }
    func decide(_ invitation: DesktopInvitation, _ choice: Int) {
        guard invitation.id == pending?.id, invitation.expires > Date() else { return }
        decision = (invitation, choice); pending = nil
    }
    func accepted(_ ticket: String, _ pin: String) -> Bool { consent?.0.matches(ticket, pin) == true }
    func revoke() { consent = nil }
    func consume(_ ticket: String, _ pin: String) -> Bool {
        defer { consent = nil }
        return consent?.0.matches(ticket, pin) == true && consent?.1 == true
    }
    private func send(_ app: AppStore, _ op: String, _ invitation: DesktopInvitation? = nil) async throws -> ChannelJSON {
        let api = app.api, link = app.deviceLink
        var row: ChannelJSON = ["operation": op, "lease": lease, "instance": instance, "platform": "ios",
                               "name": "iPhone", "busy": link.paired]
        if let invitation { row["invitation"] = invitation.id }
        if op == "accept" { row["relay"] = link.presenceRelay }
        let body = try JSONSerialization.data(withJSONObject: row)
        let data = try await app.authorized { session in
            try await api.http.data(api.http.request(Server.api(session.origin).appending(path: "mobile/presence"),
                token: session.access, json: body), limit: 8192)
        }
        guard let result = try JSONSerialization.jsonObject(with: data) as? ChannelJSON else { throw HiError.invalidResponse }
        return result
    }

    func run(_ app: AppStore) async {
        guard let user = app.session else { return }
        if scope != LocalDesktop.digest(Data(user.owner.utf8)) { reset(user) }
        foregroundEpoch += 1
        let epoch = foregroundEpoch
        let current = lease
        guard visible else { _ = try? await send(app, "hide"); return }
        var first = true, backoff = 4
        defer {
            if lease == current && foregroundEpoch == epoch {
                pending = nil; online = false; decision = nil; consent = nil
            }
        }
        while !Task.isCancelled && visible && current == lease && foregroundEpoch == epoch {
            do {
                let response = try await send(app, first ? "register" : "beat")
                guard lease == current, foregroundEpoch == epoch, !Task.isCancelled,
                      let state = response["state"] as? String else { return }
                if !first && state == "missing" { first = true; continue }
                guard ["pending", "online"].contains(state) else { return }
                first = false; online = true; backoff = 4
                let link = app.deviceLink
                guard !link.paired, let invitation = DesktopInvitation(response) else {
                    pending = nil; try await Task.sleep(for: .seconds(12)); continue
                }
                pending = invitation
                for _ in 0..<80 {
                    if decision != nil || link.paired || Date() >= invitation.expires { break }
                    try await Task.sleep(for: .milliseconds(250))
                }
                guard !Task.isCancelled, foregroundEpoch == epoch, current == lease, visible else { return }
                guard let choice = decision, choice.0.id == invitation.id else { continue }
                decision = nil
                if choice.1 == 0 || link.paired { _ = try await send(app, "decline", invitation); continue }
                if !link.remoteAccess { link.allowRemote(true) }
                link.enable(app)
                for _ in 0..<48 {
                    if link.cloud || link.paired { break }
                    try await Task.sleep(for: .milliseconds(250))
                }
                guard !Task.isCancelled, foregroundEpoch == epoch, current == lease, visible else { return }
                guard link.cloud, !link.paired, Date() < invitation.expires else {
                    _ = try await send(app, "decline", invitation); continue
                }
                consent = (invitation, choice.1 == 2)
                let deadline = min(invitation.expires, Date().addingTimeInterval(4.5))
                // The WebSocket may still be attaching. Retry only the explicit not-attached response.
                while true {
                    guard !Task.isCancelled, foregroundEpoch == epoch, current == lease, visible else { return }
                    guard link.cloud, Date() < deadline else { consent = nil; break }
                    do {
                        let result = try await send(app, "accept", invitation)
                        guard current == lease, foregroundEpoch == epoch else { return }
                        if result["state"] as? String != "accepted" { consent = nil }
                        break
                    } catch HiError.server(409) {
                        try await Task.sleep(for: .milliseconds(250))
                    }
                }
            } catch HiError.server(404) { return }
            catch {
                guard !Task.isCancelled, current == lease, foregroundEpoch == epoch else { return }
                online = false; pending = nil; decision = nil; consent = nil
                try? await Task.sleep(for: .seconds(backoff)); backoff = min(backoff * 2, 60)
            }
        }
    }
}

struct DiscoveryAlert: ViewModifier {
    @Environment(AppStore.self) var app
    @Environment(\.scenePhase) private var phase
    func body(content: Content) -> some View {
        let directory = app.deviceLink.discovery
        let ready = phase == .active && app.session != nil
        content.task(id: "\(app.generation)-\(ready)-\(directory.visible)") {
            if ready { await directory.run(app) }
        }.alert(L10n.text("同账号电脑请求连接", "同帳號電腦要求連線", "Computer connection request"),
                isPresented: Binding(get: { directory.pending != nil && app.panel == nil }, set: { _ in }),
                presenting: directory.pending) { row in
            Button(L10n.text("仅连接", "只連線", "Connect only")) { directory.decide(row, 1) }
            Button(L10n.text("连接并允许本次派单", "連線並允許本次派單", "Connect and allow tasks this session")) { directory.decide(row, 2) }
            Button(L10n.text("拒绝", "拒絕", "Decline"), role: .cancel) { directory.decide(row, 0) }
        } message: { row in
            Text(row.name + " · " + row.code + "\n" + L10n.text("请核对电脑校验码。本次允许中转连接，画面共享需另行允许。", "請核對電腦驗證碼。畫面分享需另行允許。", "Compare codes on the computer. This allows relay access. Sharing requires separate consent."))
        }
    }
}
