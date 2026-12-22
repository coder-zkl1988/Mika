import CommonCrypto
import CryptoKit
import Foundation
import ImageIO

enum MessagePlatform: String, Codable, CaseIterable, Identifiable {
    case wechat, telegram, discord, slack
    var id: String { rawValue }
    var name: String {
        switch self {
        case .wechat: L10n.text("微信", "微信", "WeChat")
        case .telegram: "Telegram"
        case .discord: "Discord"
        case .slack: "Slack"
        }
    }
    var help: URL? {
        switch self {
        case .wechat: nil
        case .telegram: URL(string: "https://t.me/BotFather")
        case .slack: URL(string: "https://api.slack.com/apps")
        case .discord: URL(string: "https://discord.com/developers/applications")
        }
    }
}

struct ChannelBinding: Codable, Equatable {
    var platform: MessagePlatform
    var token: String
    var appToken = ""
    var botID = ""
    var name = ""
    var team = ""
    var base = "https://ilinkai.weixin.qq.com"
    var owner = ""
    var room = ""
    var context = ""
    var cursor = ""
    var enabled = true
    var groups = false
    var guests = false
    var tools = false
    var seen = [String]()
    var threads = [String: String]()
    var lastReplies = [String: String]()
    var inbox = [ChannelEvent]()
    var paired: Bool { !owner.isEmpty && !room.isEmpty }

    func permits(_ event: ChannelEvent) -> Bool {
        guard enabled, paired, !event.sender.isEmpty, !event.room.isEmpty, event.sender != botID else { return false }
        if !event.group { return owner == event.sender && room == event.room }
        return platform != .wechat && groups && event.mentioned && (owner == event.sender || guests)
    }
}

typealias ChannelJSON = [String: Any]
extension Dictionary where Key == String, Value == Any {
    fileprivate func string(_ key: String) -> String {
        if let s = self[key] as? String { return s }
        return (self[key] as? NSNumber)?.stringValue ?? ""
    }
    fileprivate func object(_ key: String) -> ChannelJSON { self[key] as? ChannelJSON ?? [:] }
    fileprivate func items(_ key: String) -> [ChannelJSON] { self[key] as? [ChannelJSON] ?? [] }
}

struct ChannelImage: Codable, Equatable {
    var location: String
    var key: Data? = nil
}

