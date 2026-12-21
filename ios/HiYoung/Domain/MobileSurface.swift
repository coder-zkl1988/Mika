import Foundation

/// A2UI v1, restricted to literal values in the iYoung catalog. The host supplies all actions.
struct MobileCard: Identifiable, Equatable {
    let id: String
    let component: String
    let title: String
    let summary: String
    var labels: [String] = []
    var multiple = false
    var completed = 0
    var values: [Double] = []
    var unit = ""
    var decision: Bool { component == "Choice" || component == "Confirmation" }

    func reply(_ indices: Set<Int>) -> String {
        title + "\n" + labels.indices.filter(indices.contains).map { "✓ " + labels[$0] }.joined(separator: "\n")
    }

    func selected(_ next: String?) -> Set<Int> {
        guard decision, let next else { return [] }
        // A synced answer may have been submitted in another interface language.
        if component == "Confirmation" {
            for pair in [["取消", "确认"], ["取消", "確認"], ["Cancel", "Confirm"]] {
                if let index = pair.firstIndex(where: { next == title + "\n✓ " + $0 }) { return [index] }
            }
        }
        let lines = next.components(separatedBy: "\n").dropFirst()
        let picked = Set(labels.indices.filter { lines.contains("✓ " + labels[$0]) })
        return (multiple || picked.count == 1) && reply(picked) == next ? picked : []
    }

    func value(_ index: Int) -> String {
        NSNumber(value: values[index]).stringValue.replacingOccurrences(of: #"\.0$"#, with: "", options: .regularExpression) + unit
    }

    var plain: String {
        if component == "Weather" {
            return [title, summary, value(0), value(1) + " – " + value(2)].filter { !$0.isEmpty }.joined(separator: "\n")
        }
        let lines = labels.indices.map { i in
            switch component {
            case "Progress": return (i < completed ? "✓ " : "○ ") + labels[i]
            case "Data": return labels[i] + "  " + value(i)
            default: return "• " + labels[i]
            }
        }
        return ([title, summary] + lines).filter { !$0.isEmpty }.joined(separator: "\n")
    }
}

struct MobileSurface: Equatable {
    let prose: String
    var cards: [MobileCard] = []
    var delivery: MobileCard? { cards.first { $0.component == "Delivery" } }
    var plain: String { ([prose] + cards.map(\.plain)).filter { !$0.isEmpty }.joined(separator: "\n\n") }
    private typealias Object = [String: Any]
    private enum Invalid: Error { case layout }

    static func read(_ raw: String, streaming: Bool = false) -> Self {
        let fallback = Self(prose: raw)
        guard raw.contains("```a2ui") else { return fallback }
        let text = raw.replacingOccurrences(of: "\r\n", with: "\n").trimmed
        if streaming && (text == "```a2ui" || text.hasSuffix("\n```a2ui")) {
            return Self(prose: String(text.dropLast(7)).trimmed)
        }
        guard let start = text.range(of: "```a2ui\n"), text.range(of: "```")?.lowerBound == start.lowerBound,
              start.lowerBound == text.startIndex || text[..<start.lowerBound].last == "\n" else { return fallback }
        let prose = String(text[..<start.lowerBound]).trimmed
        let partial = !text.hasSuffix("\n```")
        if partial && !streaming { return fallback }
        let payload = String(text[start.upperBound...].dropLast(partial ? 0 : 4))
        let pending = streaming ? Self(prose: prose) : fallback
        guard payload.utf16.count <= 32768, !partial || payload.contains("Progress"),
              let data = boundedEvents(payload, partial: partial), let cards = try? decode(data) else { return pending }
        return Self(prose: prose, cards: partial ? cards.filter { $0.component == "Progress" } : cards)
    }

