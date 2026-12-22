import Foundation
import Observation

extension AppStore {
    var webBrowser: WebBrowser {
        if let storedBrowser { return storedBrowser }
        let value = WebBrowser(directory: directory, owner: session?.owner ?? "guest")
        storedBrowser = value
        return value
    }

    func switchCommunicationScope() {
        live.clear()
        stopWindow()
        storedBrowser?.suspend()
        storedBrowser = nil
        channels?.stop()
        channels = nil
        if panel == .web || panel == .channels { panel = nil }
        if communicationActive { resumeChannels() }
    }

    func resumeChannels() {
        communicationActive = true
        if channels == nil { channels = MessageChannels(app: self) }
        channels?.resume()
    }
}

@MainActor @Observable final class MessageChannels {
    let links: [ChannelLink]
    init(app: AppStore) {
        links = MessagePlatform.allCases.map { ChannelLink(platform: $0, app: app) }
    }
    var connected: Int { links.filter { $0.status == .connected }.count }
    func resume() { links.forEach { $0.resume() } }
    func background() { links.filter { $0.binding != nil }.forEach { $0.pause() } }
    func stop() { links.forEach { $0.pause() } }
}

enum ChannelStatus: Equatable {
    case off, checking, pairing, connecting, connected, retry, paused, failed
    var title: String {
        switch self {
        case .off: L10n.text("未连接", "未連線", "Not connected")
        case .checking: L10n.text("正在验证", "正在驗證", "Verifying")
        case .pairing: L10n.text("等待配对", "等待配對", "Waiting for pairing")
        case .connecting: L10n.text("连接中", "連線中", "Connecting")
        case .connected: L10n.text("已连接", "已連線", "Connected")
        case .retry: L10n.text("正在重连", "正在重新連線", "Reconnecting")
        case .paused: L10n.text("已暂停", "已暫停", "Paused")
        case .failed: L10n.text("连接失败", "連線失敗", "Connection failed")
        }
    }
}

@MainActor @Observable final class ChannelLink: Identifiable {
    let platform: MessagePlatform
    nonisolated var id: MessagePlatform { platform }
    private weak var app: AppStore?
    private let scope: UUID
    private let keys: Keychain
    let key: String
    private let wire: ChannelWire
    private(set) var binding: ChannelBinding?
    private(set) var status: ChannelStatus = .off
    private(set) var code = ""
    private(set) var pairingName = ""
    private(set) var pairURL: URL?
    private(set) var qr = ""
    private(set) var scanned = false
    private(set) var problem: String?
    private(set) var activity: String?
    private(set) var running = false
    private(set) var testing = false
    private(set) var deliveryFailed = false
    private(set) var lastChat: String?
    @ObservationIgnored private var epoch = UUID()
    @ObservationIgnored private var listener: Task<Void, Never>?
    @ObservationIgnored private var worker: Task<Void, Never>?
    @ObservationIgnored private var testDelivery: Task<Void, Never>?
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var pendingTool: (ChannelEvent, Date)?
    @ObservationIgnored private var workerID = UUID()
    var command: String { (platform == .telegram ? "/start " : "!pair ") + code }

    init(platform: MessagePlatform, app: AppStore) {
        self.platform = platform
        self.app = app
        scope = app.generation
        keys = app.keychain
        wire = ChannelWire(http: app.api.http)
        key = "messaging." + (app.session?.owner ?? "guest") + "." + platform.rawValue
        do {
            if let value = try keys.read(ChannelBinding.self, key: key), value.platform == platform, value.paired {
                binding = value
                status = .paused
            }
        } catch { fail(HiError.keychain) }
    }

    private func check(_ session: UUID) throws {
        try Task.checkCancellation()
        guard epoch == session, app?.generation == scope else { throw CancellationError() }
    }

    private func persist(_ next: ChannelBinding) throws {
        guard next.platform == platform, next.paired, app?.generation == scope else { throw CancellationError() }
        do { try keys.write(next, key: key) } catch { throw HiError.keychain }
        binding = next
    }

