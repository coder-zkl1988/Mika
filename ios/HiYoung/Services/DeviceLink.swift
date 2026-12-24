import CoreImage
import CryptoKit
import Foundation
import Observation
import ReplayKit
import UniformTypeIdentifiers

struct LocalDesktop: Identifiable, Equatable {
    let host: String
    let port: Int
    let pin: String
    var id: String { host + ":" + String(port) + "#" + pin }
    init?(_ text: String) {
        let fields = text.split(omittingEmptySubsequences: false) { $0 == ":" || $0 == "#" }
        guard fields.count == 3, let port = Int(fields[1]), (1...65535).contains(port),
            fields[2].count == 64, fields[2].allSatisfy({ $0.isHexDigit && !$0.isUppercase })
        else { return nil }
        let ip = fields[0].split(separator: ".").compactMap { UInt8($0) }
        guard ip.count == 4, ip.map(String.init).joined(separator: ".") == fields[0],
            ip[0] == 10 || (ip[0] == 192 && ip[1] == 168) || (ip[0] == 172 && (16...31).contains(ip[1]))
        else { return nil }
        self.host = String(fields[0])
        self.port = port
        pin = String(fields[2])
        guard id == text else { return nil }
    }
    static func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
}

final class DesktopTrust: NSObject, URLSessionTaskDelegate, Sendable {
    let target: LocalDesktop
    init(_ target: LocalDesktop) { self.target = target }
    func urlSession(_ session: URLSession,task: URLSessionTask,didReceive challenge:URLAuthenticationChallenge,
                    completionHandler:@escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void){
        self.urlSession(session,didReceive:challenge,completionHandler:completionHandler)
    }
    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let peer = challenge.protectionSpace
        guard peer.authenticationMethod == NSURLAuthenticationMethodServerTrust, peer.host == target.host, peer.port == target.port,
            let trust = peer.serverTrust, let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
            let leaf = chain.first, LocalDesktop.digest(SecCertificateCopyData(leaf) as Data) == target.pin
        else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) { completionHandler(nil) }
}

@MainActor
private final class DesktopSearch: NSObject, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var resolving = [String: NetService]()
    weak var link: DeviceLink?
    func start() {
        browser.delegate = self
        browser.searchForServices(ofType: "_wandot._tcp.", inDomain: "local.")
    }
    func stop() {
        browser.stop()
        browser.delegate = nil
        for service in resolving.values {
            service.delegate = nil
            service.stop()
        }
        resolving.removeAll()
        link?.nearby.removeAll()
    }
    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        resolving[service.name] = service
        service.delegate = self
        service.resolve(withTimeout: 6)
    }
    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        resolving.removeValue(forKey: service.name)?.stop()
        link?.nearby[service.name] = nil
    }
    func netServiceDidResolveAddress(_ service: NetService) {
        guard resolving[service.name] === service, let txt = service.txtRecordData(),
            let data = NetService.dictionary(fromTXTRecord: txt)["pin"], let pin = String(data: data, encoding: .utf8)
        else { return }
        for address in service.addresses ?? [] {
            guard address.count >= MemoryLayout<sockaddr_in>.size else { continue }
            var raw = address.withUnsafeBytes { $0.loadUnaligned(as: sockaddr_in.self) }
            guard raw.sin_family == AF_INET else { continue }
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &raw.sin_addr, &buffer, socklen_t(buffer.count)) != nil else { continue }
            let host = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if let target = LocalDesktop(host + ":" + String(service.port) + "#" + pin) {
                link?.nearby[service.name] = target
                link?.restoreIfTrusted(target)
                return
            }
        }
    }
}

struct DeviceLine: Identifiable, Equatable {
    let id: String
    let text: String
    let incoming: Bool
}

