import Foundation
import Observation

/// A phone-selected snapshot, scoped to this grant. The desktop cannot enumerate local conversations.
@MainActor @Observable final class PhoneOutbox {
    struct Item: Identifiable {
        let id = "phone_" + UUID().uuidString
        let goal: String
        let answer: String
        let started = Int64(Date().timeIntervalSince1970 * 1000)
        var received = false
        var result = ""
        var wire: ChannelJSON {
            ["task_id": id, "conversation": id, "from_phone": true, "goal": goal, "answer": answer,
             "started_at_ms": started, "received": received, "desktop_result": result,
             "status": result.isEmpty ? "waiting_for_desktop" : "done"]
        }
    }
    private(set) var items = [Item]()
    func clear() { items.removeAll() }
    func remove(_ id: String) { items.removeAll { $0.id == id } }
    func share(_ goal: String, _ answer: String) -> Bool {
        guard !goal.trimmed.isEmpty, goal.utf16.count <= 8000, answer.utf16.count <= 8000 else { return false }
        if items.contains(where: { $0.goal == goal && $0.answer == answer && $0.result.isEmpty }) { return true }
        guard items.count < 12 else { return false }
        items.insert(Item(goal: goal, answer: answer), at: 0)
        return true
    }
    func respond(_ frame: ChannelJSON) -> ChannelJSON {
        let id = frame["id"] as? String ?? ""
        func reply(_ status: Int, _ body: ChannelJSON = [:]) -> ChannelJSON {
            ["type": "desk.result", "id": id, "status": status, "body": body]
        }
        let parts = (frame["path"] as? String ?? "").components(separatedBy: "/")
        guard UUID(uuidString: id) != nil, parts.count == 3, parts[0] == "phone",
              (frame["query"] as? String ?? "").isEmpty, let body = frame["body"] as? ChannelJSON else { return reply(400) }
        guard let index = items.firstIndex(where: { $0.id == parts[1] }) else { return reply(404) }
        switch parts[2] {
        case "received": break
        case "result":
            guard let text = (body["text"] as? String)?.trimmed, !text.isEmpty, text.utf16.count <= 4000 else { return reply(400) }
            guard items[index].result.isEmpty || items[index].result == text else { return reply(409) }
            items[index].result = text
        default: return reply(403)
        }
        items[index].received = true
        return reply(200, items[index].wire)
    }
}