    static func message(_ error: Error) -> String {
        switch error {
        case ChannelFailure.credentials:
            return L10n.text("凭据无效或已过期，请重新绑定。", "憑證無效或已過期，請重新綁定。", "Invalid or expired credentials. Pair again.")
        case ChannelFailure.conflict:
            return L10n.text(
                "其他设备或 Webhook 正在接收这个机器人的消息，请先断开。", "其他裝置或 Webhook 正在接收此機器人的訊息，請先中斷。",
                "Disconnect the existing bot receiver or webhook first.")
        case ChannelFailure.permissions:
            return L10n.text(
                "请检查机器人权限、应用令牌和事件订阅。", "請檢查機器人權限、應用程式權杖與事件訂閱。", "Check bot permissions, app token and event subscriptions.")
        case ChannelFailure.expiredCode: return L10n.text("配对已过期，请重试。", "配對已過期，請重試。", "Pairing expired. Try again.")
        case ChannelFailure.invalidMedia:
            return L10n.text("图片无法读取或超过 10 MB。", "圖片無法讀取或超過 10 MB。", "Image unavailable or larger than 10 MB.")
        case HiError.keychain, HiError.missingModel, HiError.unsupported: return HiError.message(error)
        default: return L10n.text("连接中断，请检查网络后重试。", "連線中斷，請檢查網路後重試。", "Connection interrupted. Check your network and retry.")
        }
    }
    private func clearPairing() {
        expiry?.cancel()
        expiry = nil
        code = ""
        qr = ""
        pairingName = ""
        pairURL = nil
        scanned = false
    }
    private func fail(_ error: Error) {
        clearPairing()
        status = .failed
        problem = Self.message(error)
    }
    func pause() {
        epoch = UUID()
        listener?.cancel()
        listener = nil
        workerID = UUID()
        worker?.cancel()
        worker = nil
        running = false
        testDelivery?.cancel()
        testDelivery = nil
        testing = false
        pendingTool = nil
        clearPairing()
        status = binding == nil ? .off : .paused
    }
    func resume() {
        guard listener == nil, let bot = binding, bot.enabled, app?.generation == scope else { return }
        start(bot)
    }
    func bind(token: String = "", appToken: String = "") {
        guard binding == nil else { return }
        pause()
        start(ChannelBinding(platform: platform, token: token.trimmed, appToken: appToken.trimmed))
    }
    func unbind() {
        guard app?.generation == scope else { return }
        pause()
        do {
            try keys.remove(key)
            binding = nil
            status = .off
            problem = nil
            activity = nil
            lastChat = nil
            deliveryFailed = false
        } catch { fail(HiError.keychain) }
    }
    func configure(_ change: (inout ChannelBinding) -> Void) {
        guard var bot = binding else { return }
        change(&bot)
        if !bot.groups { bot.guests = false }
        if bot.enabled { bot.inbox = bot.inbox.filter(bot.permits) }
        if bot.inbox.first?.deliveryID != binding?.inbox.first?.deliveryID { deliveryFailed = false }
        pause()
        do {
            try persist(bot)
            problem = nil
            resume()
        } catch { fail(error) }
    }
    private func start(_ input: ChannelBinding) {
        let session = epoch
        status = input.paired ? .connecting : .checking
        problem = nil
        listener = Task { [weak self] in
            guard let self else { return }
            defer { if epoch == session { listener = nil } }
            do {
                var bot = input
                if !bot.paired {
                    expiry = Task { [weak self] in
                        try? await Task.sleep(for: .seconds(300))
                        guard !Task.isCancelled, let self, self.epoch == session, self.binding == nil else { return }
                        self.pause()
                        self.fail(ChannelFailure.expiredCode)
                    }
                    if platform == .wechat {
                        bot = try await wire.scan { [weak self] image, scanned in
                            guard let self, self.epoch == session else { return }
                            self.qr = image
                            self.scanned = scanned
                            self.status = .pairing
                        }
                        try check(session)
                        try persist(bot)
                        clearPairing()
                    } else {
                        bot = try await wire.identify(bot)
                        try check(session)
                        let alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
                        code = String((0..<(platform == .telegram ? 9 : 6)).map { _ in alphabet.randomElement()! })
                        pairingName = bot.name
                        switch platform {
                        case .telegram: pairURL = URL(string: "https://t.me/\(bot.name)?start=\(code)")
                        case .discord: pairURL = URL(string: "https://discord.com/users/\(bot.botID)")
                        case .slack: pairURL = URL(string: "https://slack.com/app_redirect?channel=\(bot.botID)&team=\(bot.team)")
                        case .wechat: break
                        }
                        status = .pairing
                    }
                }
                var delay = 2
                while true {
                    try check(session)
                    let current = binding ?? bot
                    do {
                        if current.paired { drain(session) }
                        if platform == .telegram || platform == .wechat {
                            let (events, cursor) = try await wire.poll(current)
                            try check(session)
                            for event in events { try receive(event, using: bot, session: session) }
                            if var bound = binding, bound.cursor != cursor {
                                bound.cursor = cursor
                                try persist(bound)
                            }
                            bot.cursor = cursor
                            ready()
                            if events.isEmpty { try await Task.sleep(for: .milliseconds(450)) }
                        } else {
                            try await wire.stream(
                                current,
                                ready: { [weak self] in
                                    guard let self else { throw CancellationError() }
                                    try self.check(session)
                                    self.ready()
                                    delay = 2
                                    let backlog: [ChannelEvent]
                                    do { backlog = try await self.wire.missedDirectMessages(current) } catch {
                                        try self.check(session)
                                        self.activity = L10n.text(
                                            "未能补收离线私信，请检查历史记录权限。", "未能補收離線私訊，請檢查歷史記錄權限。",
                                            "Could not recover missed DMs. Check history access.")
                                        return
                                    }
                                    for event in backlog { try self.receive(event, using: current, session: session) }
                                }, consume: { [weak self] event in try self?.receive(event, using: current, session: session) })
                        }
                        delay = 2
                    } catch {
                        try check(session)
                        switch error {
                        case ChannelFailure.credentials, ChannelFailure.permissions, ChannelFailure.conflict, HiError.keychain:
                            throw error
                        case ChannelFailure.rateLimit(let seconds): delay = seconds
                        default: break
                        }
                        status = .retry
                        problem = Self.message(error)
                        try await Task.sleep(for: .seconds(delay))
                        delay = min(60, delay * 2)
                    }
                }
            } catch {
                if epoch == session && !Task.isCancelled { fail(error) }
            }
        }
    }
    private func ready() {
        status = binding == nil ? .pairing : .connected
        problem = nil
    }