@MainActor @Observable final class DeviceLink {
    private weak var app: AppStore?
    private let peerChannel = DevicePeer()
    let desktopModels = DesktopModels()
    private var desk = DeviceTasks()
    private var grantOwner: String?
    private var currentOwner: String? {
        app?.session.map { $0.owner + ":" + $0.sessionID }
    }
    private var receiptScope: String? {
        guard connected, trusted, !pin.isEmpty, let currentOwner, let app,
              let proof = try? app.keychain.read(String.self, key: trustKey(pin)), !proof.isEmpty else { return nil }
        return [currentOwner, pin, proof].joined(separator: ":")
    }
    let outbox = PhoneOutbox()
    var taskAccess = false {
        didSet {
            guard taskAccess != oldValue else { return }
            if taskAccess {
                grantOwner = currentOwner
                desk = DeviceTasks(persistence: .standard, scope: receiptScope)
            } else {
                desk.reset()
                grantOwner = nil
                outbox.clear()
            }
        }
    }
    private var autoResume = false
    private var trustSecret = ""
    private var resuming = false
    private(set) var trustRequested = false
    private(set) var trusted = false
    private func trustKey(_ hash: String) -> String {
        let owner = app?.session.map { $0.origin.absoluteString + ":" + $0.tenant + ":" + $0.user } ?? "guest"
        return "desktop." + LocalDesktop.digest(Data((owner + ":" + hash).utf8))
    }
    private func stored(_ target: LocalDesktop) -> String? {
        try? app?.keychain.read(String.self, key: trustKey(target.pin))
    }
    func restoreIfTrusted(_ target: LocalDesktop) {
        if autoResume && !paired && local == nil && stored(target) != nil { connect(target) }
    }
    let discovery = AccountDiscovery()
    var presenceRelay: String { device }
    private var device = "wdp_" + Identifier.make()
    private var ticket = ""
    private var pin = ""
    private var addresses = [LocalDesktop]()
    private var epoch = UUID()
    private var deadline = Date.distantPast
    private var lastLocal = Date.distantPast
    private var lastCheck = Date.distantPast
    private var attempt = 0
    private var outbound: DeviceLine?
    private var seen = [String]()
    private var search = DesktopSearch()
    private var relay: URLSessionWebSocketTask?
    private var local: URLSessionWebSocketTask?
    private var lanSession: URLSession?
    private var cloudTask: Task<Void, Never>?
    private var tick: Task<Void, Never>?
    private var mirror: DeviceMirror?
    var nearby = [String: LocalDesktop]()
    private(set) var active = false
    private(set) var remoteAccess = true
    private(set) var name = ""
    private(set) var accepted = false
    private(set) var connected = false
    private(set) var direct = false
    private(set) var cloud = false
    private(set) var error: String?
    private(set) var lines = [DeviceLine]()
    private(set) var sharing = false
    var sharingPending = false
    var pending: Bool { outbound != nil }
    var paired: Bool { !ticket.isEmpty }
    var code: String { String(LocalDesktop.digest(Data((pin + ":" + ticket).utf8)).prefix(8)).uppercased() }
    var state: String {
        if direct { return L10n.text("局域网直连", "區域網路直連", "Local network") }
        if connected && peerChannel.active { return L10n.text("点对点直连", "點對點直連", "Peer to peer") }
        if connected && cloud { return L10n.text("云端中转", "雲端中繼", "Cloud relay") }
        if connected { return L10n.text("正在重连", "重新連線中", "Reconnecting") }
        if accepted { return L10n.text("请在电脑上批准", "請在電腦上批准", "Approve on computer") }
        if paired { return L10n.text("请核对配对码", "請核對配對碼", "Compare pairing codes") }
        return active ? L10n.text("等待连接", "等待連線", "Waiting") : ChannelStatus.off.title
    }

