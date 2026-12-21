import Foundation

/// Removes secrets from text that is shown on screen or copied into diagnostics.
enum SecretScrub {
    /// Replaces every occurrence of the given secrets. Nothing else in the text is touched.
    static func remove(_ text: String, secrets: [String]) -> String {
        var cleaned = text
        for secret in secrets.map({ $0.trimmed }) where !secret.isEmpty {
            cleaned = cleaned.replacingOccurrences(of: secret, with: "<redacted>")
        }
        return cleaned
    }

    /// `remove`, then the same pattern-based redaction the diagnostics report relies on.
    static func clean(_ text: String, secrets: [String]) -> String {
        Diagnostics.sanitize(remove(text, secrets: secrets))
    }
}

/// Checks a personal model with the values typed in the editor: one very small, non-streaming chat
/// completion against `<base>/chat/completions`. Nothing is saved.
enum PersonalModelProbe {
    static let timeout: TimeInterval = 30
    static let maxResponseBytes = 256 * 1024

    enum Outcome: Equatable, Sendable {
        case connected
        /// The server answered with an error status. `detail` is a short excerpt of its own message.
        case rejected(status: Int, detail: String?)
        case invalidResponse
        case unreachable
    }

    static func run(base: URL, model: String, key: String, http: HTTPClient) async -> Outcome {
        let body: [String: Any] = [
            "model": model,
            "stream": false,
            "messages": [["role": "user", "content": "Reply with the single word OK."]],
        ]
        guard let json = try? JSONSerialization.data(withJSONObject: body) else { return .invalidResponse }
        var request = http.request(base.appending(path: "chat/completions"), token: key.isEmpty ? nil : key, json: json)
        request.timeoutInterval = timeout
        do {
            let (bytes, response) = try await http.urlSession.bytes(for: request)
            defer { bytes.task.cancel() }
            guard response.expectedContentLength <= maxResponseBytes else { return .invalidResponse }
            var data = Data()
            for try await byte in bytes {
                guard data.count < maxResponseBytes else { return .invalidResponse }
                data.append(byte)
            }
            return classify(data: data, response: response, key: key)
        } catch {
            return .unreachable
        }
    }

    static func classify(data: Data, response: URLResponse, key: String) -> Outcome {
        guard let http = response as? HTTPURLResponse else { return .invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            return .rejected(status: http.statusCode, detail: errorDetail(in: data, key: key))
        }
        guard data.count <= maxResponseBytes,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choice = (object["choices"] as? [[String: Any]])?.first,
              let message = choice["message"] as? [String: Any],
              message["role"] as? String == "assistant",
              let text = message["content"] as? String, !text.trimmed.isEmpty else { return .invalidResponse }
        return .connected
    }

    /// A short excerpt of the server's own error message with the key removed. Raw bodies are never echoed.
    static func errorDetail(in data: Data, key: String) -> String? {
        guard data.count <= maxResponseBytes,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let embedded = (object["error"] as? [String: Any])?["message"] as? String
        let text = (object["error"] as? String) ?? embedded ?? (object["message"] as? String) ?? (object["detail"] as? String)
        guard let text, !text.trimmed.isEmpty else { return nil }
        return String(SecretScrub.clean(text, secrets: [key]).prefix(160))
    }
}

extension PersonalConnectionResult {
    /// Shown when a saved key would have had to travel to another server origin.
    static func changedHost() -> String {
        L10n.text("服务地址的主机已更改。为保护已保存的密钥，没有向新地址发送测试请求，请重新输入 API Key。",
                  "服務位址的主機已更改。為保護已儲存的金鑰，沒有向新位址傳送測試請求，請重新輸入 API Key。",
                  "The server host changed. To protect the saved key, nothing was sent to the new address. Re-enter the API key to test it.")
    }

    static func invalidAddress() -> String {
        L10n.text("请输入有效的 HTTPS 服务地址。", "請輸入有效的 HTTPS 服務位址。", "Enter a valid HTTPS server address.")
    }

    static func invalidModelOrKey() -> String {
        L10n.text("请填写有效的模型名称和 API Key。", "請填寫有效的模型名稱與 API Key。", "Enter a valid model name and API key.")
    }

    /// Describes an outcome for the editor. The only server text included is the already-scrubbed detail.
    static func describe(_ outcome: PersonalModelProbe.Outcome, model: String) -> String {
        switch outcome {
        case .connected:
            return L10n.text("连接成功，模型 \(model) 已回复。", "連線成功，模型 \(model) 已回覆。", "Connected. Model \(model) replied.")
        case .rejected(let status, let detail):
            let reason: String
            switch status {
            case 401:
                reason = L10n.text("连接被拒绝（HTTP 401），请检查 API Key。", "連線被拒絕（HTTP 401），請檢查 API Key。", "Rejected (HTTP 401). Check the API key.")
            case 403:
                reason = L10n.text("没有权限使用这个模型（HTTP 403）。", "沒有權限使用這個模型（HTTP 403）。", "Not allowed to use this model (HTTP 403).")
            case 404:
                reason = L10n.text("找不到接口（HTTP 404），请确认服务地址包含 /v1 等 API 前缀。",
                                   "找不到介面（HTTP 404），請確認服務位址包含 /v1 等 API 前綴。",
                                   "Endpoint not found (HTTP 404). Check that the address includes the API prefix, such as /v1.")
            case 429:
                reason = L10n.text("请求过于频繁或额度不足（HTTP 429）。", "請求過於頻繁或額度不足（HTTP 429）。", "Rate limited or out of quota (HTTP 429).")
            default:
                if let detail {
                    reason = L10n.text("服务返回 HTTP \(status)：\(detail)", "服務回傳 HTTP \(status)：\(detail)",
                                       "The server returned HTTP \(status): \(detail)")
                } else {
                    reason = L10n.text("服务返回 HTTP \(status)。", "服務回傳 HTTP \(status)。", "The server returned HTTP \(status).")
                }
            }
            return reason
        case .invalidResponse:
            return L10n.text("服务返回的内容不是 Chat Completions 格式，请确认服务地址和模型 ID。",
                             "服務回傳的內容不是 Chat Completions 格式，請確認服務位址與模型 ID。",
                             "The server did not answer in Chat Completions format. Check the server address and model ID.")
        case .unreachable:
            return L10n.text("暂时无法连接服务，请检查网络后重试。", "暫時無法連線服務，請檢查網路後重試。",
                             "Could not reach the server. Check the network and try again.")
        }
    }
}