    private func receive(_ event: ChannelEvent, using candidate: ChannelBinding, session: UUID) throws {
        try check(session)
        guard var bot = binding else {
            guard event.matches(code, bot: candidate) else { return }
            var paired = candidate
            paired.owner = event.sender
            paired.room = event.room
            if platform == .slack || platform == .discord { paired.cursor = event.id }
            try persist(paired)
            clearPairing()
            ready()
            return
        }
        guard bot.permits(event), !event.pairing else { return }
        let identity = event.room + ":" + event.id
        guard !bot.seen.contains(identity) else { return }
        bot.seen = Array((bot.seen + [identity]).suffix(256))
        if !event.group && (platform == .slack || platform == .discord) {
            guard bot.cursor.isEmpty || bot.cursor.compare(event.id, options: .numeric) == .orderedAscending else { return }
            bot.cursor = event.id
        }
        if platform == .wechat && !event.context.isEmpty { bot.context = event.context }
        if event.isStop {
            if bot.inbox.first?.key == event.key {
                workerID = UUID()
                worker?.cancel()
                worker = nil
                running = false
                deliveryFailed = false
            }
            bot.inbox.removeAll { $0.key == event.key }
            if pendingTool?.0.key == event.key { pendingTool = nil }
        }
        guard bot.inbox.count < 32 else { throw HiError.limit }
        bot.inbox.append(event)
        try persist(bot)
        drain(session)
    }

    func retryDelivery(discard: Bool) {
        guard var bot = binding, bot.enabled, deliveryFailed else { return }
        if discard && !bot.inbox.isEmpty {
            bot.inbox.removeFirst()
            do { try persist(bot) } catch {
                fail(error)
                return
            }
        }
        deliveryFailed = false
        activity = nil
        drain(epoch)
    }

    private func drain(_ session: UUID) {
        guard !deliveryFailed, worker == nil, binding?.enabled == true, binding?.inbox.isEmpty == false else { return }
        let job = UUID()
        workerID = job
        worker = Task { [weak self] in
            guard let self else { return }
            defer {
                if workerID == job {
                    worker = nil
                    running = false
                }
            }
            while let bot = binding, var event = bot.inbox.first {
                do {
                    try check(session)
                    running = true
                    if bot.permits(event) {
                        if event.pendingText == nil {
                            if app?.modelBusy == true, let loading = app?.loadingTask { await loading.value }
                            try check(session)
                            do { event.pendingText = try await process(event, bot: bot) } catch {
                                try check(session)
                                event.pendingText = Self.message(error)
                            }
                            try check(session)
                            guard var latest = binding, latest.inbox.first?.deliveryID == event.deliveryID else { return }
                            latest.inbox[0] = event
                            try persist(latest)
                        }
                        guard let reply = event.pendingText, binding?.permits(event) == true else { return }
                        try await wire.send(reply, to: event, bot: bot) { count in
                            try self.check(session)
                            guard var latest = self.binding, latest.inbox.first?.deliveryID == event.deliveryID else {
                                throw CancellationError()
                            }
                            latest.inbox[0].completedParts = count
                            try self.persist(latest)
                        }
                        activity = L10n.text("已回复", "已回覆", "Replied")
                    }
                    try check(session)
                    guard var latest = binding, latest.inbox.first?.deliveryID == event.deliveryID else { return }
                    latest.inbox.removeFirst()
                    try persist(latest)
                } catch {
                    guard epoch == session && !Task.isCancelled else { return }
                    activity = Self.message(error)
                    deliveryFailed = true
                    return
                }
            }
        }
    }

