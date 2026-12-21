import Foundation
import SwiftUI

/// One block of a Markdown reply, straight from Foundation's own parser, so chat needs no
/// Markdown library. Pure data: the same model feeds the view and the tests. Mirrors Android's `MdBlock`.
enum MarkdownBlock: Equatable, Sendable {
    case paragraph(AttributedString)
    case heading(level: Int, text: AttributedString)
    /// `language` is the first word of the fence info string (`bash -e` gives `bash`), or empty.
    case code(language: String, code: String)
    case quote([MarkdownBlock])
    /// `start` is nil for bullet lists. Each item holds the blocks nested under it.
    case list(start: Int?, items: [[MarkdownBlock]])
    /// Body rows are padded with empty cells up to the header's column count.
    case table(alignment: [PresentationIntent.TableColumn.Alignment], header: [AttributedString], rows: [[AttributedString]])
    case rule
}

enum MarkdownParser {
    /// Quotes and lists nested deeper than this are shown as plain text, the same limit Android uses.
    static let maxDepth = 12
    /// Schemes worth a tappable link. Anything else (`javascript:`, `file:`, custom apps) stays plain text.
    private static let openableSchemes: Set<String> = ["http", "https", "mailto", "tel"]
    private static let options = AttributedString.MarkdownParsingOptions(
        interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)

    /// Splits a reply into display blocks. While `streaming`, half-written syntax is previewed
    /// instead of shown raw; the stored message is never modified.
    static func parse(_ markdown: String, streaming: Bool = false) -> [MarkdownBlock] {
        let source = streaming ? MarkdownStreamPreview.preview(markdown) : markdown
        let parsed = (try? AttributedString(markdown: source, options: options)) ?? AttributedString(source)
        let pieces = parsed.runs.map {
            Piece(range: $0.range,
                  intent: $0[AttributeScopes.FoundationAttributes.PresentationIntentAttribute.self],
                  inline: $0[AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute.self] ?? [],
                  link: $0[AttributeScopes.FoundationAttributes.LinkAttribute.self])
        }
        return blocks(pieces, in: parsed, base: 0, depth: 0)
    }

    /// One parsed run. Foundation stacks a run's block elements innermost first and gives each an
    /// identity that never repeats within a document, which is what makes grouping by it safe.
    private struct Piece {
        let range: Range<AttributedString.Index>
        let intent: PresentationIntent?
        let inline: InlinePresentationIntent
        let link: URL?

        /// The block element `level` steps in from the outermost one; nil for text outside any block.
        func element(at level: Int) -> PresentationIntent.IntentType? {
            guard let intent, level < intent.components.count else { return nil }
            return intent.components[intent.components.count - 1 - level]
        }
    }

    private struct Group {
        let element: PresentationIntent.IntentType?
        var pieces: [Piece]
    }

    /// Splits runs into consecutive groups that share the block element `level` steps in from the outside.
    private static func groups(_ pieces: [Piece], at level: Int) -> [Group] {
        var result: [Group] = []
        for piece in pieces {
            let element = piece.element(at: level)
            if let index = result.indices.last, result[index].element == element { result[index].pieces.append(piece) }
            else { result.append(Group(element: element, pieces: [piece])) }
        }
        return result
    }

    /// The blocks nested inside the block whose own element sits at `base - 1`.
    private static func blocks(_ pieces: [Piece], in source: AttributedString, base: Int, depth: Int) -> [MarkdownBlock] {
        if pieces.isEmpty { return [] }
        if depth > maxDepth { return [.paragraph(inline(pieces, in: source))] }
        return groups(pieces, at: base).map { group in
            // Runs without a block element: an HTML block, or text the parser could not place.
            guard let element = group.element else { return .paragraph(inline(group.pieces, in: source)) }
            return block(element, group.pieces, in: source, base: base, depth: depth)
        }
    }