    func enable(_ app: AppStore) {
        guard !active else { return }
        self.app = app
        autoResume = true
        active = true
        error = nil
        search.link = self
        search.start()
        let current = epoch
        tick = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard let self, self.epoch == current else { return }
                if self.connected && Date().timeIntervalSince(self.lastCheck) > 45 { self.disconnect() }
                if self.paired && !self.connected && self.deadline < Date() { self.disconnect() }
                if self.direct && Date().timeIntervalSince(self.lastLocal) > 10 { self.lostLocal() }
                if self.accepted && self.local == nil && !self.addresses.isEmpty {
                    self.connect(self.addresses[self.attempt % self.addresses.count])
                    self.attempt += 1
                }
            }
        }
        if remoteAccess && app.session != nil {
            cloudTask = Task { [weak self] in
                while !Task.isCancelled {
                    guard let self, self.epoch == current else { return }
                    do { try await self.attach(current) } catch { if self.epoch == current { self.cloud = false } }
                    try? await Task.sleep(for: .seconds(5))
                }
            }
        }
    }

    func allowRemote(_ enabled: Bool) {
        guard enabled != remoteAccess, !paired else { return }
        let previous = active
        if previous { disable() }
        if !enabled { discovery.setVisible(false) }
        remoteAccess = enabled
        if previous, let app { enable(app) }
    }

    func disable() {
        guard active else { return }
        epoch = UUID()
        active = false
        cloud = false
        disconnect()
        search.stop()
        tick?.cancel()
        cloudTask?.cancel()
        relay?.cancel(with: .goingAway, reason: nil)
        relay = nil
        let id = device
        device = "wdp_" + Identifier.make()
        if remoteAccess, let account = app?.session, let http = app?.api.http {
            Task {
                guard let body = try? JSONEncoder().encode(["desktopId": id]) else { return }
                _ = try? await http.data(
                    http.request(Server.api(account.origin).appending(path: "mobile/unbind"), token: account.access, json: body))
            }
        }
    }

    private func attach(_ current: UUID) async throws {
        guard let app, let login = app.session else { throw HiError.expired }
        let id = device
        let secret = Identifier.make() + Identifier.make()
        let http = app.api.http
        let body = try JSONEncoder().encode(["desktopId": id, "displayName": "WanDot · iPhone", "attachSecret": secret])
        try await app.authorized { account in
            let request = http.request(Server.api(account.origin).appending(path: "mobile/bind"), token: account.access, json: body)
            let result = try JSONDecoder().decode([String: Bool].self, from: await http.data(request))
            guard result["ok"] == true else { throw HiError.refused }
        }
        try Task.checkCancellation()
        guard epoch == current,
            let url = URL(
                string: Server.api(login.origin).appending(path: "mobile/attach").absoluteString.replacingOccurrences(
                    of: "https://", with: "wss://"
                ).replacingOccurrences(of: "http://", with: "ws://"))
        else { throw HiError.invalidServer }
        let socket = http.urlSession.webSocketTask(with: url)
        relay = socket
        socket.maximumMessageSize = 65536
        socket.resume()
        defer {
            socket.cancel(with: .goingAway, reason: nil)
            if relay === socket {
                relay = nil
                cloud = false
            }
        }
        try await send(["type": "attach", "desktopId": id, "attachSecret": secret], socket)
        cloud = true
        let heartbeat = Task {
            while !Task.isCancelled {
                try await Task.sleep(for: .seconds(15))
                do { try await send(["type": "ping"], socket) } catch {
                    socket.cancel(with: .goingAway, reason: nil)
                    return
                }
            }
        }
        defer { heartbeat.cancel() }
        while !Task.isCancelled {
            let frame = try await receive(socket)
            guard epoch == current, relay === socket else { throw CancellationError() }
            guard frame["type"] as? String == "request", frame["method"] as? String == "POST",
                frame["path"] as? String == "/api/v1/rpc",
                let requestId = frame["id"] as? String, let headers = frame["headers"] as? [String: String],
                headers["x-dsh-user-id"] == login.user, headers["x-dsh-tenant-id"] == login.tenant,
                let text = frame["body"] as? String,
                let request = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? ChannelJSON
            else { continue }
            let reply: ChannelJSON
            if request["method"] as? String == "wandot.device.v1", let data = request["payload"] as? ChannelJSON {
                if data["type"] as? String == "desk.offer", connected, remoteAccess, !direct,
                   data["ticket"] as? String == ticket, let sdp = data["sdp"] as? String, let id = data["id"] as? String {
                    let activeTicket = ticket
                    let answer = await peerChannel.accept(sdp) { [weak self] message in
                        guard let self, self.ticket == activeTicket, self.active, self.connected, !self.direct,
                              self.remoteAccess, self.epoch == current else { return ["type": "denied"] }
                        var payload = message; payload["ticket"] = activeTicket
                        return self.handle(payload, target: nil)
                    }
                    guard self.epoch == current && self.relay === socket else { throw CancellationError() }
                    if let answer { reply = ["type": "desk.answer", "id": id, "sdp": answer] }
                    else { reply = ["type": "active"] }
                } else { reply = handle(data, target: nil) }
            } else {
                reply = ["type": "denied"]
            }
            try await send(
                [
                    "type": "response", "id": requestId, "status": 200,
                    "body": String(decoding: try JSONSerialization.data(withJSONObject: reply), as: UTF8.self),
                ], socket)
        }
    }

    func connect(_ target: LocalDesktop) {
        guard active, local == nil, !paired || target.pin == pin,
            let url = URL(string: "wss://\(target.host):\(target.port)/wandot")
        else { return }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 6
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        let session = URLSession(configuration: config, delegate: DesktopTrust(target), delegateQueue: nil)
        let socket = session.webSocketTask(with: url)
        lanSession = session
        local = socket
        socket.maximumMessageSize = 65536
        socket.resume()
        error = nil
        Task { [weak self] in
            guard let self else { return }
            do {
                let saved = paired ? nil : stored(target)
                resuming = saved != nil
                try await send(["type": "hello", "id": device, "name": "iPhone", "ticket": ticket, "resume": saved ?? ""], socket)
                while local === socket {
                    let frame = try await receive(socket)
                    guard local === socket else { return }
                    let reply = handle(frame, target: target)
                    if let type = reply["type"] as? String, ["accepted", "message", "ack", "desk.access", "desk.result", "desk.forget"].contains(type) {
                        try await send(reply, socket)
                    }
                }
            } catch {
                guard local === socket else { return }
                lostLocal()
                if !paired {
                    self.error = L10n.text(
                        "局域网连接失败，请检查地址和网络。", "區域網路連線失敗，請檢查位址和網路。", "Could not connect. Check the address and network.")
                }
            }
        }
    }

    private func receive(_ socket: URLSessionWebSocketTask) async throws -> ChannelJSON {
        guard case .string(let value) = try await socket.receive(),
            let data = try JSONSerialization.jsonObject(with: Data(value.utf8)) as? ChannelJSON
        else { throw HiError.invalidResponse }
        return data
    }
    private func send(_ object: ChannelJSON, _ socket: URLSessionWebSocketTask) async throws {
        try await socket.send(.string(String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)))
    }
    func handle(_ frame: ChannelJSON, target: LocalDesktop?) -> ChannelJSON {
        let kind = frame["type"] as? String
        let key = frame["ticket"] as? String ?? ""
        if kind == "offer" {
            let hash = frame["pin"] as? String ?? ""
            guard key.count == 64, key.allSatisfy(\.isHexDigit), hash.count == 64, hash.allSatisfy(\.isHexDigit),
                target == nil || target?.pin == hash
            else { return ["type": "denied"] }
            guard !paired || (key == ticket && hash == pin) else { return ["type": "busy"] }
            if !paired {
                autoResume = false
                trusted = target != nil && resuming && frame["resumed"] as? Bool == true
                if let target, resuming, !trusted {
                    do { try app?.keychain.remove(trustKey(target.pin)) }
                    catch { self.error = HiError.message(error) }
                }
                accepted = trusted || (target == nil && discovery.accepted(key, hash))
                resuming = false
                ticket = key
                pin = hash
                deadline = Date().addingTimeInterval(120)
                name = String((frame["name"] as? String ?? "Desktop").prefix(80))
                addresses = (frame["addresses"] as? [String] ?? []).prefix(8).compactMap(LocalDesktop.init).filter {
                    $0.pin == hash
                }
                if let target, !addresses.contains(target) { addresses.insert(target, at: 0) }
            }
            if target != nil {
                peerChannel.stop()
                lastLocal = Date()
                direct = connected
            }
            lastCheck = Date()
            return ["type": accepted ? "accepted" : "waiting"]
        }
        guard paired, target == nil ? key == ticket : target?.pin == pin else { return ["type": "denied"] }
        if kind == "disconnect" {
            disconnect()
            return ["type": "disconnected"]
        }
        guard accepted else { return ["type": "waiting"] }
        if kind == "connected" && target != nil || kind == "check" && frame["approved"] as? Bool == true {
            if !connected && discovery.consume(ticket, pin) { taskAccess = true }
            connected = true
        }
        lastCheck = Date()
        if target != nil {
            lastLocal = Date()
            direct = connected
        }
        guard connected else { return ["type": "accepted"] }
        if target != nil && kind == "desk.remember", let secret = frame["secret"] as? String,
           secret.count == 64, secret.allSatisfy({ $0.isHexDigit }) {
            trustSecret = secret; trustRequested = true
            return ["type": "active"]
        }
        if target != nil && kind == "desk.saved", !trustRequested, !trustSecret.isEmpty, let app {
            defer { trustSecret = "" }
            do {
                try app.keychain.write(trustSecret, key: trustKey(pin))
                trusted = true
            } catch {
                self.error = HiError.message(error)
                return ["type": "desk.forget"]
            }
            return ["type": "active"]
        }
        if target != nil && kind == "desk.forget" { forgetDesktop(notify: false); return ["type": "active"] }
        if kind == "desk.models", let target {
            desktopModels.update(frame, target, lanSession)
            return ["type": "active"]
        }
        if kind == "desk.request" {
            guard taskAccess, let app, grantOwner == currentOwner else {
                taskAccess = false
                return ["type": "desk.access", "tasks": "false"]
            }
            let path = frame["path"] as? String ?? ""
            if path.hasPrefix("phone/") { return outbox.respond(frame) }
            var reply = desk.respond(frame, app: app)
            if path == "tasks", frame["body"] == nil, !(frame["query"] as? String ?? "").contains("before="),
               !outbox.items.isEmpty, var body = reply["body"] as? ChannelJSON {
                body["from_phone"] = outbox.items.map { $0.wire }
                reply["body"] = body
            }
            return reply
        }
        let id = frame["id"] as? String ?? ""
        let ack = kind == "ack" ? id : frame["ack"] as? String
        if ack == outbound?.id { outbound = nil }
        if kind == "message" {
            guard !id.isEmpty, id.count <= 64, let text = frame["text"] as? String, !text.isEmpty, text.utf16.count <= 4096 else {
                return ["type": "denied"]
            }
            if !seen.contains(id) {
                seen = Array((seen + [id]).suffix(256))
                lines = Array((lines + [DeviceLine(id: id, text: text, incoming: true)]).suffix(50))
            }
            return ["type": "ack", "id": id]
        }
        if let outbound { return ["type": "message", "id": outbound.id, "text": outbound.text] }
        return ["type": "desk.access", "tasks": taskAccess ? "true" : "false", "rtc": "1",
                "workspaceVersion": 1, "platform": "ios", "localMirror": "application"]
    }
    func confirmTrust(_ allow: Bool) {
        guard let local, direct, trustRequested, !trustSecret.isEmpty else { return }
        trustRequested = false
        let proof = LocalDesktop.digest(Data(trustSecret.utf8))
        if !allow { trustSecret = "" }
        Task { try? await send(allow ? ["type": "desk.trusted", "proof": proof] : ["type": "desk.decline"], local) }
    }
    func forgetDesktop(notify: Bool = true) {
        desk.forgetReceipts()
        taskAccess = false
        do { try app?.keychain.remove(trustKey(pin)) } catch { self.error = HiError.message(error); return }
        trusted = false; trustRequested = false; trustSecret = ""
        if notify, let local, direct { Task { try? await send(["type": "desk.forget"], local) } }
    }
    func approve() {
        guard paired, deadline > Date() else { return }
        accepted = true
        if let local { Task { try? await send(["type": "accepted"], local) } }
    }
    func taskHint(_ id: String) {
        guard direct, connected, let local, id.count == 32, id.allSatisfy({ $0.isHexDigit }) else { return }
        Task { try? await send(["type": "wandot.task.v1", "taskId": id], local) }
    }
    func sendText(_ text: String) {
        guard connected, outbound == nil, !text.trimmed.isEmpty, text.utf16.count <= 4096 else { return }
        let line = DeviceLine(id: UUID().uuidString, text: text.trimmed, incoming: false)
        outbound = line
        lines = Array((lines + [line]).suffix(50))
        if direct, let local { Task { try? await send(["type": "message", "id": line.id, "text": line.text], local) } }
    }
    private func lostLocal() {
        trustSecret = ""; trustRequested = false; resuming = false
        desktopModels.clear()
        direct = false
        stopSharing()
        local?.cancel(with: .goingAway, reason: nil)
        local = nil
        lanSession?.invalidateAndCancel()
        lanSession = nil
    }
    func disconnect() {
        discovery.revoke()
        peerChannel.stop()
        trusted = false; autoResume = false
        taskAccess = false
        if let socket = local {
            local = nil
            socket.cancel(with: .normalClosure, reason: Data("unpair".utf8))
            lanSession?.finishTasksAndInvalidate()
            lanSession = nil
        }
        lostLocal()
        ticket = ""
        pin = ""
        addresses = []
        name = ""
        accepted = false
        connected = false
        lines = []
        seen = []
        outbound = nil
    }
    func startSharing() {
        guard direct, let socket = local, mirror == nil else { return }
        let capture = DeviceMirror()
        mirror = capture
        sharingPending = true
        capture.start { [weak self] bytes in
            guard let self, self.mirror === capture, self.direct, self.local === socket else { return }
            guard let bytes else {
                self.stopSharing()
                self.error = L10n.text("投屏已停止或系统未授权。", "投影已停止或系統未授權。", "Sharing stopped or was not authorized.")
                return
            }
            self.sharingPending = false
            self.sharing = true
            socket.send(.data(bytes)) { _ in capture.releaseFrame() }
        }
    }
    func stopSharing() {
        guard let capture = mirror else { return }
        mirror = nil
        sharing = false
        sharingPending = false
        capture.stop()
        if let local { Task { try? await send(["type": "stopped"], local) } }
    }
}