    private func process(_ message: ChannelEvent, bot: ChannelBinding) async throws -> String {
        guard let app else { throw CancellationError() }
        var event = message
        let owner = !event.group && event.sender == bot.owner
        if event.isStop { return L10n.text("已停止。", "已停止。", "Stopped.") }
        if event.text.trimmed.lowercased() == "/new" {
            if var saved = binding {
                saved.threads[event.key] = nil
                try persist(saved)
            }
            return L10n.text("下一条消息将开始新对话。", "下一則訊息將開始新對話。", "Your next message starts a new chat.")
        }
        var useTools = false
        if owner, let (request, deadline) = pendingTool {
            pendingTool = nil
            guard deadline > Date(), ["1", "１", "١", "۱"].contains(event.text.trimmed), bot.tools else {
                return L10n.text("已取消工具调用。", "已取消工具呼叫。", "Tool request cancelled.")
            }
            event = request
            useTools = true
        } else if owner && bot.tools && event.text.hasPrefix("/tool ") {
            event.text = String(event.text.dropFirst(6))
            pendingTool = (event, Date().addingTimeInterval(90))
            return L10n.text(
                "允许本次任务使用已启用的 MCP 工具？90 秒内回复 1 同意，其他回复取消。", "允許本次任務使用已啟用的 MCP 工具？90 秒內回覆 1 同意，其他回覆取消。",
                "Allow enabled MCP tools for this request? Reply 1 within 90 seconds to approve, anything else to cancel.")
        }
        guard !event.text.trimmed.isEmpty || !event.images.isEmpty else {
            return L10n.text("请发文字或图片。", "請傳送文字或圖片。", "Send text or images.")
        }
        if !event.images.isEmpty && app.model?.vision != true { throw HiError.unsupported }
        var images = [Data]()
        for image in event.images.prefix(6) { images.append(try await wire.image(image, bot: bot)) }
        // If the phone owner has continued or edited a channel conversation locally,
        // never include that private continuation in the next remote model request.
        let previous = bot.threads[event.key].flatMap { id -> String? in
            guard let last = bot.lastReplies[event.key], app.conversation(id)?.lines.last?.id == last else { return nil }
            return id
        }
        let result = try await app.answerExternal(
            title: platform.name + " · "
                + (event.text.trimmed.isEmpty ? L10n.text("图片", "圖片", "Image") : String(event.text.prefix(36))),
            text: event.text, threadID: previous, images: images,
            trustedOwner: owner, allowTools: useTools)
        try Task.checkCancellation()
        guard var current = binding, current.permits(event) else { throw CancellationError() }
        current.threads[event.key] = result.id
        current.lastReplies[event.key] = app.conversation(result.id)?.lines.last?.id
        try persist(current)
        lastChat = result.id
        return result.text
    }

    func sendTest(photo: Data? = nil) {
        guard let bot = binding, bot.enabled, !testing else { return }
        let session = epoch
        testing = true
        testDelivery = Task { [weak self] in
            guard let self else { return }
            defer { if epoch == session { testing = false } }
            do {
                let peer = ChannelEvent(id: UUID().uuidString, sender: bot.owner, room: bot.room, text: "", context: bot.context)
                try check(session)
                if let photo {
                    try await wire.sendPhoto(photo, to: bot)
                } else {
                    try await wire.send(L10n.text("新氧豌豆已连接。", "新氧豌豆已連線。", "WanDot is connected."), to: peer, bot: bot)
                }
                try check(session)
                activity =
                    photo == nil ? L10n.text("测试消息已发送", "測試訊息已傳送", "Test message sent") : L10n.text("图片已发送", "圖片已傳送", "Photo sent")
            } catch { if epoch == session { activity = Self.message(error) } }
        }
    }
}