    private static func block(_ element: PresentationIntent.IntentType, _ pieces: [Piece], in source: AttributedString,
                              base: Int, depth: Int) -> MarkdownBlock {
        switch element.kind {
        case .header(let level):
            return .heading(level: level, text: inline(pieces, in: source))
        case .codeBlock(let hint):
            return .code(language: hint?.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "",
                         code: code(pieces, in: source))
        case .blockQuote:
            return .quote(blocks(pieces, in: source, base: base + 1, depth: depth + 1))
        case .orderedList:
            return list(pieces, in: source, base: base, depth: depth, ordered: true)
        case .unorderedList:
            return list(pieces, in: source, base: base, depth: depth, ordered: false)
        case .table(let columns):
            return table(pieces, in: source, base: base, columns: columns)
        case .thematicBreak:
            return .rule
        default:
            return .paragraph(inline(pieces, in: source))
        }
    }

    private static func list(_ pieces: [Piece], in source: AttributedString, base: Int, depth: Int, ordered: Bool) -> MarkdownBlock {
        var start: Int?
        var items: [[MarkdownBlock]] = []
        for group in groups(pieces, at: base + 1) {
            // The first item's number is where the list starts; bullet items also carry ordinals, so ignore those.
            if ordered, start == nil, case .listItem(let ordinal) = group.element?.kind { start = ordinal }
            items.append(checkboxed(blocks(group.pieces, in: source, base: base + 2, depth: depth + 1)))
        }
        return .list(start: start, items: items)
    }

    private static func table(_ pieces: [Piece], in source: AttributedString, base: Int,
                              columns: [PresentationIntent.TableColumn]) -> MarkdownBlock {
        var header: [AttributedString] = []
        var rows: [[AttributedString]] = []
        for row in groups(pieces, at: base + 1) {
            // Foundation skips runs for empty cells. Keep the original column indices.
            var cells = Array(repeating: AttributedString(), count: columns.count)
            for cell in groups(row.pieces, at: base + 2) {
                guard case .tableCell(let columnIndex) = cell.element?.kind,
                      cells.indices.contains(columnIndex) else { continue }
                cells[columnIndex] = inline(cell.pieces, in: source)
            }
            if case .tableHeaderRow = row.element?.kind, header.isEmpty { header = cells } else { rows.append(cells) }
        }
        if header.isEmpty { header = Array(repeating: AttributedString(), count: columns.count) }
        return .table(alignment: columns.map(\.alignment), header: header, rows: rows)
    }

    /// A task item begins with `[ ] ` or `[x] `; a box reads better than the raw brackets.
    private static func checkboxed(_ blocks: [MarkdownBlock]) -> [MarkdownBlock] {
        guard case .paragraph(var text)? = blocks.first else { return blocks }
        let plain = String(text.characters)
        let box: Character?
        if plain.hasPrefix("[ ] ") { box = "☐" }
        else if plain.hasPrefix("[x] ") || plain.hasPrefix("[X] ") { box = "☑" }
        else { box = nil }
        guard let box else { return blocks }
        text.replaceSubrange(text.startIndex..<text.index(text.startIndex, offsetByCharacters: 3),
                             with: AttributedString(String(box)))
        return [.paragraph(text)] + Array(blocks.dropFirst())
    }

    /// The text of a leaf block: inline styling kept, block styling dropped so the view stays in
    /// charge of layout. A soft line break shows as a new line, as the chat did before.
    private static func inline(_ pieces: [Piece], in source: AttributedString) -> AttributedString {
        var result = AttributedString()
        for piece in pieces {
            var attributes = AttributeContainer()
            let intent = piece.inline.subtracting([.softBreak, .lineBreak, .inlineHTML, .blockHTML])
            if !intent.isEmpty { attributes[AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute.self] = intent }
            if let link = piece.link, isOpenable(link) { attributes[AttributeScopes.FoundationAttributes.LinkAttribute.self] = link }
            let text = piece.inline.contains(.softBreak) ? "\n" : String(source[piece.range].characters)
            result += AttributedString(text, attributes: attributes)
        }
        var end = result.endIndex
        while end > result.startIndex, result.characters[result.index(beforeCharacter: end)].isWhitespace {
            end = result.index(beforeCharacter: end)
        }
        return AttributedString(result[..<end])
    }

