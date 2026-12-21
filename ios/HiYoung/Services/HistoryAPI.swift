import Foundation

struct HistoryPage: Decodable, Sendable {
    let items: [RemoteThread]
    let next: Int64
    let more: Bool

    func validate(after: Int64) throws {
        guard items.count <= 50, !items.isEmpty || !more else { throw HiError.invalidResponse }
        var cursor = after
        for item in items {
            try item.validate()
            guard item.revision > cursor else { throw HiError.invalidResponse }
            cursor = item.revision
        }
        guard next == cursor else { throw HiError.invalidResponse }
    }
}

enum HistoryReply: Sendable {
    case saved(RemoteThread), conflict(RemoteThread), missing(Set<String>)
}

struct HistoryChange: Codable, Sendable {
    let id: String
    let base: Int64
    let deleted: Bool
    let title: String
    let messages: [VisibleMessage]

    init(_ thread: Conversation) throws {
        guard let id = thread.remoteID, id.isHex(32), thread.revision >= 0 else { throw HiError.invalidResponse }
        self.id = id
        base = thread.revision
        deleted = thread.removing
        title = deleted ? "" : thread.title
        messages = deleted ? [] : thread.messages
        try RemoteThread(id: id, revision: 1, updated: 0, title: title, messages: messages, deleted: deleted).validate()
    }
}

extension HarnessAPI {
    func history(_ session: EnterpriseSession, after: Int64) async throws -> HistoryPage {
        let url = Server.api(session.origin).appending(path: "chat-history")
            .appending(queryItems: [URLQueryItem(name: "after", value: String(after))])
        let data = try await http.data(http.request(url, token: session.access))
        let page = try JSONDecoder().decode(HistoryPage.self, from: data)
        try page.validate(after: after)
        return page
    }

    func send(_ thread: Conversation, session: EnterpriseSession) async throws -> HistoryReply {
        let change = try HistoryChange(thread)
        let payload = try JSONEncoder().encode(change)
        guard payload.count <= 2 * 1024 * 1024 else { throw HiError.limit }
        let request = http.request(Server.api(session.origin).appending(path: "chat-history"),
                                   token: session.access, json: payload)
        struct Reply: Decodable { let status: String; let item: RemoteThread?; let missing: [String]? }
        let reply = try JSONDecoder().decode(Reply.self, from: await http.data(request))
        if reply.status == "missing" {
            let hashes = Set(reply.missing ?? [])
            guard !change.deleted, !hashes.isEmpty, hashes.isSubset(of: Set(thread.files.map(\.sha256)))
            else { throw HiError.invalidResponse }
            return .missing(hashes)
        }
        guard let remote = reply.item, remote.id == change.id else { throw HiError.invalidResponse }
        try remote.validate()
        if reply.status == "conflict" { return .conflict(remote) }
        guard reply.status == "saved", remote.deleted == change.deleted, remote.title == change.title,
              remote.revision >= change.base, remote.messages == change.messages else { throw HiError.invalidResponse }
        return .saved(remote)
    }

    private func transfer(_ session: EnterpriseSession, remote: String, file: Attachment) throws -> URLRequest {
        try file.validate()
        guard remote.isHex(32) else { throw HiError.corruptFile }
        let url = Server.api(session.origin).appending(path: "chat-history/files/\(remote)/\(file.sha256)")
        var request = http.request(url, token: session.access)
        request.timeoutInterval = 120
        return request
    }

    func upload(_ file: Attachment, thread: Conversation, vault: Vault, session: EnterpriseSession) async throws {
        guard let remote = thread.remoteID else { throw HiError.invalidResponse }
        var request = try transfer(session, remote: remote, file: file)
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let url = try await vault.validFile(file, in: thread.id)
        let (data, response) = try await http.urlSession.upload(for: request, fromFile: url)
        try HTTPClient.check(response)
        struct Receipt: Decodable { let size: Int64; let sha256: String }
        let receipt = try JSONDecoder().decode(Receipt.self, from: data)
        guard receipt.size == file.size, receipt.sha256 == file.sha256 else { throw HiError.corruptFile }
    }