    private static func literal(_ raw: Any?, _ length: Int = 100) throws -> String {
        guard let s = raw as? String, !s.trimmed.isEmpty, s.utf16.count <= length,
              !s.unicodeScalars.contains(where: { $0.value < 32 || (127...159).contains($0.value) || (0x202a...0x202e).contains($0.value) })
        else { throw Invalid.layout }
        return s.trimmed
    }

    private static func identifier(_ raw: Any?) throws -> String {
        let id = try literal(raw, 64)
        guard id.range(of: "^[a-zA-Z0-9_-]+$", options: .regularExpression) != nil else { throw Invalid.layout }
        return id
    }

    private static func number(_ raw: Any?) throws -> Double {
        guard let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite,
              abs(n.doubleValue) <= 1e15 else { throw Invalid.layout }
        return n.doubleValue
    }

    // Match Android's depth limit and skip the unfinished tail of a streaming event array.
    private static func boundedEvents(_ payload: String, partial: Bool) -> Data? {
        let bytes = Data(payload.utf8)
        var depth = 0, lastEvent = 0
        var quoted = false, escape = false
        for (index, byte) in bytes.enumerated() {
            if escape { escape = false; continue }
            if quoted && byte == 92 { escape = true; continue }
            if byte == 34 { quoted.toggle() }
            if quoted { continue }
            if byte == 91 || byte == 123 { depth += 1 }
            if byte == 93 || byte == 125 { depth -= 1 }
            guard (0...12).contains(depth) else { return nil }
            if byte == 125 && depth == 1 { lastEvent = index + 1 }
        }
        return partial ? bytes.prefix(lastEvent) + Data([93]) : bytes
    }

    private static func decode(_ payload: Data) throws -> [MobileCard] {
        guard let events = try JSONSerialization.jsonObject(with: payload) as? [Object], (2...12).contains(events.count),
              events.allSatisfy({ $0.count == 2 && $0["version"] as? String == "1.0" }),
              let create = events[0]["createSurface"] as? Object, create.count == 2,
              create["catalogId"] as? String == "urn:iyoung:cards:1",
              let update = events[1]["updateComponents"] as? Object, update.count == 2,
              try identifier(create["surfaceId"]) == identifier(update["surfaceId"]),
              let nodes = update["components"] as? [Object], (1...6).contains(nodes.count),
              let root = nodes.first, root["id"] as? String == "root" else { throw Invalid.layout }
        let ids = try nodes.map { try identifier($0["id"]) }
        guard Set(ids).count == ids.count else { throw Invalid.layout }
        if nodes.count > 1 {
            guard root.count == 3, root["component"] as? String == "Column",
                  root["children"] as? [String] == Array(ids.dropFirst()) else { throw Invalid.layout }
        }
        var cards = try nodes.dropFirst(nodes.count == 1 ? 0 : 1).map(decodeCard)
        guard cards.filter(\.decision).count <= 1, cards.filter({ $0.component == "Delivery" }).count <= 1 else { throw Invalid.layout }
        for event in events.dropFirst(2) {
            guard let patch = event["updateDataModel"] as? Object, patch.count == 3,
                  try identifier(patch["surfaceId"]) == identifier(create["surfaceId"]),
                  let path = patch["path"] as? String,
                  let i = cards.firstIndex(where: { $0.component == "Progress" && path == "/\($0.id)/completed" }),
                  let count = Int(exactly: try number(patch["value"])),
                  (cards[i].completed...cards[i].labels.count).contains(count) else { throw Invalid.layout }
            cards[i].completed = count
        }
        return cards
    }