    private static func code(_ pieces: [Piece], in source: AttributedString) -> String {
        var text = pieces.map { String(source[$0.range].characters) }.joined()
        while text.hasSuffix("\n") { text.removeLast() }
        return text
    }

    private static func isOpenable(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return openableSchemes.contains(scheme)
    }
}

/// Lets a reply that is still arriving preview as Markdown: syntax the model has only half
/// written is closed or hidden in the displayed copy. Ported from Android's `StreamingMarkdown`.
enum MarkdownStreamPreview {
    static func preview(_ markdown: String) -> String {
        if markdown.isEmpty { return markdown }
        // Punctuation inside a code block is content: never finished or hidden.
        if insideFence(markdown) { return markdown }
        return closeInline(softenPendingTable(hideUnfinishedLink(markdown)))
    }

    private struct Fence {
        let marker: String
        let info: String
    }

    /// An opening or closing fence line: up to three spaces, then three or more backticks or tildes.
    private static func fence<S: Sequence>(_ line: S) -> Fence? where S.Element == Character {
        let chars = Array(line)
        var index = 0
        while index < chars.count, index < 3, chars[index] == " " { index += 1 }
        guard index < chars.count, chars[index] == "`" || chars[index] == "~" else { return nil }
        let char = chars[index]
        let start = index
        while index < chars.count, chars[index] == char { index += 1 }
        guard index - start >= 3 else { return nil }
        return Fence(marker: String(repeating: char, count: index - start), info: String(chars[index...]))
    }