struct ChannelEvent: Codable, Equatable {
    var id: String
    var sender: String
    var room: String
    var text: String
    var group = false
    var mentioned = false
    var topic = ""
    var context = ""
    var images = [ChannelImage]()
    var pendingText: String?
    var completedParts = 0
    var deliveryID = UUID().uuidString
    var key: String { [room, topic, sender].joined(separator: ":") }
    var isStop: Bool { ["停止", "停止任务", "取消任务", "全部停止", "/停止", "stop", "/stop", "/cancel"].contains(text.trimmed.lowercased()) }
    var pairing: Bool {
        ["!pair", "/pair", "/start", "pair"].contains(
            text.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "@" }).first.map(String.init) ?? "")
    }

    func matches(_ code: String, bot: ChannelBinding) -> Bool {
        guard !group, !code.isEmpty, !sender.isEmpty, !room.isEmpty else { return false }
        let words = text.trimmed.split(whereSeparator: { $0.isWhitespace }).map { $0.lowercased() }
        guard words.last == code.lowercased() else { return false }
        if bot.platform == .telegram {
            return words.count == 2 && ["/start", "/start@" + bot.name.lowercased()].contains(words[0])
        }
        return words.count == 1 || (words.count == 2 && ["!pair", "/pair", "pair"].contains(words[0]))
    }

    static func parse(_ raw: ChannelJSON, bot: ChannelBinding) -> ChannelEvent? {
        var event: ChannelEvent
        switch bot.platform {
        case .telegram:
            let m = raw.object("message")
            let sender = m.object("from")
            let room = m.object("chat")
            guard sender["is_bot"] as? Bool != true, ["private", "group", "supergroup"].contains(room.string("type")) else {
                return nil
            }
            let group = room.string("type") != "private"
            let msg = m.string("text").isEmpty ? m.string("caption") : m.string("text")
            let tag = "@" + bot.name
            let mentions =
                m.object("reply_to_message").object("from").string("id") == bot.botID
                || msg.split(whereSeparator: { $0.isWhitespace || ",，:：!！".contains($0) }).contains {
                    $0.lowercased() == tag.lowercased()
                }
            event = ChannelEvent(
                id: raw.string("update_id"), sender: sender.string("id"), room: room.string("id"),
                text: group ? msg.replacingOccurrences(of: tag, with: "", options: .caseInsensitive).trimmed : msg,
                group: group, mentioned: mentions, topic: m.string("message_thread_id"))
            if let photo = m.items("photo").last { event.images = [ChannelImage(location: photo.string("file_id"))] }
            let doc = m.object("document")
            if doc.string("mime_type").hasPrefix("image/") { event.images = [ChannelImage(location: doc.string("file_id"))] }
        case .discord:
            let author = raw.object("author")
            guard author["bot"] as? Bool != true, raw["webhook_id"] == nil, [0, 19].contains(raw["type"] as? Int ?? 0) else {
                return nil
            }
            let tag = "<@\(bot.botID)>"
            let nickname = "<@!\(bot.botID)>"
            let msg = raw.string("content")
            event = ChannelEvent(
                id: raw.string("id"), sender: author.string("id"), room: raw.string("channel_id"),
                text: msg.replacingOccurrences(of: tag, with: "").replacingOccurrences(of: nickname, with: "").trimmed,
                group: !raw.string("guild_id").isEmpty, mentioned: msg.contains(tag) || msg.contains(nickname))
            event.images = raw.items("attachments").filter { $0.string("content_type").hasPrefix("image/") }.map {
                ChannelImage(location: $0.string("url"))
            }
        case .slack:
            guard raw.string("team_id") == bot.team else { return nil }
            let m = raw.object("event")
            guard ["message", "app_mention"].contains(m.string("type")), ["", "file_share"].contains(m.string("subtype")),
                m["bot_id"] == nil
            else { return nil }
            let group = m.string("channel_type") != "im" && !m.string("channel").hasPrefix("D")
            let tag = "<@\(bot.botID)>"
            event = ChannelEvent(
                id: m.string("ts"), sender: m.string("user"), room: m.string("channel"),
                text: m.string("text").replacingOccurrences(of: tag, with: "").trimmed, group: group,
                mentioned: m.string("text").contains(tag),
                topic: group && m.string("thread_ts").isEmpty ? m.string("ts") : m.string("thread_ts"))
            event.images = m.items("files").filter { $0.string("mimetype").hasPrefix("image/") }.map {
                ChannelImage(
                    location: $0.string("url_private_download").isEmpty
                        ? $0.string("url_private") : $0.string("url_private_download"))
            }
        case .wechat:
            guard raw["message_type"] as? Int == 1, raw.string("group_id").isEmpty else { return nil }
            let items = raw.items("item_list")
            let id = raw.string("message_id")
            event = ChannelEvent(
                id: id.isEmpty ? items.first?.string("msg_id") ?? "" : id,
                sender: raw.string("from_user_id"), room: raw.string("from_user_id"),
                text: items.compactMap { $0.object("text_item")["text"] as? String }.joined(separator: "\n"),
                context: raw.string("context_token"))
            event.images = items.filter { $0["type"] as? Int == 2 }.map { ChannelWire.wechatImage($0.object("image_item")) }
        }
        guard !event.id.isEmpty, !event.sender.isEmpty, event.sender != bot.botID, !event.room.isEmpty else { return nil }
        return event
    }
}

enum ChannelFailure: Error {
    case credentials, conflict, invalidMedia, disconnected, expiredCode
    case rateLimit(Int)
    case permissions
}

struct ChannelWire {
    let http: HTTPClient
    init(http: HTTPClient = .shared) { self.http = http }