    private static func decodeCard(_ node: Object) throws -> MobileCard {
        func allow(_ extra: String...) throws {
            guard Set(node.keys).isSubset(of: ["id", "component", "title", "summary"] + extra) else { throw Invalid.layout }
        }
        var card = MobileCard(id: try identifier(node["id"]), component: try literal(node["component"]),
                              title: try literal(node["title"]), summary: try node["summary"].map { try literal($0, 320) } ?? "")
        switch card.component {
        case "Choice":
            try allow("options", "multiple")
            guard let options = node["options"] as? [String], (2...8).contains(options.count) else { throw Invalid.layout }
            card.labels = try options.map { try literal($0) }
            guard Set(card.labels).count == options.count else { throw Invalid.layout }
            if let flag = node["multiple"] {
                guard let value = flag as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() else { throw Invalid.layout }
                card.multiple = value.boolValue
            }
        case "Confirmation":
            try allow()
            card.labels = [L10n.text("取消", "取消", "Cancel"), L10n.text("确认", "確認", "Confirm")]
        case "Weather":
            try allow("temperature", "low", "high", "unit")
            card.unit = try literal(node["unit"], 3)
            card.values = try ["temperature", "low", "high"].map { try number(node[$0]) }
            guard ["°C", "°F"].contains(card.unit), card.values.allSatisfy({ (-200...200).contains($0) }),
                  card.values[1] <= card.values[2] else { throw Invalid.layout }
        case "Progress":
            try allow("steps", "completed")
            let count = try number(node["completed"])
            guard let steps = node["steps"] as? [String], (1...10).contains(steps.count),
                  let done = Int(exactly: count), (0...steps.count).contains(done) else { throw Invalid.layout }
            card.labels = try steps.map { try literal($0) }
            card.completed = done
        case "Data":
            try allow("rows", "unit")
            guard let rows = node["rows"] as? [Object], (1...10).contains(rows.count),
                  rows.allSatisfy({ $0.count == 2 }) else { throw Invalid.layout }
            card.values = try rows.map { try number($0["value"]) }
            card.labels = try rows.map { try literal($0["label"]) }
            card.unit = try node["unit"].map { try literal($0, 16) } ?? ""
        case "Delivery": try allow()
        default: throw Invalid.layout
        }
        return card
    }

    static let instructions = """
Use normal Markdown for ordinary answers. Answer the question first, then add only relevant detail. Keep paragraphs short, highlight key phrases sparingly, and use concise two-column tables for comparisons when helpful. Keep material qualifications, units and dates visible. Use Markdown links only for actual sources you consulted. Never invent citations, action buttons, activity logs or timing. Do not add generic follow-up suggestions. For a concrete checklist use Markdown task items. Prefer a short choice or confirmation when a decision is needed and reuse known context. Respect explicit output formats. For decisions, real progress, numeric comparisons or actual attached deliverables you may end a brief answer with ONE fenced a2ui block. Use literal text in the user's language. Example:
```a2ui
[{"version":"1.0","createSurface":{"surfaceId":"plan","catalogId":"urn:iyoung:cards:1"}},{"version":"1.0","updateComponents":{"surfaceId":"plan","components":[{"id":"root","component":"Choice","title":"When?","options":["Morning","Afternoon"]}]}}]
```
Use a short ASCII surfaceId. Each card has title and optional summary. Choice has 2-8 unique text options, optional multiple:true. For meetings, put known participants and agenda in the summary and offer concrete date/time choices before asking for confirmation. Compare alternatives in Markdown tables. For verified weather only, Weather has location and date in title, conditions in summary, numeric temperature, low and high, and unit "°C" or "°F". Never guess weather or measurements. Confirmation has no other fields (native confirm/cancel replies only, never a permission grant). Progress has steps (1-10 strings) and completed (integer count of finished steps). Data has rows (1-10 objects with label and numeric value) and optional unit. Delivery uses only real files attached to this reply, no paths or links. For multiple cards use root Column with children listing card ids in order followed by those cards in components. At most one decision per reply. Never put code, links or tools in cards. Only report known facts. Never invent progress or files. For real progress updates append up to 10 events inside the same array: {"version":"1.0","updateDataModel":{"surfaceId":"plan","path":"/root/completed","value":2}}. Use the Progress card id in the path. Counts never decrease. Do not use cards when exact output is requested.
"""
}