    /// Lines without their endings, so `\r\n` from a server reads the same as `\n`.
    private static func lines(_ source: String) -> [[Character]] {
        source.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            var line = Array(line)
            if line.last == "\r" { line.removeLast() }
            return line
        }
    }

    private static func insideFence(_ source: String) -> Bool {
        var open: String?
        for text in lines(source) {
            guard let line = fence(text) else { continue }
            if open == nil { open = line.marker }
            else if line.marker.first == open?.first, line.marker.count >= (open?.count ?? 0),
                    line.info.allSatisfy(\.isWhitespace) { open = nil }
        }
        return open != nil
    }

    /// Replaces a link whose address is still arriving (`[label](https://exa`), or a bare `[label`
    /// at the very end, with its label so the raw brackets never flash on screen.
    private static func hideUnfinishedLink(_ source: String) -> String {
        let chars = Array(source)
        // With `address`, the bracket needs `](` and no closing parenthesis yet to count; without
        // it, a bare `[label` cut off at the very end counts.
        func unfinished(_ address: Bool) -> (start: Int, label: Range<Int>)? {
            for open in chars.indices where chars[open] == "[" {
                var close = open + 1
                while close < chars.count, chars[close] != "]", chars[close] != "\n" { close += 1 }
                if address {
                    guard close + 1 < chars.count, chars[close] == "]", chars[close + 1] == "(" else { continue }
                    guard !((close + 2)..<chars.count).contains(where: { chars[$0] == ")" || chars[$0] == "\n" }) else { continue }
                } else if close < chars.count { continue }
                let start = open > chars.startIndex && chars[open - 1] == "!" ? open - 1 : open
                return (start, (open + 1)..<close)
            }
            return nil
        }
        guard let link = unfinished(true) ?? unfinished(false) else { return source }
        return String(chars[..<link.start]) + String(chars[link.label])
    }

    /// A table only becomes one once its divider row is complete. Until then the pipes would show
    /// as plain text, so the header is previewed as `名称 · 价格`.
    private static func softenPendingTable(_ source: String) -> String {
        var copy = lines(source).map { String($0) }
        let complete = zip(copy, copy.dropFirst()).contains { header, divider in
            startsWithPipe(header) && completeDivider(divider, cells(header).count)
        }
        let last = copy.count - 1
        if complete || last < 0 { return source }
        let divider = last > 0 && copy[last].trimmed.allSatisfy { "|:- ".contains($0) } && startsWithPipe(copy[last - 1])
        if divider {
            copy[last - 1] = cells(copy[last - 1]).joined(separator: " · ")
            copy[last] = ""
        } else if startsWithPipe(copy[last]) {
            copy[last] = cells(copy[last]).joined(separator: " · ")
        } else { return source }
        return copy.joined(separator: "\n")
    }

    private static func startsWithPipe(_ line: String) -> Bool {
        line.drop(while: \.isWhitespace).hasPrefix("|")
    }

    /// Table cells of a row. Kotlin's split drops trailing empty cells; keep that so counts match.
    private static func cells(_ line: String) -> [String] {
        var parts = line.trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "|")).components(separatedBy: "|").map(\.trimmed)
        while parts.count > 1, parts.last == "" { parts.removeLast() }
        return parts
    }

    /// The divider row needs one cell per header column, each an optional colon, dashes, an optional colon.
    private static func completeDivider(_ line: String, _ columns: Int) -> Bool {
        guard columns > 0 else { return false }
        let parts = cells(line)
        return parts.count == columns && parts.allSatisfy(isDividerCell)
    }

    private static func isDividerCell(_ cell: String) -> Bool {
        var cell = Substring(cell)
        if cell.hasPrefix(":") { cell = cell.dropFirst() }
        if cell.hasSuffix(":") { cell = cell.dropLast() }
        return !cell.isEmpty && cell.allSatisfy { $0 == "-" }
    }

    private struct Open {
        let marker: String
        let index: Int
    }

    /// Closes emphasis and code spans the model has opened but not finished, outside fenced code.
    private static func closeInline(_ source: String) -> String {
        let chars = Array(source)
        var opened: [Open] = []
        var openFence: String?
        var code: String?
        var index = 0
        var lineStart = true
        while index < chars.count {
            if lineStart {
                let end = chars[index...].firstIndex(of: "\n") ?? chars.count
                if let line = fence(chars[index..<end]) {
                    if openFence == nil { openFence = line.marker }
                    else if line.marker.first == openFence?.first, line.marker.count >= (openFence?.count ?? 0),
                            line.info.allSatisfy(\.isWhitespace) { openFence = nil }
                    index = end
                    continue
                }
            }
            let char = chars[index]
            if char == "\n" { lineStart = true; index += 1; continue }
            lineStart = false
            if openFence != nil { index += 1; continue }
            if char == "\\" { index = min(index + 2, chars.count); continue }
            if char == "]", index + 1 < chars.count, chars[index + 1] == "(" {
                // The address of a finished link is not visible text; skip over it.
                if let end = ((index + 2)..<chars.count).first(where: { chars[$0] == ")" }) { index = end + 1; continue }
            }
            if char == "`" {
                let count = runLength(chars, from: index)
                let marker = String(repeating: "`", count: count)
                if code == marker { opened.removeLast(); code = nil }
                else if code == nil { opened.append(Open(marker: marker, index: index)); code = marker }
                index += count
                continue
            }
            if code != nil || !"*_~".contains(char) { index += 1; continue }
            let count = runLength(chars, from: index)
            let previous = index > chars.startIndex ? chars[index - 1] : nil
            let next = index + count < chars.count ? chars[index + count] : nil
            let canClose = previous?.isWhitespace == false
            let canOpen = next?.isWhitespace != true
                && (previous.map { $0.isWhitespace || "([{>.,:;!?".contains($0) } ?? true)
            var remaining = count
            var offset = 0
            while remaining > 0 {
                if canClose, let top = opened.last, top.marker.first == char, top.marker.count <= remaining {
                    opened.removeLast()
                    remaining -= top.marker.count
                    offset += top.marker.count
                } else {
                    let width = remaining >= 2 ? 2 : 1
                    // A single tilde never opens a strikethrough.
                    if canOpen, !(char == "~" && width == 1) {
                        opened.append(Open(marker: String(repeating: char, count: width), index: index + offset))
                    }
                    remaining -= width
                    offset += width
                }
            }
            index += count
        }
        var result = chars
        for open in opened.reversed() {
            // A marker that is the last thing written is dropped; otherwise the text is closed with its pair.
            if open.index + open.marker.count == result.count { result.removeLast(open.marker.count) }
            else { result.append(contentsOf: open.marker) }
        }
        return String(result)
    }

    private static func runLength(_ chars: [Character], from start: Int) -> Int {
        var end = start
        while end < chars.count, chars[end] == chars[start] { end += 1 }
        return end - start
    }
}