// ReplayKit captures this app only. Ignore all audio buffers, and bound work to one in-flight JPEG.
private final class DeviceMirror: @unchecked Sendable {
    private let gate = DispatchSemaphore(value: 1)
    private let context = CIContext()
    private var last: TimeInterval = 0
    func releaseFrame() { gate.signal() }
    @MainActor func start(_ deliver: @escaping @MainActor @Sendable (Data?) -> Void) {
        let recorder = RPScreenRecorder.shared()
        guard recorder.isAvailable, !recorder.isRecording else {
            deliver(nil)
            return
        }
        recorder.isMicrophoneEnabled = false
        recorder.startCapture(handler: { [weak self] sample, type, failure in
            if failure != nil {
                Task { @MainActor in deliver(nil) }
                return
            }
            guard let self, type == .video, let buffer = CMSampleBufferGetImageBuffer(sample),
                self.gate.wait(timeout: .now()) == .success
            else { return }
            let now = ProcessInfo.processInfo.systemUptime
            guard now - self.last > 0.12 else {
                self.releaseFrame()
                return
            }
            self.last = now
            let source = CIImage(cvPixelBuffer: buffer)
            let scale = min(1, 1280 / max(source.extent.width, source.extent.height))
            let image = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            guard
                let bytes = self.context.jpegRepresentation(
                    of: image, colorSpace: CGColorSpaceCreateDeviceRGB(),
                    options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.68]),
                bytes.count < 1_048_576
            else {
                self.releaseFrame()
                return
            }
            Task { @MainActor in deliver(bytes) }
        }) { error in if error != nil { Task { @MainActor in deliver(nil) } } }
    }
    @MainActor func stop() { RPScreenRecorder.shared().stopCapture { _ in } }
}
