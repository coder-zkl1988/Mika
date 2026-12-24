import Foundation

/// One phone grant. Conversation identifiers below are aliases, never arbitrary library IDs.
@MainActor final class DeviceTasks {
    private struct Upload {
        let name: String
        let size: Int
        var data = Data()
    }
    private var uploads = [String: Upload]()
    private var rows = [String: ChannelJSON]()
    private var order = [String]()
    private var threads = [String: String]()
    private var jobs = [String: Task<Void, Never>]()
    private var queued = [String: [String]]()
    private var generation = [String: UUID]()
    private let persistence: UserDefaults?
    private let receiptKey: String?
    private var previousRequests = Set<String>()
    private var receipts = [String: ChannelJSON]()

    init(persistence: UserDefaults? = nil, scope: String? = nil) {
        self.persistence = persistence
        // A pairing ticket or display name never grants access to another session's cache.
        receiptKey = scope.flatMap { $0.isEmpty ? nil : "wandot.device.taskReceipts.v2." + LocalDesktop.digest(Data($0.utf8)) }
        if let data = persistence?.data(forKey: "wandot.device.taskReceipts.v1"),
           let legacy = try? JSONSerialization.jsonObject(with: data) as? [String: ChannelJSON] {
            // Older records have no owner. Block replay without exposing their contents to any grant.
            previousRequests = Set(legacy.keys)
        }
        if let receiptKey, let data = persistence?.data(forKey: receiptKey),
           let decoded = try? JSONSerialization.jsonObject(with: data) as? [String: ChannelJSON] {
            receipts = decoded.filter { key, row in
                row["task_id"] as? String == key && UUID(uuidString: key) != nil &&
                    row["request_signature"] is String && ["done", "failed", "cancelled"].contains(row["status"] as? String)
            }
        }
    }

    func forgetReceipts() {
        if let receiptKey { persistence?.removeObject(forKey: receiptKey) }
        receipts.removeAll()
    }

    func reset() {
        for job in jobs.values { job.cancel() }
        jobs.removeAll(); queued.removeAll(); generation.removeAll()
        uploads.removeAll(); rows.removeAll(); order.removeAll(); threads.removeAll(); receipts.removeAll()
    }

    func respond(_ frame: ChannelJSON, app: AppStore) -> ChannelJSON {
        let id = frame["id"] as? String ?? ""
        func result(_ status: Int, _ body: ChannelJSON = [:]) -> ChannelJSON {
            ["type": "desk.result", "id": id, "status": status, "body": body]
        }
        guard UUID(uuidString: id) != nil, let path = frame["path"] as? String else { return result(400) }
        let parts = path.components(separatedBy: "/")
        let query = frame["query"] as? String ?? ""
        let body = frame["body"] as? ChannelJSON
        guard frame["body"] == nil || body != nil else { return result(400) }
        if parts.first == "uploads", let body {
            if parts.count == 1 {
                guard let name = body["name"] as? String, !name.isEmpty, name.utf8.count <= 255,
                      !name.contains("/"), name != ".", name != "..", !name.contains(String(UnicodeScalar(92))),
                      let size = body["size"] as? Int, size >= 0, uploads.count < 32,
                      size <= 200 * 1048576 - uploads.values.reduce(0, { $0 + $1.size }) else { return result(413) }
                let token = UUID().uuidString
                uploads[token] = Upload(name: name, size: size)
                return result(201, ["upload_id": token])
            }
            let token = parts[1]
            if parts.count == 3, parts[2] == "discard" { uploads[token] = nil; return result(200) }
            guard parts.count == 2, let offset = body["offset"] as? Int, uploads[token]?.data.count == offset,
                  let encoded = body["data"] as? String, let chunk = Data(base64Encoded: encoded), !chunk.isEmpty,
                  let size = uploads[token]?.size, offset + chunk.count <= size else { return result(400) }
            uploads[token]?.data.append(chunk)
            return result(200, ["next_offset": offset + chunk.count])
        }
        guard parts.first == "tasks" else { return result(403) }
        if parts.count == 1 {
            guard let body else {
                let cursor = query.components(separatedBy: "&before=")
                let start = cursor.count == 2 ? (order.firstIndex(of: cursor[1]).map { $0 + 1 } ?? 0) : 0
                let page = order.dropFirst(start).prefix(20)
                var response: ChannelJSON = ["tasks": page.compactMap { rows[$0] }]
                if start + page.count < order.count { response["next_before"] = page.last }
                return result(200, response)
            }
            guard let request = body["request_id"] as? String, UUID(uuidString: request) != nil,
                  let goal = body["goal"] as? String, goal.utf16.count <= 4000 else { return result(400) }
            guard Set(body.keys).isSubset(of: ["request_id", "conversation", "goal", "attachments"]),
                  body["attachments"] == nil || body["attachments"] is [String],
                  body["conversation"] == nil || body["conversation"] is String else { return result(400) }
            let tokens = body["attachments"] as? [String] ?? []
            guard tokens.count <= 9, Set(tokens).count == tokens.count else { return result(400) }
            let conversation = body["conversation"] as? String
            guard let signature = requestSignature(goal: goal, conversation: conversation, attachments: tokens) else { return result(400) }
            if let row = rows[request] ?? receipts[request] {
                guard row["request_signature"] as? String == signature else { return result(409) }
                return result(200, row)
            }
            guard !previousRequests.contains(request) else { return result(409) }
            let alias = conversation ?? UUID().uuidString
            guard body["conversation"] == nil || rows.values.contains(where: { $0["conversation"] as? String == alias }),
                  !jobs.keys.contains(where: { rows[$0]?["conversation"] as? String == alias }) else { return result(409) }
            guard !goal.trimmed.isEmpty || !tokens.isEmpty,
                  tokens.allSatisfy({ uploads[$0] != nil && uploads[$0]?.data.count == uploads[$0]?.size }) else { return result(400) }
            let files = tokens.compactMap { uploads.removeValue(forKey: $0) }
            let row: ChannelJSON = ["task_id": request, "goal": goal, "conversation": alias, "status": "running",
                                    "started_at_ms": Int64(Date().timeIntervalSince1970 * 1000),
                                    "request_signature": signature]
            rows[request] = row; order.insert(request, at: 0)
            launch(request, alias, goal, files, app)
            return result(201, row)
        }
        let key = parts[1]
        if parts.count == 2 && body == nil, let row = rows[key] ?? receipts[key] { return result(200, row) }
        // An archived receipt can never restore a job, become an active thread, or accept a write.
        guard let row = rows[key], let alias = row["conversation"] as? String else { return result(404) }
        guard parts.count == 3 else { return result(404) }
        if parts[2] == "export", body == nil, query == "offset=0", let data = try? JSONSerialization.data(withJSONObject: row) {
            return result(200, ["data": data.base64EncodedString(), "size": data.count, "offset": 0,
                                "next_offset": NSNull(), "sha256": LocalDesktop.digest(data)])
        }
        guard let body else { return result(400) }
        let waiting = row["status"] as? String == "waiting_for_answer"
        if parts[2] == "cancel", jobs[key] != nil || waiting {
            generation[key] = nil; jobs.removeValue(forKey: key)?.cancel(); queued[key] = nil
            rows[key]?["status"] = "cancelled"; rows[key]?["question"] = nil; rows[key]?["options"] = nil
            persistTerminal(key)
            return result(200)
        }
        guard let text = body["text"] as? String, !text.trimmed.isEmpty, text.utf16.count <= 4000 else { return result(400) }
        if parts[2] == "answer", waiting {
            launch(key, alias, text, [], app); return result(200)
        }
        if parts[2] == "steer", jobs[key] != nil, (queued[key]?.count ?? 0) < 8 {
            queued[key, default: []].append(text); return result(202)
        }
        return result(409)
    }