// MARK: - Views

/// A reply laid out block by block: headings, lists, quotes, tables and code keep their
/// structure, inline styling stays. While `streaming`, half-written syntax is previewed, not shown raw.
struct MarkdownText: View {
    let markdown: String
    var streaming = false
    var onQuote: (() -> Void)?
    var onRowQuote: ((String) -> Void)?
    @Environment(\.appLanguage) private var appLanguage
    @State private var cache = MarkdownParseCache()

    var body: some View {
        let _ = appLanguage
        MarkdownBlocks(blocks: cache.blocks(for: markdown, streaming: streaming), onQuote: onQuote)
            .environment(\.tableQuote, onRowQuote)
            .frame(maxWidth: .infinity, alignment: .leading)
            .tint(.accentColor)
    }
}

/// Keeps the last parse, so a reply is parsed again only when its text changes, not on every redraw.
@MainActor
private final class MarkdownParseCache {
    private var source: String?
    private var streaming = false
    private var blocks: [MarkdownBlock] = []

    func blocks(for markdown: String, streaming: Bool) -> [MarkdownBlock] {
        if markdown != source || streaming != self.streaming {
            blocks = MarkdownParser.parse(markdown, streaming: streaming)
            source = markdown
            self.streaming = streaming
        }
        return blocks
    }
}

private struct MarkdownBlocks: View {
    let blocks: [MarkdownBlock]
    var depth = 0
    var spacing: CGFloat = 13
    var onQuote: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                let view = MarkdownBlockView(block: block, depth: depth, onQuote: onQuote)
                // Give horizontal gestures inside tables and code to their own scroll views.
                switch block {
                case .paragraph, .heading:
                    if let onQuote {
                        view.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            .modifier(SwipeToQuote(quote: onQuote))
                    } else { view }
                default: view
                }
            }
        }
    }
}

private struct MarkdownBlockView: View {
    let block: MarkdownBlock
    let depth: Int
    let onQuote: (() -> Void)?

    var body: some View {
        switch block {
        case .paragraph(let text):
            Text(text).font(.body).foregroundStyle(Brand.glyph).lineSpacing(6).fixedSize(horizontal: false, vertical: true)
        case .heading(let level, let text):
            Text(text).font(headingFont(level)).lineSpacing(5)
                .padding(.top, level == 1 ? 6 : 4).fixedSize(horizontal: false, vertical: true)
        case .code(let language, let code):
            MarkdownCodeBlock(language: language, code: code)
        case .quote(let blocks):
            MarkdownBlocks(blocks: blocks, depth: depth + 1, onQuote: onQuote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Brand.fill, in: RoundedRectangle(cornerRadius: 12))
        case .list(let start, let items):
            MarkdownList(start: start, items: items, depth: depth, onQuote: onQuote)
        case .table(let alignment, let header, let rows):
            MarkdownTable(alignment: alignment, header: header, rows: rows)
        case .rule:
            Rectangle().fill(Brand.hair).frame(height: 0.5).padding(.vertical, 2)
                .accessibilityHidden(true)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: .headline
        default: .body.weight(.medium)
        }
    }
}

private struct MarkdownList: View {
    let start: Int?
    let items: [[MarkdownBlock]]
    let depth: Int
    let onQuote: (() -> Void)?
    @ScaledMetric(relativeTo: .body) private var digit: CGFloat = 10

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                HStack(alignment: .top, spacing: 0) {
                    Text(verbatim: marker(index)).monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: markerWidth, alignment: start == nil ? .center : .trailing)
                    MarkdownBlocks(blocks: item, depth: depth + 1, spacing: 4, onQuote: onQuote)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// One marker column for the whole list, wide enough for the largest number, so items line up.
    private var markerWidth: CGFloat {
        guard let start else { return digit * 2 }
        return digit * CGFloat(String(start + items.count - 1).count) + digit
    }

