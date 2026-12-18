import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

struct ChatTarget: Sendable {
    let base: URL
    let token: String
    let model: ModelChoice
    var effort: String?
}

struct ChatOutput: Sendable {
    let text: String
    let usage: TokenUsage?
}

private typealias Object = [String:Any]

/// Only renderable assistant output is collected. Tool payloads, internal reasoning and raw errors stay out of chat.
struct ReplyParser {
    var text = ""
    var usage: TokenUsage?
    var finished = false

    mutating func parse(_ data: Data) throws {
        guard let event = try JSONSerialization.jsonObject(with: data) as? Object else { throw HiError.invalidResponse }
        let type = event["type"] as? String
        if event["error"] is Object || ["response.failed","error","response.incomplete"].contains(type ?? "") {
            throw HiError.interrupted
        }
        let response = event["response"] as? Object ?? event
        if let values = response["usage"] as? Object {
            let input = (values["input_tokens"] ?? values["prompt_tokens"]) as? Int
            let output = (values["output_tokens"] ?? values["completion_tokens"]) as? Int
            if let input, let output { usage = TokenUsage(input: input, output: output) }
        }
        if let choice = (event["choices"] as? [Object])?.first {
            if let delta = choice["delta"] as? Object, let segment = delta["content"] as? String { text += segment }
            if let message = choice["message"] as? Object, let content = message["content"] as? String { text = content }
            if choice["finish_reason"] is String { finished = true }
        }
        if type == "response.output_text.delta" || type == "response.refusal.delta" { text += event["delta"] as? String ?? "" }
        if type == "response.completed" || response["status"] as? String == "completed" { finished = true }
        if text.isEmpty, let output = response["output"] as? [Object] {
            let blocks = output.filter { $0["type"] as? String == "message" }.flatMap { $0["content"] as? [Object] ?? [] }
            text = blocks.compactMap { ($0["text"] ?? $0["refusal"]) as? String }.joined()
        }
        if text.isEmpty, let plain = response["output_text"] as? String { text = plain }
        guard text.utf8.count <= 2 * 1024 * 1024 else { throw HiError.limit }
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
        let options: [CFString:Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1700
        ]
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw HiError.unsupported }
        let result = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(result, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw HiError.unsupported }
        CGImageDestinationAddImage(dest, thumb, [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw HiError.unsupported }
        return "data:image/jpeg;base64," + result.base64EncodedString()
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
            guard !result.trimmed.isEmpty else { throw HiError.detail("这份 PDF 没有可提取的文字，请改用文本版或上传页面图片。") }
            return String(result.prefix(48_000))
        }
        if file.type.conforms(to: .text) || ["json","md","csv","log"].contains((file.name as NSString).pathExtension.lowercased()) {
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
            let url = try vault.file(file, in: localID)
            guard vault.available(file, in: localID) else { throw HiError.missingFile }
            if file.type.conforms(to: .image), target.model.vision {
                guard images.count < 6 else { throw HiError.detail("每次最多向模型发送 6 张图片。") }
                let uri = try jpeg(url)
                if target.model.responses { images.append(["type":"input_image", "image_url":uri]) }
                else { images.append(["type":"image_url", "image_url":["url":uri]]) }
            } else if let extract = try excerpt(url, file: file) {
                text += label + "\n" + extract + "\n[附件结束]"
            } else {
                text += "\n[仅提供附件名，未向模型发送文件内容：\(file.name)]"
            }
            guard text.utf8.count < 640_000 else { throw HiError.detail("附件中的文字过多，请分次发送。") }
        }
        if images.isEmpty { return text }
        if !text.isEmpty { images.insert(["type":target.model.responses ? "input_text" : "text", "text":text], at: 0) }
        return images
    }

    func payload(_ thread: Conversation, target: ChatTarget, vault: Vault) throws -> Data {
        let model = target.model
        var body: Object = ["model":model.id, "stream":model.streams]
        var instruction: Object = ["role": "system", "content": MobileSurface.instructions]
        if model.responses { instruction["type"] = "message" }
        var messages = [instruction]
        for line in thread.lines.suffix(80) {
            try Task.checkCancellation()
            let input = try content(line.body, target: target, vault: vault, localID: thread.id,
                                    includeFiles: line.id == thread.lines.last?.id)
            var message: Object = ["role":line.body.role.rawValue, "content":input]
            if model.responses { message["type"] = "message" }
            messages.append(message)
        }
        body[model.responses ? "input" : "messages"] = messages
        if model.responses { body["store"] = false }
        if let effort = target.effort, model.efforts.contains(effort) {
            if model.responses { body["reasoning"] = ["effort":effort] }
            else { body["reasoning_effort"] = effort }
        }
        let json = try JSONSerialization.data(withJSONObject: body)
        guard json.count <= 28_000_000 else { throw HiError.limit }
        return json
    }

    func reply(to thread: Conversation, target: ChatTarget, vault: Vault,
               onText: @MainActor @Sendable (String) -> Void) async throws -> ChatOutput {
        let path = target.model.responses ? "responses" : "chat/completions"
        let data = try payload(thread, target: target, vault: vault)
        var request = http.request(target.base.appending(path: path), token: target.token, json: data)
        var parser = ReplyParser()
        if !target.model.streams {
            try parser.parse(await http.data(request))
            return try parser.output()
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
        return try parser.output()
    }
}