    static func trusted(_ url: URL, domains: [String], scheme: String = "https") -> Bool {
        guard let host = url.host()?.lowercased(), url.scheme == scheme, url.user == nil, url.password == nil,
            url.port == nil || url.port == 443
        else { return false }
        return domains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    static func wechatImage(_ item: ChannelJSON) -> ChannelImage {
        let media = item.object("media")
        var url = media.string("full_url")
        if url.isEmpty, !media.string("encrypt_query_param").isEmpty {
            var parts = URLComponents(string: "https://novac2c.cdn.weixin.qq.com/c2c/download")
            parts?.queryItems = [URLQueryItem(name: "encrypted_query_param", value: media.string("encrypt_query_param"))]
            url = parts?.url?.absoluteString ?? ""
        }
        var hex = item.string("aeskey")
        if hex.isEmpty, !media.string("aes_key").isEmpty {
            guard let data = Data(base64Encoded: media.string("aes_key")) else { return ChannelImage(location: "") }
            if data.count == 16 { return ChannelImage(location: url, key: data) }
            hex = String(decoding: data, as: UTF8.self)
        }
        if hex.isEmpty { return ChannelImage(location: url) }
        guard hex.count == 32, hex.allSatisfy(\.isHexDigit) else { return ChannelImage(location: "") }
        let bytes = stride(from: 0, to: 32, by: 2).compactMap { UInt8(hex.dropFirst($0).prefix(2), radix: 16) }
        return ChannelImage(location: url, key: Data(bytes))
    }

    // iLink's media wire format uses AES-128 with PKCS#7 padding. Credentials never go to the CDN.
    private static func mediaCipher(_ input: Data, key: Data, operation: CCOperation) throws -> Data {
        guard key.count == kCCKeySizeAES128 else { throw ChannelFailure.invalidMedia }
        var count = 0
        var buffer = Data(count: input.count + kCCBlockSizeAES128)
        let capacity = buffer.count
        let status = buffer.withUnsafeMutableBytes { destination in
            key.withUnsafeBytes { secret in
                input.withUnsafeBytes { source in
                    CCCrypt(
                        operation, CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                        secret.baseAddress, key.count, nil, source.baseAddress, input.count, destination.baseAddress, capacity,
                        &count)
                }
            }
        }
        guard status == kCCSuccess else { throw ChannelFailure.invalidMedia }
        return Data(buffer.prefix(count))
    }

    static func imageBytes(_ input: Data, key: Data?) throws -> Data {
        let result = try key.map { try mediaCipher(input, key: $0, operation: CCOperation(kCCDecrypt)) } ?? input
        guard result.count <= 10 * 1024 * 1024,
            result.starts(with: [137, 80, 78, 71]) || result.starts(with: [255, 216, 255]) || result.starts(with: Data("GIF8".utf8))
                || result.dropFirst(8).starts(with: Data("WEBP".utf8)),
            let source = CGImageSourceCreateWithData(result as CFData, nil), CGImageSourceGetCount(source) > 0
        else { throw ChannelFailure.invalidMedia }
        return result
    }

    @MainActor func request(_ bot: ChannelBinding, _ method: String, body: ChannelJSON? = nil, query: [URLQueryItem] = [])
        async throws -> ChannelJSON
    {
        try Task.checkCancellation()
        let base: String
        var headers = [String: String]()
        var json = body
        switch bot.platform {
        case .telegram:
            guard bot.token.range(of: #"^[0-9]{5,16}:[A-Za-z0-9_-]{20,}$"#, options: .regularExpression) != nil else {
                throw ChannelFailure.credentials
            }
            base = "https://api.telegram.org/bot" + bot.token
        case .discord:
            base = "https://discord.com/api/v10"
            headers["Authorization"] = "Bot " + bot.token
        case .slack:
            base = "https://slack.com/api"
            headers["Authorization"] = "Bearer " + (method == "apps.connections.open" ? bot.appToken : bot.token)
        case .wechat:
            guard let server = URL(string: bot.base), Self.trusted(server, domains: ["weixin.qq.com"]), server.query == nil,
                server.fragment == nil
            else { throw HiError.invalidServer }
            base = server.appending(path: "ilink/bot").absoluteString
            let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.68"
            headers["iLink-App-Id"] = "bot"
            headers["iLink-App-ClientVersion"] = String(format: "%08x", Int(version.filter(\.isNumber).prefix(8)) ?? 1)
            if !bot.token.isEmpty {
                headers["Authorization"] = "Bearer " + bot.token
                headers["AuthorizationType"] = "ilink_bot_token"
                headers["X-WECHAT-UIN"] = Data((0..<4).map { _ in UInt8.random(in: 0...255) }).base64EncodedString()
                json?["base_info"] = ["channel_version": version]
            }
        }
        guard var parts = URLComponents(string: base + "/" + method) else { throw HiError.invalidServer }
        if !query.isEmpty { parts.queryItems = query }
        guard let url = parts.url else { throw HiError.invalidServer }
        var req = URLRequest(url: url, timeoutInterval: 65)
        req.allHTTPHeaderFields = headers
        if let json {
            req.httpMethod = "POST"
            req.httpBody = method == "get_bot_qrcode" ? Data() : try JSONSerialization.data(withJSONObject: json)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await http.urlSession.data(for: req)
        try Task.checkCancellation()
        guard let status = (response as? HTTPURLResponse)?.statusCode, data.count <= 8 * 1024 * 1024 else {
            throw HiError.invalidResponse
        }
        if status == 401 { throw ChannelFailure.credentials }
        if status == 403 { throw ChannelFailure.permissions }
        if status == 409 { throw ChannelFailure.conflict }
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? ChannelJSON ?? [:]
        if status == 429 {
            throw ChannelFailure.rateLimit(
                min(300, max(2, obj.object("parameters")["retry_after"] as? Int ?? obj["retry_after"] as? Int ?? 10)))
        }
        try HTTPClient.check(response)
        guard !obj.isEmpty else { throw HiError.invalidResponse }
        if bot.platform == .wechat, (obj["ret"] as? Int ?? 0) != 0 || (obj["errcode"] as? Int ?? 0) != 0 {
            throw ChannelFailure.credentials
        }
        if bot.platform == .slack || bot.platform == .telegram {
            guard obj["ok"] as? Bool == true else {
                if ["invalid_auth", "token_revoked", "not_authed", "account_inactive"].contains(obj.string("error")) {
                    throw ChannelFailure.credentials
                }
                throw ChannelFailure.permissions
            }
        }
        return obj
    }

    @MainActor func image(_ item: ChannelImage, bot: ChannelBinding) async throws -> Data {
        let url: URL
        if bot.platform == .telegram {
            let info = try await request(bot, "getFile", body: ["file_id": item.location])
            let path = info.object("result").string("file_path")
            guard !path.isEmpty, !path.contains(".."),
                let location = URL(string: "https://api.telegram.org/file/bot" + bot.token + "/" + path)
            else { throw ChannelFailure.invalidMedia }
            url = location
        } else {
            let domains =
                bot.platform == .slack
                ? ["files.slack.com"]
                : bot.platform == .discord ? ["cdn.discordapp.com", "media.discordapp.net"] : ["cdn.weixin.qq.com"]
            guard let location = URL(string: item.location), Self.trusted(location, domains: domains) else {
                throw ChannelFailure.invalidMedia
            }
            url = location
        }
        var req = URLRequest(url: url)
        if bot.platform == .slack { req.setValue("Bearer " + bot.token, forHTTPHeaderField: "Authorization") }
        let limit = 10 * 1024 * 1024 + 16
        let (stream, response) = try await http.urlSession.bytes(for: req)
        try HTTPClient.check(response)
        guard response.expectedContentLength <= limit else { throw HiError.limit }
        var data = Data()
        for try await byte in stream {
            guard data.count < limit else { throw HiError.limit }
            data.append(byte)
        }
        return try Self.imageBytes(data, key: item.key)
    }
}

@MainActor
extension ChannelWire {
    func identify(_ input: ChannelBinding) async throws -> ChannelBinding {
        var bot = input
        guard !bot.token.trimmed.isEmpty, !bot.token.contains(where: { $0.isWhitespace || $0.isNewline }),
            !bot.appToken.contains(where: { $0.isWhitespace || $0.isNewline })
        else { throw ChannelFailure.credentials }
        switch bot.platform {
        case .telegram:
            let identity = try await request(bot, "getMe").object("result")
            guard identity["is_bot"] as? Bool == true else { throw ChannelFailure.credentials }
            bot.name = identity.string("username")
            bot.botID = identity.string("id")
            let webhook = try await request(bot, "getWebhookInfo").object("result")
            guard webhook.string("url").isEmpty else { throw ChannelFailure.conflict }
        case .discord:
            let identity = try await request(bot, "users/@me")
            guard identity["bot"] as? Bool == true else { throw ChannelFailure.credentials }
            bot.name = identity.string("username")
            bot.botID = identity.string("id")
        case .slack:
            guard bot.token.hasPrefix("xoxb-"), bot.appToken.hasPrefix("xapp-") else { throw ChannelFailure.credentials }
            let identity = try await request(bot, "auth.test", body: [:])
            bot.team = identity.string("team_id")
            bot.name = identity.string("user")
            bot.botID = identity.string("user_id")
            guard !bot.team.isEmpty else { throw ChannelFailure.credentials }
        case .wechat: throw ChannelFailure.credentials
        }
        guard !bot.botID.isEmpty, !bot.name.isEmpty else { throw ChannelFailure.credentials }
        return bot
    }

    func scan(_ publish: (String, Bool) -> Void) async throws -> ChannelBinding {
        var bot = ChannelBinding(platform: .wechat, token: "")
        let start = try await request(bot, "get_bot_qrcode", body: [:], query: [URLQueryItem(name: "bot_type", value: "3")])
        let qr = start.string("qrcode")
        let image = start.string("qrcode_img_content")
        guard !qr.isEmpty, !image.isEmpty else { throw HiError.invalidResponse }
        publish(image, false)
        let deadline = Date().addingTimeInterval(300)
        while Date() < deadline {
            try Task.checkCancellation()
            let result = try await request(bot, "get_qrcode_status", query: [URLQueryItem(name: "qrcode", value: qr)])
            switch result.string("status") {
            case "expired": throw ChannelFailure.expiredCode
            case "confirmed":
                bot.token = result.string("bot_token")
                bot.owner = result.string("ilink_user_id")
                bot.room = bot.owner
                bot.botID = result.string("ilink_bot_id")
                bot.name = bot.botID.isEmpty ? bot.platform.name : bot.botID
                if !result.string("baseurl").isEmpty { bot.base = result.string("baseurl") }
                guard bot.paired, !bot.token.isEmpty, let base = URL(string: bot.base),
                    Self.trusted(base, domains: ["weixin.qq.com"])
                else { throw HiError.invalidResponse }
                return bot
            case "scaned", "scanned": publish(image, true)
            default: break
            }
            try await Task.sleep(for: .seconds(1))
        }
        throw ChannelFailure.expiredCode
    }

    func poll(_ bot: ChannelBinding) async throws -> ([ChannelEvent], String) {
        if bot.platform == .wechat {
            let response = try await request(bot, "getupdates", body: ["get_updates_buf": bot.cursor])
            return (
                response.items("msgs").compactMap { ChannelEvent.parse($0, bot: bot) },
                response["get_updates_buf"] as? String ?? bot.cursor
            )
        }
        let updates = try await request(
            bot, "getUpdates", body: ["offset": Int64(bot.cursor) ?? 0, "timeout": 25, "allowed_updates": ["message"]]
        ).items("result")
        let next = updates.compactMap { Int64($0.string("update_id")) }.max().map { String($0 + 1) } ?? bot.cursor
        return (updates.compactMap { ChannelEvent.parse($0, bot: bot) }, next)
    }

    func send(_ text: String, to event: ChannelEvent, bot: ChannelBinding, progress: (Int) throws -> Void = { _ in }) async throws {
        guard bot.permits(event) else { throw HiError.refused }
        let maxLength = bot.platform == .discord ? 1900 : bot.platform == .wechat ? 1800 : 3800
        var remaining = text[...]
        let delivery = event.deliveryID
        var index = 0
        while !remaining.isEmpty {
            try Task.checkCancellation()
            var chunk = remaining.prefix(maxLength)
            while chunk.utf16.count > maxLength && chunk.count > 1 { chunk = chunk.prefix(chunk.count / 2) }
            let part = String(chunk)
            remaining = remaining.dropFirst(chunk.count)
            if index < event.completedParts {
                index += 1
                continue
            }
            switch bot.platform {
            case .telegram:
                var body: ChannelJSON = ["chat_id": event.room, "text": part, "link_preview_options": ["is_disabled": true]]
                if let topic = Int64(event.topic) { body["message_thread_id"] = topic }
                _ = try await request(bot, "sendMessage", body: body)
            case .discord:
                guard event.room.allSatisfy(\.isNumber) else { throw HiError.invalidResponse }
                _ = try await request(
                    bot, "channels/\(event.room)/messages", body: ["content": part, "allowed_mentions": ["parse": [String]()]])
            case .slack:
                var body: ChannelJSON = [
                    "channel": event.room, "text": part, "mrkdwn": false, "unfurl_links": false, "unfurl_media": false,
                ]
                if !event.topic.isEmpty { body["thread_ts"] = event.topic }
                _ = try await request(bot, "chat.postMessage", body: body)
            case .wechat:
                var msg: ChannelJSON = [
                    "from_user_id": "", "to_user_id": event.sender, "client_id": delivery + ":" + String(index),
                    "message_type": 2, "message_state": 2, "item_list": [["type": 1, "text_item": ["text": part]]],
                ]
                if !event.context.isEmpty { msg["context_token"] = event.context }
                _ = try await request(bot, "sendmessage", body: ["msg": msg])
            }
            index += 1
            try progress(index)
        }
    }

    // Subscribe before reading the backlog. Frames arriving during the request stay queued
    // on the socket and are deduplicated against the durable inbox by ChannelLink.
    func missedDirectMessages(_ bot: ChannelBinding) async throws -> [ChannelEvent] {
        guard bot.paired, !bot.cursor.isEmpty else { return [] }
        var cursor = bot.cursor
        var events = [ChannelEvent]()
        if bot.platform == .slack {
            var latest = ""
            for _ in 0..<10 {
                var query = [
                    URLQueryItem(name: "channel", value: bot.room), URLQueryItem(name: "oldest", value: cursor),
                    URLQueryItem(name: "limit", value: "100"),
                ]
                if !latest.isEmpty { query.append(URLQueryItem(name: "latest", value: latest)) }
                let data = try await request(bot, "conversations.history", query: query)
                let rows = data.items("messages")
                for var row in rows {
                    row["channel"] = bot.room
                    row["channel_type"] = "im"
                    if let event = ChannelEvent.parse(["team_id": bot.team, "event": row], bot: bot), bot.permits(event) {
                        events.append(event)
                    }
                }
                guard data["has_more"] as? Bool == true, let next = rows.last?.string("ts"), !next.isEmpty, latest != next else {
                    break
                }
                latest = next
            }
        } else if bot.platform == .discord {
            guard bot.room.allSatisfy(\.isNumber), UInt64(cursor) != nil else { throw HiError.invalidResponse }
            for _ in 0..<10 {
                try Task.checkCancellation()
                var req = URLRequest(
                    url: URL(string: "https://discord.com/api/v10/channels/\(bot.room)/messages?after=\(cursor)&limit=100")!,
                    timeoutInterval: 15)
                req.setValue("Bot " + bot.token, forHTTPHeaderField: "Authorization")
                let data = try await http.data(req, limit: 8 * 1024 * 1024)
                guard let rows = try JSONSerialization.jsonObject(with: data) as? [ChannelJSON] else {
                    throw HiError.invalidResponse
                }
                events += rows.compactMap { ChannelEvent.parse($0, bot: bot) }.filter(bot.permits)
                guard rows.count == 100, let highest = rows.compactMap({ UInt64($0.string("id")) }).max(),
                    highest > (UInt64(cursor) ?? 0)
                else { break }
                cursor = String(highest)
            }
        }
        return events.sorted { $0.id.compare($1.id, options: .numeric) == .orderedAscending }
    }

    func stream(_ bot: ChannelBinding, ready: () async throws -> Void, consume: (ChannelEvent) throws -> Void) async throws {
        let discord = bot.platform == .discord
        let base =
            discord
            ? "wss://gateway.discord.gg/?v=10&encoding=json"
            : try await request(bot, "apps.connections.open", body: [:]).string("url")
        guard let url = URL(string: base),
            Self.trusted(url, domains: discord ? ["gateway.discord.gg"] : ["slack.com", "slack.net"], scheme: "wss")
        else { throw HiError.invalidResponse }
        let socket = http.urlSession.webSocketTask(with: url)
        try await receive(bot, socket: socket, ready: ready, consume: consume)
    }

    func receive(
        _ bot: ChannelBinding, socket: URLSessionWebSocketTask, ready: () async throws -> Void,
        consume: (ChannelEvent) throws -> Void
    ) async throws {
        let discord = bot.platform == .discord
        socket.maximumMessageSize = 4 * 1024 * 1024
        socket.resume()
        let pump = ChannelSocket(socket: socket)
        defer { pump.stop() }
        try await withTaskCancellationHandler {
            while !Task.isCancelled {
                let message: URLSessionWebSocketTask.Message
                do { message = try await socket.receive() } catch {
                    if discord && socket.closeCode.rawValue == 4004 { throw ChannelFailure.credentials }
                    if discord && [4013, 4014].contains(socket.closeCode.rawValue) { throw ChannelFailure.permissions }
                    throw error
                }
                try Task.checkCancellation()
                let bytes: Data
                switch message {
                case .data(let data): bytes = data
                case .string(let text): bytes = Data(text.utf8)
                @unknown default: continue
                }
                guard let raw = try JSONSerialization.jsonObject(with: bytes) as? ChannelJSON else { continue }
                if discord {
                    if let seq = raw["s"] as? Int { pump.sequence = seq }
                    switch raw["op"] as? Int {
                    case 10:
                        guard let interval = raw.object("d")["heartbeat_interval"] as? Int, interval >= 1000 else {
                            throw HiError.invalidResponse
                        }
                        try await pump.send([
                            "op": 2,
                            "d": [
                                "token": bot.token, "intents": bot.groups ? 4608 : 4096,
                                "properties": ["os": "ios", "browser": "WanDot", "device": "WanDot"],
                            ],
                        ])
                        pump.start(milliseconds: interval)
                    case 1: try await pump.beat()
                    case 11: pump.acknowledged = true
                    case 7, 9: throw ChannelFailure.disconnected
                    case 0:
                        if raw.string("t") == "READY" { try await ready() }
                        if raw.string("t") == "MESSAGE_CREATE", let event = ChannelEvent.parse(raw.object("d"), bot: bot) {
                            try consume(event)
                        }
                    default: break
                    }
                } else {
                    if raw.string("type") == "hello" {
                        pump.start(milliseconds: 25000, ping: true)
                        try await ready()
                    }
                    if raw.string("type") == "disconnect" { throw ChannelFailure.disconnected }
                    if raw.string("type") == "events_api", let event = ChannelEvent.parse(raw.object("payload"), bot: bot) {
                        try consume(event)
                    }
                    if !raw.string("envelope_id").isEmpty { try await pump.send(["envelope_id": raw.string("envelope_id")]) }
                }
            }
        } onCancel: {
            socket.cancel(with: .goingAway, reason: nil)
        }
    }
}

@MainActor private final class ChannelSocket {
    let socket: URLSessionWebSocketTask
    var sequence: Int?
    var acknowledged = true
    var timer: Task<Void, Never>?
    init(socket: URLSessionWebSocketTask) { self.socket = socket }
    func send(_ object: ChannelJSON) async throws {
        let data = try JSONSerialization.data(withJSONObject: object)
        try await socket.send(.string(String(decoding: data, as: UTF8.self)))
    }
    func beat() async throws {
        acknowledged = false
        try await send(["op": 1, "d": sequence as Any? ?? NSNull()])
    }
    func start(milliseconds: Int, ping: Bool = false) {
        timer?.cancel()
        timer = Task { [weak self] in
            do {
                while !Task.isCancelled {
                    try await Task.sleep(for: .milliseconds(milliseconds))
                    guard let self, self.acknowledged else {
                        self?.stop()
                        return
                    }
                    if ping {
                        self.acknowledged = false
                        self.socket.sendPing { [weak self] error in
                            Task { @MainActor in self?.acknowledged = error == nil }
                        }
                    } else {
                        try await self.beat()
                    }
                }
            } catch { if !Task.isCancelled { self?.stop() } }
        }
    }
    func stop() {
        timer?.cancel()
        socket.cancel(with: .goingAway, reason: nil)
    }
}

// Direct delivery is restricted to the paired owner. Media hosts never receive bot credentials.
@MainActor extension ChannelWire {
    func sendPhoto(_ jpeg: Data, to bot: ChannelBinding) async throws {
        guard bot.enabled, bot.paired, jpeg.starts(with: [255, 216, 255]), jpeg.count <= 10 * 1024 * 1024 else {
            throw ChannelFailure.invalidMedia
        }
        try Task.checkCancellation()
        switch bot.platform {
        case .telegram, .discord:
            let telegram = bot.platform == .telegram
            guard bot.room.allSatisfy(\.isNumber) else { throw HiError.invalidResponse }
            if telegram && bot.token.range(of: #"^[0-9]{5,16}:[A-Za-z0-9_-]{20,}$"#, options: .regularExpression) == nil {
                throw ChannelFailure.credentials
            }
            let endpoint =
                telegram
                ? "https://api.telegram.org/bot\(bot.token)/sendPhoto" : "https://discord.com/api/v10/channels/\(bot.room)/messages"
            guard let url = URL(string: endpoint) else { throw HiError.invalidServer }
            var req = URLRequest(url: url)
            if !telegram { req.setValue("Bot " + bot.token, forHTTPHeaderField: "Authorization") }
            let boundary = UUID().uuidString
            req.httpMethod = "POST"
            req.setValue("multipart/form-data; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
            let firstName = telegram ? "chat_id" : "payload_json"
            let firstValue = telegram ? bot.room : "{}"
            let name = telegram ? "photo" : "files[0]"
            var body = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(firstName)\"\r\n\r\n\(firstValue)\r\n".utf8)
            body.append(
                Data(
                    "--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"photo.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n"
                        .utf8))
            body.append(jpeg)
            body.append(Data("\r\n--\(boundary)--\r\n".utf8))
            req.httpBody = body
            let response = try await http.data(req)
            guard let result = try JSONSerialization.jsonObject(with: response) as? ChannelJSON,
                telegram ? result["ok"] as? Bool == true : !result.string("id").isEmpty
            else { throw HiError.invalidResponse }
        case .slack:
            var req = URLRequest(url: URL(string: "https://slack.com/api/files.getUploadURLExternal")!)
            req.httpMethod = "POST"
            req.setValue("Bearer " + bot.token, forHTTPHeaderField: "Authorization")
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data("filename=photo.jpg&length=\(jpeg.count)".utf8)
            let response = try await http.data(req)
            guard let result = try JSONSerialization.jsonObject(with: response) as? ChannelJSON,
                result["ok"] as? Bool == true, let url = URL(string: result.string("upload_url")),
                Self.trusted(url, domains: ["files.slack.com"]), !result.string("file_id").isEmpty
            else { throw ChannelFailure.permissions }
            _ = try await upload(jpeg, to: url)
            _ = try await request(
                bot, "files.completeUploadExternal",
                body: ["files": [["id": result.string("file_id"), "title": "photo.jpg"]], "channel_id": bot.room])
        case .wechat:
            guard !bot.context.isEmpty else { throw ChannelFailure.permissions }
            let key = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
            let hex = key.map { String(format: "%02x", $0) }.joined()
            let file = Identifier.make()
            let encrypted = try Self.mediaCipher(jpeg, key: key, operation: CCOperation(kCCEncrypt))
            let digest = Insecure.MD5.hash(data: jpeg).map { String(format: "%02x", $0) }.joined()
            let result = try await request(
                bot, "getuploadurl",
                body: [
                    "filekey": file, "media_type": 1, "to_user_id": bot.owner,
                    "rawsize": jpeg.count, "rawfilemd5": digest, "filesize": encrypted.count, "no_need_thumb": true, "aeskey": hex,
                ])
            var address = result.string("upload_full_url")
            if address.isEmpty && !result.string("upload_param").isEmpty {
                var parts = URLComponents(string: "https://novac2c.cdn.weixin.qq.com/c2c/upload")
                parts?.queryItems = [
                    URLQueryItem(name: "encrypted_query_param", value: result.string("upload_param")),
                    URLQueryItem(name: "filekey", value: file),
                ]
                address = parts?.url?.absoluteString ?? ""
            }
            guard let url = URL(string: address), Self.trusted(url, domains: ["cdn.weixin.qq.com"]) else {
                throw ChannelFailure.invalidMedia
            }
            let uploaded = try await upload(encrypted, to: url)
            guard let param = uploaded.value(forHTTPHeaderField: "x-encrypted-param"), !param.isEmpty else {
                throw HiError.invalidResponse
            }
            let media: ChannelJSON = [
                "encrypt_query_param": param, "aes_key": Data(hex.utf8).base64EncodedString(), "encrypt_type": 1,
            ]
            let image: ChannelJSON = ["media": media, "mid_size": encrypted.count]
            let message: ChannelJSON = [
                "from_user_id": "", "to_user_id": bot.owner, "client_id": UUID().uuidString,
                "message_type": 2, "message_state": 2, "context_token": bot.context,
                "item_list": [["type": 2, "image_item": image]],
            ]
            _ = try await request(bot, "sendmessage", body: ["msg": message])
        }
    }

    private func upload(_ bytes: Data, to url: URL) async throws -> HTTPURLResponse {
        try Task.checkCancellation()
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = bytes
        req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let (_, response) = try await http.urlSession.data(for: req)
        try HTTPClient.check(response)
        guard let result = response as? HTTPURLResponse else { throw HiError.invalidResponse }
        return result
    }
}