    private func marker(_ index: Int) -> String {
        guard let start else { return depth % 2 == 0 ? "•" : "◦" }
        return "\(start + index)."
    }
}

/// A light bar with the language on the left and a copy button on the right; the code itself
/// scrolls sideways instead of wrapping.
private struct MarkdownCodeBlock: View {
    let language: String
    let code: String
    @State private var copied = false
    @Environment(\.appLanguage) private var appLanguage

    var body: some View {
        let _ = appLanguage
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                if !language.isEmpty {
                    Text(verbatim: language).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                        .accessibilityIdentifier("code.language")
                }
                Spacer(minLength: 0)
                Button {
                    UIPasteboard.general.string = code
                    copied = true
                } label: {
                    Label(copied ? L10n.text("已复制", "已複製", "Copied") : L10n.text("复制", "複製", "Copy"),
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(copied ? Brand.ink : Color.secondary)
                }
                .buttonStyle(.plain)
                .disabled(code.isEmpty).opacity(code.isEmpty ? 0.4 : 1)
                .accessibilityIdentifier("code.copy")
            }
            .padding(.leading, 11).padding(.trailing, 6).padding(.vertical, 4)
            .textSelection(.disabled)
            Rectangle().fill(Brand.hair).frame(height: 0.5).accessibilityHidden(true)
            ScrollView(.horizontal) {
                Text(verbatim: code)
                    .font(.system(.footnote, design: .monospaced)).lineSpacing(4)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 11).padding(.vertical, 9)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal).scrollIndicators(.hidden)
        }
        .background(Brand.fill, in: RoundedRectangle(cornerRadius: 12))
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = false }
        }
    }
}

private struct TableQuoteKey: EnvironmentKey {
    static let defaultValue: ((String) -> Void)? = nil
}

private extension EnvironmentValues {
    var tableQuote: ((String) -> Void)? {
        get { self[TableQuoteKey.self] }
        set { self[TableQuoteKey.self] = newValue }
    }
}

private struct MarkdownTable: View {
    let alignment: [PresentationIntent.TableColumn.Alignment]
    let header: [AttributedString]
    let rows: [[AttributedString]]
    @State private var viewport: CGFloat = 0
    @Environment(\.tableQuote) private var quote
    @State private var selected: ReplyTableRow?
    @State private var showFull = false
    @ScaledMetric(relativeTo: .footnote) private var readableWidth: CGFloat = 88

    private struct Cell: Identifiable {
        let id: Int
        let row: Int
        let text: AttributedString
        let alignment: TextAlignment
    }

    private var cells: [Cell] {
        var next = 0
        return ([header] + rows).enumerated().flatMap { row, cells in
            cells.enumerated().map { column, text in
                defer { next += 1 }
                let side = alignment.indices.contains(column) ? alignment[column] : .left
                return Cell(id: next, row: row, text: text, alignment: Self.textAlignment(side))
            }
        }
    }

    var body: some View {
        if header.count >= 2, !rows.isEmpty {
            ReplyTable(header: header, rows: rows, alignment: alignment, interactive: quote != nil,
                       select: { selected = $0 }, expand: { showFull = true })
                .sheet(item: $selected) { row in
                    ReplyRowSheet(row: row) { text in selected = nil; quote?(text) }
                }
                .sheet(isPresented: $showFull) {
                    NavigationStack {
                        ScrollView { fullTable.padding(.horizontal, 14) }
                            .navigationTitle(L10n.text("完整表格", "完整表格", "Full table"))
                            .navigationBarTitleDisplayMode(.inline)
                            .toolbar { Button(L10n.text("完成", "完成", "Done")) { showFull = false } }
                    }
                }
        } else { fullTable }
    }

