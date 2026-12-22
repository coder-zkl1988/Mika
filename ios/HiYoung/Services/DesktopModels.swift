import Foundation
import Observation

@MainActor @Observable final class DesktopModels {
    struct Model: Identifiable { let id: String; let name: String }
    struct Turn: Identifiable { let id = UUID(); let role: String; var text: String }
    private var ticket = ""
    private var url: URL?
    private weak var session: URLSession?
    private var job: Task<Void, Never>?
    private(set) var models: [Model] = []
    private(set) var turns: [Turn] = []
    private(set) var failed = false
    var running: Bool { job != nil }
    func clear() {
        reset(); ticket = ""; session = nil; url = nil; models = []
    }
    func reset() { stop(); turns = []; failed = false }
    func stop() { job?.cancel(); job = nil }
    func update(_ frame: ChannelJSON, _ target: LocalDesktop, _ lan: URLSession?) {
        stop()
        guard let key = frame["key"] as? String, key.utf8.count == 64, key.allSatisfy({ $0.isHexDigit }),
              let rows = frame["models"] as? [[String: String]] else { clear(); return }
        models = rows.compactMap { row in
            guard let id = row["id"], let name = row["name"] else { return nil }
            return Model(id: id, name: name)
        }
        session = lan; ticket = key
        url = URL(string: "https://" + target.host + ":" + String(target.port) + "/v1/chat/completions")
    }
    func ask(_ value: String, using model: Model) {
        guard let url, let session, !running, !value.trimmed.isEmpty, value.utf16.count <= 4000,
              models.contains(where: { $0.id == model.id }) else { return }
        failed = false
        turns = Array((turns + [Turn(role: "user", text: value)]).suffix(19))
        let body: ChannelJSON = ["model": model.id, "stream": true, "messages": turns.map { ["role": $0.role, "content": $0.text] }]
        var request = URLRequest(url: url, timeoutInterval: 300)
        request.httpMethod = "POST"
        request.setValue("Bearer " + ticket, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        job = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { job = nil } }
            do {
                let (bytes, response) = try await session.bytes(for: request)
                try Task.checkCancellation()
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw HiError.invalidResponse }
                var parser = ReplyParser()
                turns.append(Turn(role: "assistant", text: ""))
                for try await line in bytes.lines where line.hasPrefix("data:") {
                    try Task.checkCancellation()
                    let data = String(line.dropFirst(5)).trimmed
                    if data == "[DONE]" { break }
                    try parser.parse(Data(data.utf8))
                    turns[turns.count - 1].text = parser.text
                }
                if parser.text.isEmpty { throw HiError.invalidResponse }
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}
