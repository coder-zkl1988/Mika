import Foundation

struct FeishuDevice: Codable, Identifiable, Sendable {
  let device_id: String
  let registration_epoch: Int
  let platform: String
  let name: String
  var id: String { device_id }
  var target: [String: Any] {
    [
      "kind": "device", "device_id": id, "registration_epoch": registration_epoch, "name": name,
      "platform": platform,
    ]
  }
}
struct FeishuRecord: Decodable, Identifiable, Sendable {
  struct File: Decodable, Sendable {
    let file_id: String
    let name: String
  }
  struct Delivery: Decodable, Sendable {
    let id: String
    let status: String
    let kind: String?
    let can_retry: Bool
    let reason: String?
  }
  struct Target: Decodable, Sendable {
    let kind: String
    let device_id: String?
    let name: String?
  }
  let task_id, plan_id, text, result, execution, state, reason, preview_id: String?
  let frequency, next_due_at, zone, local_date, local_time: String?
  let version: Int
  let delivery: Delivery?
  let files: [File]?
  let target: Target?
  var id: String { task_id ?? plan_id ?? "" }
}
struct FeishuAccount: Decodable, Sendable {
  let bound: Bool
  let version: Int
  let state: String
}
struct FeishuChallenge: Decodable, Sendable { let id, code, directory, bot_id, expires_at: String }
struct FeishuList<Value: Decodable & Sendable>: Decodable, Sendable {
  let items: [Value]
  let next_cursor: String?
}
private struct FeishuResponse<Value: Decodable>: Decodable { let data: Value }
struct FeishuOK: Decodable, Sendable { let task_id: String? }

extension AppStore {
  func feishu<Value: Decodable & Sendable>(_ path: String, body: [String: Any]? = nil, key: String = UUID().uuidString) async throws
    -> Value
  {
    let payload = try body.map { try JSONSerialization.data(withJSONObject: $0) }
    let http = api.http
    return try await authorized { session in
      let base = Server.api(session.origin).appending(path: "messaging/feishu/")
      guard let url = URL(string: path, relativeTo: base)?.absoluteURL,
        url.absoluteString.hasPrefix(base.absoluteString)
      else { throw HiError.invalidServer }
      var request = http.request(url, token: session.access, json: payload)
      request.cachePolicy = .reloadIgnoringLocalCacheData
      if payload != nil { request.setValue(key, forHTTPHeaderField: "Idempotency-Key") }
      let bytes = try await http.data(request)
      return try JSONDecoder().decode(FeishuResponse<Value>.self, from: bytes).data
    }
  }
  func feishuFile(_ task: String, file: FeishuRecord.File) async throws -> Data {
    let http = api.http
    return try await authorized { session in
      let url = Server.api(session.origin).appending(path: "messaging/feishu/tasks").appending(
        component: task
      ).appending(path: "files").appending(component: file.file_id)
      return try await http.data(http.request(url, token: session.access), limit: 32 * 1024 * 1024)
    }
  }
}
