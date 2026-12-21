import Foundation

/// Derived only from the visible reply. Never treat generated content as permission to run a task.
struct ReplyReading {
    struct Source: Identifiable {
        let url: URL
        let title: String
        var id: String { url.absoluteString }
    }
    var sources: [Source] = []
    var checks: [String] = []
    var summary = ""

    static func isNumericColumn(_ rows: [[AttributedString]], column: Int) -> Bool {
        let pattern = /[+−-]?[¥￥$€£]?[0-9][0-9,.]*[%％万亿]?/
        var hasValue = false
        for row in rows where row.indices.contains(column) {
            let text = String(row[column].characters).trimmed
            if text.isEmpty { continue }
            guard text.wholeMatch(of: pattern) != nil else { return false }
            hasValue = true
        }
        return hasValue
    }

    init(blocks: [MarkdownBlock]) {
        var seen = Set<URL>()
        var candidates = [String]()
        func scan(_ text: AttributedString) {
            for run in text.runs {
                guard let link = run[AttributeScopes.FoundationAttributes.LinkAttribute.self],
                      ["https", "http"].contains(link.scheme?.lowercased() ?? ""), link.host != nil,
                      link.user == nil, link.password == nil, seen.insert(link).inserted else { continue }
                sources.append(Source(url: link, title: String(text[run.range].characters)))
            }
        }
        func walk(_ items: [MarkdownBlock]) {
            for block in items {
                switch block {
                case .paragraph(let text), .heading(_, let text):
                    if summary.isEmpty { summary = String(text.characters.prefix(96)).trimmed }
                    scan(text)
                case .table(_, let header, let rows):
                    header.forEach(scan)
                    for row in rows {
                        row.forEach(scan)
                        let value = row.map { String($0.characters).trimmed }.filter { !$0.isEmpty }.joined(separator: " · ")
                        if !value.isEmpty { candidates.append(value) }
                    }
                case .list(_, let rows):
                    for row in rows {
                        if case .paragraph(let text) = row.first, String(text.characters).hasPrefix("☐ ") {
                            candidates.append(String(text.characters.dropFirst(2)))
                        }
                        walk(row)
                    }
                case .quote(let nested): walk(nested)
                case .code, .rule: break
                }
            }
        }
        walk(blocks)
        if summary.isEmpty { summary = String((candidates.first ?? "").prefix(96)) }
        if candidates.count >= 2 { checks = candidates }
    }

    static func reviewDates(now: Date, calendar: Calendar = .current) -> [Date] {
        let start = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        let morning = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow)
        let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: tomorrow)
        let monday = calendar.nextDate(after: evening ?? tomorrow, matching: DateComponents(hour: 9, minute: 0, weekday: 2), matchingPolicy: .nextTime)
        return [morning, evening, monday].compactMap { $0 }
    }
}

struct ReplyTableRow: Identifiable {
    let id: Int
    let fields: [(label: String, value: AttributedString)]
    init(index: Int, header: [AttributedString], row: [AttributedString]) {
        id = index
        fields = header.enumerated().map { offset, text in
            let name = String(text.characters).trimmed
            return (name.isEmpty ? "#\(offset + 1)" : name, row.indices.contains(offset) ? row[offset] : AttributedString())
        }
    }
    var excerpt: String {
        fields.compactMap { field in
            let value = String(field.value.characters).trimmed
            return value.isEmpty ? nil : field.label + " · " + value
        }.joined(separator: "\n")
    }
}
