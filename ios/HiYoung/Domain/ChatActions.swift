import Foundation
import UniformTypeIdentifiers

extension AppStore {
    func importFiles(_ urls: [URL], temporary: Bool = false) {
        guard !importing else { return }
        guard urls.count + draft.files.count <= 64 else { error = L10n.text("每条消息最多添加 64 份附件。", "每則訊息最多新增 64 份附件。", "Add up to 64 attachments per message."); return }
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
        send(learn: false)
    }

    func send(learn: Bool = true) {
        guard canSend, generatingID == nil, !importing, !restoringBackup else { return }
        guard let model else { present(session == nil ? .account : .models); return }
        let rawQuestion = draft.text.trimmed
        let question: String
        if let quote = quotedText?.trimmed, !quote.isEmpty {
            let quotedBlock = quote.split(separator: "\n", omittingEmptySubsequences: false).prefix(4).map { "> \($0)" }.joined(separator: "\n")
            question = rawQuestion.isEmpty ? quotedBlock : "\(quotedBlock)\n\n\(rawQuestion)"
        } else {
            question = rawQuestion
        }
        let files = draft.files
        let account = activeID == nil ? session != nil : inEnterprise(currentID)
        var item = current ?? Conversation(
            title: question.isEmpty ? (files.first?.name ?? L10n.text("新对话", "新對話", "New chat")) : String(question.split(whereSeparator: \.isNewline).first?.prefix(56) ?? ""),
            id: currentID, cloud: account
        )
        if current == nil, let activeProjectID {
            item.projectID = activeProjectID
        }
        item.lines.append(ChatLine(body: VisibleMessage(.user, question, files: files)))
        item.model = model.label
        item.touch()
        do {
            try store(item, account: account)
            activeID = item.id
            quotedText = nil
            if item.id == freshID { freshID = Identifier.make() }
            drafts.removeValue(forKey: item.id)
            if item.pending { synchronize() }
            let mayLearn = learn && (session == nil || item.hasCloudCopy) && workspace.autoRemember != false
            requestAnswer(to: item, model: model, utterance: mayLearn ? rawQuestion : nil)
        } catch { self.error = HiError.message(error) }
    }

    func retry() {
        guard generatingID == nil, let current, current.lines.last?.body.role == .user else { return }
        guard let model else { present(.models); return }
        requestAnswer(to: current, model: model)
    }

    func editAndResend(threadID: String, lineID: String, newText: String) {
        let trimmed = newText.trimmed
        guard !trimmed.isEmpty, generatingID == nil, var thread = conversation(threadID),
              let index = thread.lines.firstIndex(where: { $0.id == lineID }),
              thread.lines[index].body.role == .user else { return }
        guard let model else { present(.models); return }
        let files = thread.lines[index].body.files
        thread.lines = Array(thread.lines.prefix(index)) + [ChatLine(id: lineID, body: VisibleMessage(.user, trimmed, files: files))]
        thread.model = model.label
        thread.touch()
        do {
            try store(thread, account: inEnterprise(thread.id))
            if thread.pending { synchronize() }
            requestAnswer(to: thread, model: model)
        } catch { self.error = HiError.message(error) }
    }

    func regenerateLastReply(threadID: String) {
        guard generatingID == nil, var thread = conversation(threadID),
              thread.lines.last?.body.role == .assistant else { return }
        guard let model else { present(.models); return }
        thread.lines.removeLast()
        guard thread.lines.last?.body.role == .user else { return }
        thread.touch()
        do {
            try store(thread, account: inEnterprise(thread.id))
            if thread.pending { synchronize() }
            requestAnswer(to: thread, model: model)
        } catch { self.error = HiError.message(error) }
    }

    func stopReply() {
        if generatingID != nil { lastReplyError = L10n.text("已停止生成", "已停止產生", "Generation stopped") }
        sendGeneration = UUID()
        replyTask?.cancel()
        replyTask = nil
        generatingID = nil
        streaming = ""
    }

    private func requestAnswer(to question: Conversation, model: ModelChoice, utterance: String? = nil) {
        let source = vault(question.id)
        let context = generation, job = UUID()
        sendGeneration = job
        lastReplyError = nil
        streaming = ""
        generatingID = question.id
        let service = ChatService(http: api.http)
        let custom = session == nil ? personal : nil
        let effort = enterprise.effort
        let customNick = workspace.persona.nickname.trimmed
        let assistantNickname = customNick.isEmpty ? nil : PersonaPromptBuilder.nickname(customNick)
        let addendum = workspace.systemAddendum(fallbackAssistantName: assistantNickname ?? "WanDot")
        let tools = boundMCPTools()
        let providerName = session?.tenantName ?? (custom?.base.host() ?? "Personal")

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
                        let target = ChatTarget(
                            base: Server.api(session.origin), token: session.access, model: model, effort: effort,
                            systemAddendum: addendum, assistantNickname: assistantNickname, mcpTools: tools
                        )
                        return try await service.reply(to: question, target: target, vault: source, onText: progress)
                    }
                } else if let custom {
                    let target = ChatTarget(
                        base: custom.base, token: custom.key, model: model, effort: custom.effort.parameter,
                        systemAddendum: addendum, assistantNickname: assistantNickname, mcpTools: tools
                    )
                    output = try await service.reply(to: question, target: target, vault: source, onText: progress)
                } else { throw HiError.missingModel }
                try self.check(context)
                guard self.sendGeneration == job, var latest = self.conversation(question.id),
                      latest.lines.last?.id == question.lines.last?.id else { throw CancellationError() }
                latest.lines.append(ChatLine(body: VisibleMessage(.assistant, output.text)))
                latest.lastUsage = output.usage
                if let usage = output.usage {
                    let prev = latest.totalUsage ?? TokenUsage(input: 0, output: 0)
                    latest.totalUsage = TokenUsage(input: prev.input + usage.input, output: prev.output + usage.output)
                    self.recordUsage(conversationID: latest.id, provider: providerName, model: model.label, usage: usage)
                }
                latest.model = model.label
                latest.touch()
                try self.store(latest, account: self.inEnterprise(latest.id))
                if latest.pending { self.synchronize() }
                if let utterance, let line = latest.lines.last {
                    self.learnAfterReply(utterance, thread: latest.id, line: line.id, model: model, personalModel: custom)
                }
            } catch {
                guard self.sendGeneration == job, !Task.isCancelled else { return }
                if case HiError.expired = error, self.session == nil {
                    self.lastReplyError = L10n.text("个人模型未授权，请检查 API Key。", "個人模型未授權，請檢查 API Key。", "The personal model rejected your credentials. Check the API key.")
                } else if case HiError.server(let status) = error, [400, 422].contains(status), custom?.effort.parameter != nil {
                    self.lastReplyError = L10n.text("服务拒绝了请求（HTTP \(status)）。如果模型不支持当前推理强度，请切回「默认」后重新生成。", "服務拒絕了請求（HTTP \(status)）。如果模型不支援目前的推理強度，請切回「預設」後重新產生。", "The server rejected the request (HTTP \(status)). If the model does not support this reasoning effort, switch to Default and regenerate.")
                } else {
                    self.lastReplyError = HiError.message(error)
                }
            }
        }
    }
}
