import Foundation

/// The on-wire format is Kotlin QuoteMessage, not a new history field. IDs only identify draft rows.
struct ChatQuote: Identifiable, Equatable {
    let id = UUID()
    let from: VisibleMessage.Role
    let text: String
    var note = ""

    static let limit = 1_000 // UTF-16 units shared across all excerpts
    private static let assistantHeader = "> [Quoting your earlier reply]"
    private static let userHeader = "> [Quoting my earlier message]"
    private static let notePrefix = ">    批注："

    private static func lines(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
    }

    static func compose(_ quotes: [ChatQuote], words: String) -> String {
        guard let first = quotes.first else { return words }
        var block = [first.from == .user ? userHeader : assistantHeader]
        let numbered = quotes.count > 1 || !first.note.trimmed.isEmpty
        var remaining = limit
        for (index, item) in quotes.enumerated() {
            guard remaining > 0 else { break }
            let text = item.text.trimmed
            var excerpt = text
            if text.utf16.count > remaining {
                var units = text.utf16.prefix(remaining)
                if let last = units.last, UTF16.isLeadSurrogate(last) { units = units.dropLast() }
                excerpt = String(decoding: units, as: UTF16.self).trimmed + "…"
            }
            remaining -= text.utf16.count
            for (i, line) in lines(excerpt).enumerated() {
                let prefix = !numbered ? "> " : i == 0 ? "> \(index + 1). " : ">    "
                block.append(line.trimmed.isEmpty ? ">" : prefix + line)
            }
            // A pasted newline must not escape the quote block and become an attachment line.
            let note = lines(item.note.trimmed).joined(separator: " ")
            if !note.isEmpty { block.append(notePrefix + note) }
        }
        if !words.isEmpty { block += ["", words] }
        return block.joined(separator: "\n")
    }

    struct Parsed {
        let words: String
        var items: [ChatQuote] = []
        var block: String = ""

        func replacingWords(_ newText: String) -> String {
            block.isEmpty ? newText : block + "\n\n" + newText
        }
    }

    static func parse(_ text: String) -> Parsed {
        let plain = Parsed(words: text)
        guard text.hasPrefix("> [Quoting ") else { return plain }
        let rows = lines(text)
        let role: VisibleMessage.Role
        switch rows.first?.trimmed {
        case assistantHeader: role = .assistant
        case userHeader: role = .user
        default: return plain
        }
        let body = rows.dropFirst().prefix { $0.hasPrefix(">") }
        guard !body.isEmpty else { return plain }
        let end = 1 + body.count
        var parsed = Parsed(words: rows.dropFirst(end).joined(separator: "\n").trimmed,
                            block: rows.prefix(end).joined(separator: "\n"))
        var numbered = [ChatQuote]()
        var part = [String]()
        var note = ""
        var valid = true
        for line in body {
            if let range = line.range(of: #"^> [0-9]+\. "#, options: .regularExpression) {
                if !part.isEmpty { numbered.append(ChatQuote(from: role, text: part.joined(separator: "\n").trimmed, note: note)) }
                part = [String(line[range.upperBound...])]
                note = ""
            } else if part.isEmpty { valid = false; break }
            else if line.hasPrefix(notePrefix) { note = String(line.dropFirst(notePrefix.count)) }
            else if line == ">" { part.append("") }
            else if line.hasPrefix(">    ") { part.append(String(line.dropFirst(5))) }
            else { valid = false; break }
        }
        // An old single excerpt can itself begin with '1. '. Preserve the number unless unambiguous.
        if valid && (!numbered.isEmpty || !note.isEmpty) {
            numbered.append(ChatQuote(from: role, text: part.joined(separator: "\n").trimmed, note: note))
            parsed.items = numbered
        } else {
            let single = body.map { $0.dropFirst($0.hasPrefix("> ") ? 2 : 1) }.joined(separator: "\n").trimmed
            guard !single.isEmpty else { return plain }
            parsed.items = [ChatQuote(from: role, text: single)]
        }
        return parsed
    }
}
