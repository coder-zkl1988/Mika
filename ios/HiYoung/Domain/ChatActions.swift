import Foundation
import UniformTypeIdentifiers

extension AppStore {
    func importFiles(_ urls: [URL], temporary: Bool = false) {
        guard !importing else { return }
        guard urls.count + draft.files.count <= 64 else { error = "每条消息最多添加 64 份附件。"; return }
        let context = generation, id = currentID, storage = vault(currentID)
        importing = true
        importTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if temporary { for url in urls { try? FileManager.default.removeItem(at: url) } }
                if self.generation == context { self.importing = false; self.importTask = nil }
            }
            for url in urls {
                do {
                    let item = try await storage.store(url, as: url.lastPathComponent, in: id)
                    try self.check(context)
                    var draft = self.drafts[id] ?? ChatDraft()
                    if !draft.files.contains(item) { draft.files.append(item) }
                    self.drafts[id] = draft
                } catch {
                    if !Task.isCancelled && self.generation == context { self.error = HiError.message(error) }
                }
            }
        }
    }

    func discardFile(_ file: Attachment) {
        draft.files.removeAll { $0 == file }
        if !(current?.files.contains { $0.sha256 == file.sha256 } ?? false),
           !draft.files.contains(where: { $0.sha256 == file.sha256 }) {
            vault(currentID).remove(file, in: currentID)
        }
    }

    func canReplyToCard(thread: String, lineID: String) -> Bool {
        guard currentID == thread, generatingID == nil, !importing, draft.text.isEmpty, draft.files.isEmpty,
              let last = current?.lines.last else { return false }
        return last.id == lineID && last.body.role == .assistant
    }

    func replyToCard(_ answer: String, thread: String, lineID: String) {
        guard canReplyToCard(thread: thread, lineID: lineID) else { return }
        draft.text = answer
        send()
    }

    func send() {
        guard canSend, generatingID == nil, !importing else { return }
        guard let model else { present(session == nil ? .account : .models); return }
        let question = draft.text.trimmed
        let files = draft.files
        let account = activeID == nil ? session != nil : inEnterprise(currentID)
        var item = current ?? Conversation(
            title: question.isEmpty ? (files.first?.name ?? "新对话") : String(question.split(whereSeparator: \.isNewline).first?.prefix(56) ?? ""),
            id: currentID, cloud: account
        )
        item.lines.append(ChatLine(body: VisibleMessage(.user, question, files: files)))
        item.model = model.label
        item.touch()
        do {
            try store(item, account: account)
            activeID = item.id
            if item.id == freshID { freshID = Identifier.make() }
            drafts.removeValue(forKey: item.id)
            if item.pending { synchronize() }
            requestAnswer(to: item, model: model)
        } catch { self.error = HiError.message(error) }
    }

    func retry() {
        guard generatingID == nil, let current, current.lines.last?.body.role == .user else { return }
        guard let model else { present(.models); return }
        requestAnswer(to: current, model: model)
    }

    func stopReply() {
        if generatingID != nil { lastReplyError = "已停止生成" }
        sendGeneration = UUID()
        replyTask?.cancel()
        replyTask = nil
        generatingID = nil
        streaming = ""
    }

    private func requestAnswer(to question: Conversation, model: ModelChoice) {
        let source = vault(question.id)
        let context = generation, job = UUID()
        sendGeneration = job
        lastReplyError = nil
        streaming = ""
        generatingID = question.id
        let service = ChatService(http: api.http)
        let custom = session == nil ? personal : nil
        let effort = enterprise.effort
        replyTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.sendGeneration == job {
                    self.generatingID = nil
                    self.streaming = ""
                    self.replyTask = nil
                }
            }
            do {
                let progress: @MainActor @Sendable (String) -> Void = { [weak self] text in
                    guard self?.sendGeneration == job else { return }
                    self?.streaming = text
                }
                let output: ChatOutput
                if self.session != nil {
                    output = try await self.authorized { session in
                        let target = ChatTarget(base: Server.api(session.origin), token: session.access, model: model, effort: effort)
                        return try await service.reply(to: question, target: target, vault: source, onText: progress)
                    }
                } else if let custom {
                    let target = ChatTarget(base: custom.base, token: custom.key, model: model, effort: custom.effort.parameter)
                    output = try await service.reply(to: question, target: target, vault: source, onText: progress)
                } else { throw HiError.missingModel }
                try self.check(context)
                guard self.sendGeneration == job, var latest = self.conversation(question.id),
                      latest.lines.last?.id == question.lines.last?.id else { throw CancellationError() }
                latest.lines.append(ChatLine(body: VisibleMessage(.assistant, output.text)))
                latest.lastUsage = output.usage
                latest.model = model.label
                latest.touch()
                try self.store(latest, account: self.inEnterprise(latest.id))
                if latest.pending { self.synchronize() }
            } catch {
                guard self.sendGeneration == job, !Task.isCancelled else { return }
                if case HiError.expired = error, self.session == nil {
                    self.lastReplyError = "个人模型未授权，请检查 API Key。"
                } else if case HiError.server(let status) = error, [400, 422].contains(status), custom?.effort.parameter != nil {
                    self.lastReplyError = "服务拒绝了请求（HTTP \(status)）。如果模型不支持当前推理强度，请切回「默认」后重新生成。"
                } else {
                    self.lastReplyError = HiError.message(error)
                }
            }
        }
    }
}
