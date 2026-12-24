import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

struct ChatTarget: Sendable {
    let base: URL
    let token: String
    let model: ModelChoice
    var effort: String?
    var systemAddendum: String? = nil
    var assistantNickname: String? = nil
    var mcpTools: [MCPBoundTool] = []
}

struct ChatOutput: Sendable {
    let text: String
    let usage: TokenUsage?
}

struct ParsedToolCall: Sendable, Equatable {
    var id: String = ""
    var name: String = ""
    var arguments: String = ""
}

private typealias Object = [String: Any]

/// Only renderable assistant output is collected. Tool payloads, internal reasoning and raw errors stay out of chat.
struct ReplyParser {
    var text = ""
    var usage: TokenUsage?
    var finished = false
    var toolCalls: [Int: ParsedToolCall] = [:]

    var orderedToolCalls: [ParsedToolCall] {
        toolCalls.keys.sorted().compactMap { key in
            let item = toolCalls[key]
            guard let item, !item.name.isEmpty else { return nil }
            return item
        }
    }

    mutating func parse(_ data: Data) throws {
        guard let event = try JSONSerialization.jsonObject(with: data) as? Object else { throw HiError.invalidResponse }
        let type = event["type"] as? String
        if event["error"] is Object || ["response.failed", "error", "response.incomplete"].contains(type ?? "") {
            throw HiError.interrupted
        }
        let response = event["response"] as? Object ?? event
        if let values = response["usage"] as? Object {
            let input = (values["input_tokens"] ?? values["prompt_tokens"]) as? Int
            let output = (values["output_tokens"] ?? values["completion_tokens"]) as? Int
            if let input, let output { usage = TokenUsage(input: input, output: output) }
        }
        if let choice = (event["choices"] as? [Object])?.first {
            if let delta = choice["delta"] as? Object {
                if let segment = delta["content"] as? String { text += segment }
                if let calls = delta["tool_calls"] as? [Object] {
                    accumulateToolCalls(calls, append: true)
                }
            }
            if let message = choice["message"] as? Object {
                if let content = message["content"] as? String { text = content }
                if let calls = message["tool_calls"] as? [Object] {
                    accumulateToolCalls(calls, append: false)
                }
            }
            if choice["finish_reason"] is String { finished = true }
        }
        if type == "response.output_text.delta" || type == "response.refusal.delta" { text += event["delta"] as? String ?? "" }
        if type == "response.completed" || response["status"] as? String == "completed" { finished = true }
        if let output = response["output"] as? [Object] {
            for (index, item) in output.enumerated() where item["type"] as? String == "function_call" {
                guard let id = item["call_id"] as? String, let name = item["name"] as? String,
                      let args = item["arguments"] as? String else { throw HiError.invalidResponse }
                toolCalls[index] = ParsedToolCall(id: id, name: name, arguments: args)
            }
        }
        if text.isEmpty, let output = response["output"] as? [Object] {
            let blocks = output.filter { $0["type"] as? String == "message" }.flatMap { $0["content"] as? [Object] ?? [] }
            text = blocks.compactMap { ($0["text"] ?? $0["refusal"]) as? String }.joined()
        }
        if text.isEmpty, let plain = response["output_text"] as? String { text = plain }
        guard text.utf8.count <= 2 * 1024 * 1024 else { throw HiError.limit }
    }

    private mutating func accumulateToolCalls(_ calls: [Object], append: Bool) {
        for (fallbackIdx, call) in calls.enumerated() {
            let idx = call["index"] as? Int ?? fallbackIdx
            var entry = toolCalls[idx] ?? ParsedToolCall()
            if let id = call["id"] as? String, !id.isEmpty { entry.id = id }
            if let fn = call["function"] as? Object {
                if let name = fn["name"] as? String {
                    entry.name = append ? entry.name + name : name
                }
                if let args = fn["arguments"] as? String {
                    entry.arguments = append ? entry.arguments + args : args
                }
            }
            toolCalls[idx] = entry
        }
    }

    mutating func event(_ value: String) throws {
        if value == "[DONE]" { finished = true; return }
        try parse(Data(value.utf8))
    }

    func output() throws -> ChatOutput {
        guard !text.trimmed.isEmpty else { throw HiError.noReply }
        return ChatOutput(text: text, usage: usage)
    }
}

struct ChatService: Sendable {
    var http = HTTPClient.shared

    private func jpeg(_ url: URL) throws -> String {
        "data:image/jpeg;base64," + (try Self.jpegData(url)).base64EncodedString()
    }