    func download(_ file: Attachment, remote: String, local: String, vault: Vault, session: EnterpriseSession) async throws {
        var request = try transfer(session, remote: remote, file: file)
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
        let (url, response) = try await http.urlSession.download(for: request)
        defer { try? FileManager.default.removeItem(at: url) }
        try HTTPClient.check(response)
        if response.expectedContentLength >= 0 && response.expectedContentLength != file.size { throw HiError.corruptFile }
        _ = try await vault.store(url, as: file.name, in: local, expected: file)
    }
}

extension Library {
    /// Keep a content-free tombstone in the outbox until the server confirms deletion.
    /// Originals remain readable immediately, even if the phone is offline.
    mutating func requestRemoval(_ id: String) -> String? {
        guard let old = threads.first(where: { $0.id == id && $0.hasCloudCopy }),
              let remote = old.remoteID else { return nil }
        let purge = detach(remote)
        var tombstone = Conversation(title: "")
        tombstone.remoteID = remote
        tombstone.revision = old.revision
        tombstone.removing = true
        tombstone.isOriginal = false
        threads.append(tombstone)
        return purge
    }

    /// Returns the local folder to purge only after the metadata commit succeeds.
    mutating func detach(_ remote: String) -> String? {
        guard let i = threads.firstIndex(where: { $0.remoteID == remote }) else { return nil }
        if threads[i].isOriginal {
            threads[i].remoteID = nil
            threads[i].sourceID = nil
            threads[i].revision = 0
            threads[i].removing = false
            threads[i].pending = false
            return nil
        }
        return threads.remove(at: i).id
    }

    /// Revision conflicts fork unsent edits. A remote tombstone never republishes local originals.
    mutating func merge(_ remote: RemoteThread) throws -> String? {
        try remote.validate()
        guard let i = threads.firstIndex(where: { $0.remoteID == remote.id }) else {
            let flags = pendingThreadFlags?.first { $0.id == remote.id }
            if flags != nil { pendingThreadFlags?.removeAll { $0.id == remote.id } }
            if !remote.deleted {
                var arrived = Conversation(remote: remote)
                arrived.pinned = flags?.pinned ?? false
                arrived.archived = flags?.archived ?? false
                arrived.projectID = flags?.projectID
                threads.append(arrived)
            }
            return nil
        }
        guard remote.revision > threads[i].revision else { return nil }
        if remote.deleted { return detach(remote.id) }
        if threads[i].removing {
            threads[i].revision = remote.revision
        } else if threads[i].matches(remote) {
            threads[i].pending = false
            threads[i].revision = remote.revision
            threads[i].updated = remote.updated
        } else if threads[i].pending {
            threads[i].remoteID = Identifier.make()
            threads[i].revision = 0
            threads.append(Conversation(remote: remote))
        } else if threads[i].isOriginal && !remote.messages.starts(with: threads[i].messages) {
            // A rewritten desktop transcript cannot silently replace the native original.
            _ = detach(remote.id)
            threads.append(Conversation(remote: remote))
        } else {
            let prefix = threads[i].lines
            threads[i].lines = remote.messages.enumerated().map { index, item in
                if index < prefix.count, prefix[index].body == item { return prefix[index] }
                return ChatLine(body: item)
            }
            threads[i].revision = remote.revision
            threads[i].updated = remote.updated
            threads[i].title = remote.title
        }
        return nil
    }

    /// A reply may arrive after the user has added another message.
    mutating func acknowledge(_ sent: Conversation, saved: RemoteThread) -> String? {
        guard sent.remoteID == saved.id, let i = threads.firstIndex(where: { $0.remoteID == saved.id }) else { return nil }
        if saved.deleted { return detach(saved.id) }
        threads[i].revision = saved.revision
        if !threads[i].removing && threads[i].matches(saved) {
            threads[i].pending = false
            threads[i].updated = saved.updated
        }
        return nil
    }
}