    private func launch(_ key: String, _ alias: String, _ goal: String, _ files: [Upload], _ app: AppStore) {
        let stamp = UUID(); generation[key] = stamp
        rows[key]?["status"] = "running"; rows[key]?["question"] = nil; rows[key]?["options"] = nil
        jobs[key] = Task { [weak self] in
            guard let self else { return }
            defer { if generation[key] == stamp { jobs[key] = nil; queued[key] = nil } }
            do {
                let response = try await app.answerExternal(title: goal, text: goal, threadID: threads[alias],
                    documents: files.map { ($0.name, $0.data) }, trustedOwner: true, allowTools: true) { [weak self] update in
                        guard let self, self.generation[key] == stamp else { return }
                        self.rows[key]?["progress"] = String(update.suffix(2048))
                    }
                guard generation[key] == stamp else { return }
                threads[alias] = response.id
                rows[key]?["progress"] = nil
                if let extra = queued.removeValue(forKey: key), !extra.isEmpty {
                    launch(key, alias, extra.joined(separator: " "), [], app); return
                }
                let surface = MobileSurface.read(response.text)
                if let choice = surface.cards.first(where: { $0.decision }) {
                    rows[key]?["status"] = "waiting_for_answer"; rows[key]?["question"] = choice.title
                    rows[key]?["options"] = choice.labels; rows[key]?["answer"] = surface.prose
                } else {
                    rows[key]?["status"] = "done"; rows[key]?["answer"] = surface.plain
                    persistTerminal(key)
                }
            } catch {
                guard generation[key] == stamp else { return }
                rows[key]?["status"] = "failed"; rows[key]?["reason"] = HiError.message(error)
                persistTerminal(key)
            }
        }
    }

    private func persistTerminal(_ key: String) {
        guard let row = rows[key], let status = row["status"] as? String,
              ["done", "failed", "cancelled"].contains(status), let receiptKey, let persistence else { return }
        receipts[key] = row
        let ordered = receipts.sorted {
            startedMillis($0.value) > startedMillis($1.value)
        }.prefix(32)
        var trimmed = [String: ChannelJSON]()
        for (key, value) in ordered { trimmed[key] = value }
        receipts = trimmed
        if let data = try? JSONSerialization.data(withJSONObject: receipts) {
            persistence.set(data, forKey: receiptKey)
        }
    }

    private func requestSignature(goal: String, conversation: String?, attachments: [String]) -> String? {
        let values: [String?] = [goal, conversation] + attachments.map(Optional.some)
        // A missing conversation means a new thread and must differ from a supplied alias.
        guard let data = try? JSONEncoder().encode(values) else { return nil }
        return LocalDesktop.digest(data)
    }

    private func startedMillis(_ row: ChannelJSON) -> Int64 {
        if let value = row["started_at_ms"] as? Int64 { return value }
        if let value = row["started_at_ms"] as? NSNumber { return value.int64Value }
        return 0
    }

}