    private var fullTable: some View {
        ScrollView(.horizontal) {
            MarkdownTableLayout(columns: header.count, viewport: viewport, readableWidth: readableWidth) {
                ForEach(cells) { cell in
                    MarkdownTableCell(text: cell.text, header: cell.row == 0, alignment: cell.alignment)
                        .overlay(alignment: .trailing) {
                            if (cell.id + 1) % header.count != 0 {
                                Rectangle().fill(Brand.hair).frame(width: 0.5).accessibilityHidden(true)
                            }
                        }
                        .overlay(alignment: .bottom) {
                            if cell.row < rows.count {
                                Rectangle().fill(Brand.hair).frame(height: 0.5).accessibilityHidden(true)
                            }
                        }
                }
            }
            .overlay(Rectangle().strokeBorder(Brand.hair, lineWidth: 0.5).accessibilityHidden(true))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { viewport = $0 }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .accessibilityElement(children: .contain)
    }

    private static func textAlignment(_ column: PresentationIntent.TableColumn.Alignment) -> TextAlignment {
        switch column {
        case .center: .center
        case .right: .trailing
        case .left: .leading
        @unknown default: .leading
        }
    }
}

private struct MarkdownTableCell: View {
    let text: AttributedString
    let header: Bool
    let alignment: TextAlignment

    private var frame: Alignment {
        switch alignment {
        case .leading: .topLeading
        case .center: .top
        case .trailing: .topTrailing
        }
    }

    var body: some View {
        Text(text)
            .font(header ? .footnote.weight(.semibold) : .footnote)
            .lineSpacing(4)
            .multilineTextAlignment(alignment)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frame)
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(header ? Brand.fill : Color.clear)
    }
}

/// Keep short columns compact and split the remaining space among the long ones.
/// Only scroll if even the minimum readable widths would exceed the viewport.
enum MarkdownTableSizing {
    static func widths(ideal: [CGFloat], viewport: CGFloat, readable: CGFloat) -> [CGFloat] {
        guard !ideal.isEmpty else { return [] }
        let natural = ideal.map { min(max(ceil($0), 48), max(240, readable)) }
        let minimum = natural.reduce(0) { $0 + min($1, readable) }
        guard viewport.isFinite, viewport >= minimum else { return natural }
        var widths = natural
        var remaining = viewport
        for (offset, index) in natural.indices.sorted(by: { natural[$0] < natural[$1] }).enumerated() {
            let share = remaining / CGFloat(natural.count - offset)
            widths[index] = min(natural[index], share)
            remaining -= widths[index]
        }
        let extra = remaining / CGFloat(natural.count)
        return widths.map { $0 + extra }
    }
}

private struct MarkdownTableLayout: Layout {
    var columns: Int
    let viewport: CGFloat
    let readableWidth: CGFloat

    private struct Metrics {
        let widths: [CGFloat]
        let heights: [CGFloat]
    }

    private func metrics(_ subviews: Subviews) -> Metrics {
        let count = max(columns, 1)
        var ideal = [CGFloat](repeating: 0, count: count)
        for (index, cell) in subviews.enumerated() {
            ideal[index % count] = max(ideal[index % count], cell.sizeThatFits(.unspecified).width)
        }
        let widths = MarkdownTableSizing.widths(ideal: ideal, viewport: viewport, readable: readableWidth)
        var heights = [CGFloat](repeating: 0, count: (subviews.count + count - 1) / count)
        for (index, cell) in subviews.enumerated() {
            let size = cell.sizeThatFits(ProposedViewSize(width: widths[index % count], height: nil))
            heights[index / count] = max(heights[index / count], ceil(size.height))
        }
        return Metrics(widths: widths, heights: heights)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let metrics = metrics(subviews)
        return CGSize(width: metrics.widths.reduce(0, +), height: metrics.heights.reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let metrics = metrics(subviews)
        let count = metrics.widths.count
        var y = bounds.minY
        for (row, height) in metrics.heights.enumerated() {
            var x = bounds.minX
            for (column, width) in metrics.widths.enumerated() {
                if subviews.indices.contains(row * count + column) {
                    subviews[row * count + column].place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                                                          proposal: ProposedViewSize(width: width, height: height))
                }
                x += width
            }
            y += height
        }
    }
}