    static func jpegData(_ url: URL) throws -> Data {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1700,
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw HiError.unsupported }
        let result = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(result, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw HiError.unsupported }
        CGImageDestinationAddImage(dest, thumb, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw HiError.unsupported }
        return result as Data
    }

    private func excerpt(_ url: URL, file: Attachment) throws -> String? {
        if file.type.conforms(to: .pdf) {
            guard let document = PDFDocument(url: url), !document.isLocked else { throw HiError.unsupported }
            var result = ""
            for index in 0..<min(300, document.pageCount) {
                try Task.checkCancellation()
                if let text = document.page(at: index)?.string { result += text + "\n" }
                if result.count >= 48_000 { break }
            }
            guard !result.trimmed.isEmpty else { throw HiError.detail(L10n.text("这份 PDF 没有可提取的文字，请改用文本版或上传页面图片。", "這份 PDF 沒有可擷取的文字，請改用文字版或上傳頁面圖片。", "This PDF has no extractable text. Use a text-based PDF or upload page images.")) }
            return String(result.prefix(48_000))
        }
        if file.type.conforms(to: .text) || ["json", "md", "csv", "log"].contains((file.name as NSString).pathExtension.lowercased()) {
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let bytes = try handle.read(upToCount: 160_000) ?? Data()
            return String(String(decoding: bytes, as: UTF8.self).prefix(48_000))
        }
        return nil
    }

    private func content(_ message: VisibleMessage, target: ChatTarget, vault: Vault, localID: String,
                         includeFiles: Bool) throws -> Any {
        var text = message.text
        var images = [Object]()
        for file in message.files {
            let label = "\n[附件：\(file.name)]"
            guard includeFiles, message.role == .user else { text += label; continue }
            do {
                let url = try vault.file(file, in: localID)
                guard vault.available(file, in: localID) else { throw HiError.missingFile }
                if file.type.conforms(to: .image), target.model.vision {
                    guard images.count < 6 else { throw HiError.detail(L10n.text("每次最多向模型发送 6 张图片。", "每次最多向模型傳送 6 張圖片。", "Send at most 6 images to the model per message.")) }
                    let uri = try jpeg(url)
                    if target.model.responses { images.append(["type": "input_image", "image_url": uri]) }
                    else { images.append(["type": "image_url", "image_url": ["url": uri]]) }
                } else if let extract = try excerpt(url, file: file) {
                    text += label + "\n" + extract + "\n[附件结束]"
                } else {
                    text += "\n[仅提供附件名，未向模型发送文件内容：\(file.name)]"
                }
                guard text.utf8.count < 640_000 else { throw HiError.detail(L10n.text("附件中的文字过多，请分次发送。", "附件中的文字過多，請分次傳送。", "The attachments contain too much text. Send them in smaller batches.")) }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                throw HiError.detail("「\(file.name)」\(HiError.message(error))")
            }
        }
        if images.isEmpty { return text }
        if !text.isEmpty { images.insert(["type": target.model.responses ? "input_text" : "text", "text": text], at: 0) }
        return images
    }

    func payload(_ thread: Conversation, target: ChatTarget, vault: Vault) throws -> Data {
        let namedTools = MCPBoundTool.assignUniqueNames(target.model.tools == false ? [] : target.mcpTools)
        let messages = try prepareMessages(thread, target: target, vault: vault)
        return try buildPayload(messages, target: target, namedTools: namedTools)
    }

    private func prepareMessages(_ thread: Conversation, target: ChatTarget, vault: Vault) throws -> [Object] {
        let model = target.model
        let basePrompt: String
        if let nick = target.assistantNickname?.trimmed, !nick.isEmpty {
            basePrompt = "You are \(nick) (WanDot / 新氧豌豆 in Chinese), the user's mobile assistant.\n" + MobileSurface.instructions
        } else {
            basePrompt = "You are WanDot (新氧豌豆 in Chinese), the user's mobile assistant.\n" + MobileSurface.instructions
        }
        let fullInstruction: String
        if let addendum = target.systemAddendum?.trimmed, !addendum.isEmpty {
            fullInstruction = basePrompt + "\n\n" + addendum
        } else {
            fullInstruction = basePrompt
        }
        var instruction: Object = ["role": "system", "content": fullInstruction]
        if model.responses { instruction["type"] = "message" }
        var messages = [instruction]
        for line in thread.lines.suffix(80) {
            try Task.checkCancellation()
            let input = try content(line.body, target: target, vault: vault, localID: thread.id,
                                    includeFiles: line.id == thread.lines.last?.id)
            var message: Object = ["role": line.body.role.rawValue, "content": input]
            if model.responses { message["type"] = "message" }
            messages.append(message)
        }
        return messages
    }

    private func buildPayload(_ messages: [Object], target: ChatTarget,
                              namedTools: [(name: String, bound: MCPBoundTool)], browser: Bool = false, phone: Bool = false) throws -> Data {
        let model = target.model
        var body: Object = ["model": model.id, "stream": model.streams]
        body[model.responses ? "input" : "messages"] = messages
        if model.responses { body["store"] = false }
        var tools: [Object] = model.responses || model.tools == false ? [] : namedTools.map { $0.bound.openAIToolDefinition(named: $0.name) }
        if browser && model.tools != false { tools.append(BrowserAgent.definition(responses: model.responses)) }
        if phone && model.tools != false { tools.append(PhoneSession.definition(responses: model.responses)) }
        if !tools.isEmpty { body["tools"] = tools }
        if let effort = target.effort, model.efforts.contains(effort) {
            if model.responses { body["reasoning"] = ["effort": effort] }
            else { body["reasoning_effort"] = effort }
        }
        let json = try JSONSerialization.data(withJSONObject: body)
        guard json.count <= 28_000_000 else { throw HiError.limit }
        return json
    }

    func reply(to thread: Conversation, target: ChatTarget, vault: Vault,
               browser: BrowserAgent? = nil, phone: PhoneSession? = nil,
               onProgress: @MainActor @Sendable (ReplyProgress.Event) -> Void = { _ in },
               onText: @MainActor @Sendable (String) -> Void) async throws -> ChatOutput {
        let path = target.model.responses ? "responses" : "chat/completions"
        try Task.checkCancellation()
        let hasAttachments = thread.lines.last?.body.files.isEmpty == false
        if hasAttachments { await onProgress(.start(.attachments)) }
        // Read the current turn's files once, even if the model requests several tools.
        var messages = try prepareMessages(thread, target: target, vault: vault)
        if hasAttachments { await onProgress(.finish(.done)) }
        var totalInput = 0
        var totalOutput = 0
        var hasUsage = false
        let mcpClient = MCPClient(http: http)
        let namedTools = MCPBoundTool.assignUniqueNames(target.model.tools == false ? [] : target.mcpTools)
        let toolLookup = Dictionary(uniqueKeysWithValues: namedTools.map { ($0.name, $0.bound) })

        // An enterprise token refresh must never replay a partially dispatched turn.
        if let phone, await phone.used > 0 { throw HiError.interrupted }
        var browsing = false
        var browserStopped = false
        for round in 0...(phone == nil ? 10 : PhoneSession.budget) {
            try Task.checkCancellation()
            await onProgress(.start(.model))
            let limit = phone != nil ? PhoneSession.budget : (browsing ? 10 : 5)
            try await phone?.check()
            let phoneStopped = await phone?.stopped ?? false
            let canPhone = target.model.tools != false && phone != nil && !phoneStopped && round < limit
            let canBrowse = target.model.tools != false && phone == nil && browser != nil && !browserStopped && round < limit
            let data = try buildPayload(messages, target: target, namedTools: phone == nil && round < 5 && !browsing ? namedTools : [], browser: canBrowse, phone: canPhone)
            try Task.checkCancellation()
            let parser = try await executeRequest(url: target.base.appending(path: path), token: target.token,
                                                  data: data, target: target, onText: onText)
            try Task.checkCancellation()
            if let u = parser.usage {
                hasUsage = true
                totalInput += u.input
                totalOutput += u.output
            }
            let calls = parser.orderedToolCalls
            try await phone?.check()
            if phone != nil && !calls.isEmpty {
                guard canPhone, calls.count == 1, calls[0].name == PhoneSession.name else { throw HiError.interrupted }
            }
            let final = calls.isEmpty || round == limit || (target.model.responses && !canBrowse && !canPhone)
            if final && parser.text.trimmed.isEmpty { throw HiError.noReply }
            await onProgress(.finish(.done))
            if final {
                return ChatOutput(text: parser.text, usage: hasUsage ? TokenUsage(input: totalInput, output: totalOutput) : nil)
            }
            let rawCalls: [Object] = calls.enumerated().map { idx, call in
                let callID = call.id.isEmpty ? "call_\(round)_\(idx)" : call.id
                return [
                    "id": callID,
                    "type": "function",
                    "function": ["name": call.name, "arguments": call.arguments],
                ] as Object
            }
            var assistantMsg: Object = ["role": "assistant", "tool_calls": rawCalls]
            assistantMsg["content"] = parser.text.isEmpty ? NSNull() : parser.text
            if !target.model.responses { messages.append(assistantMsg) }
            let browserTurn = calls.contains { $0.name == BrowserAgent.name }
            if canBrowse && browserTurn { browsing = true }

            for (idx, call) in calls.enumerated() {
                try Task.checkCancellation()
                let callID = call.id.isEmpty ? "call_\(round)_\(idx)" : call.id
                let isBrowser = call.name == BrowserAgent.name
                let bound = phone != nil || browsing || target.model.responses ? nil : toolLookup[call.name]
                await onProgress(.start(.tool(canPhone ? PhoneSession.name : isBrowser ? BrowserAgent.name : bound?.tool.name ?? "")))
                try Task.checkCancellation()
                let result: MCPClient.ToolResult
                if canPhone, let phone {
                    result = try await phone.call(id: callID, arguments: call.arguments)
                } else if isBrowser, canBrowse, let browser, calls.count == 1 {
                    result = try await browser.call(call.arguments)
                    browserStopped = result.isError
                } else if let bound {
                    do {
                        let json = call.arguments.isEmpty ? "{}" : call.arguments
                        let args = try JSONSerialization.jsonObject(with: Data(json.utf8))
                        guard let arguments = args as? Object else { throw HiError.invalidResponse }
                        result = try await mcpClient.callTool(bound.server, token: bound.token, headers: bound.headers, name: bound.tool.name, arguments: arguments)
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        // The server may repeat what it was sent. Do not pass the token or header values on.
                        let secrets = (bound.token.map { [$0] } ?? []) + Array(bound.headers.values)
                        result = .init(text: "Tool error: \(SecretScrub.remove(HiError.message(error), secrets: secrets))", isError: true)
                    }
                } else {
                    result = .init(text: "Tool not found: \(call.name)", isError: true)
                }
                try Task.checkCancellation()
                await onProgress(.finish(result.isError ? .failed : .done))
                if target.model.responses {
                    messages.append(["type": "function_call", "call_id": callID, "name": call.name, "arguments": call.arguments])
                    messages.append(["type": "function_call_output", "call_id": callID, "output": result.text])
                    continue
                }
                messages.append([
                    "role": "tool",
                    "tool_call_id": callID,
                    "content": result.text,
                ])
            }
        }
        throw HiError.noReply
    }

    func generateText(system: String, user: String, target: ChatTarget) async throws -> String {
        let path = target.model.responses ? "responses" : "chat/completions"
        var body: Object = ["model": target.model.id, "stream": false]
        var sysMsg: Object = ["role": "system", "content": system]
        var userMsg: Object = ["role": "user", "content": user]
        if target.model.responses {
            sysMsg["type"] = "message"
            userMsg["type"] = "message"
            body["input"] = [sysMsg, userMsg]
            body["store"] = false
        } else {
            body["messages"] = [sysMsg, userMsg]
        }
        let data = try JSONSerialization.data(withJSONObject: body)
        let req = http.request(target.base.appending(path: path), token: target.token, json: data)
        var parser = ReplyParser()
        try parser.parse(await http.data(req))
        return try parser.output().text
    }

    private func executeRequest(url: URL, token: String, data: Data, target: ChatTarget,
                                onText: @MainActor @Sendable (String) -> Void) async throws -> ReplyParser {
        var request = http.request(url, token: token, json: data)
        var parser = ReplyParser()
        if !target.model.streams {
            try parser.parse(await http.data(request))
            return parser
        }
        request.setValue("text/event-stream, application/json", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await http.urlSession.bytes(for: request)
        try HTTPClient.check(response)
        let rawJSON = response.mimeType?.lowercased().contains("json") == true
        var json = "", event = "", emitted = 0
        var last = Date.distantPast
        for try await line in bytes.lines {
            try Task.checkCancellation()
            if rawJSON {
                json += line
                guard json.utf8.count <= 4_194_304 else { throw HiError.limit }
                continue
            }
            if line.hasPrefix("data:") {
                let packet = String(line.dropFirst(5)).trimmed
                if !event.isEmpty { event += "\n" }
                event += packet
                guard event.utf8.count <= 4_194_304 else { throw HiError.limit }
                if event == "[DONE]" || event.hasSuffix("}") {
                    try parser.event(event)
                    event = ""
                    if parser.text.utf8.count != emitted && Date().timeIntervalSince(last) >= 0.035 {
                        await onText(parser.text)
                        emitted = parser.text.utf8.count
                        last = Date()
                    }
                    if packet == "[DONE]" || parser.finished && target.model.responses { break }
                }
            }
        }
        if rawJSON { try parser.parse(Data(json.utf8)) }
        else if !parser.finished || !event.isEmpty { throw HiError.interrupted }
        return parser
    }
}
