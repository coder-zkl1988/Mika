import SwiftUI
import XCTest
@testable import WanDot

final class MarkdownTests: XCTestCase {
    private func parse(_ markdown: String, streaming: Bool = false) -> [MarkdownBlock] {
        MarkdownParser.parse(markdown, streaming: streaming)
    }

    private func characters<T: AttributedStringProtocol>(_ attributed: T) -> String {
        String(attributed.characters)
    }

    private func paragraph(_ markdown: String, streaming: Bool = false) -> AttributedString {
        guard case .paragraph(let text)? = parse(markdown, streaming: streaming).first else {
            XCTFail("Expected a paragraph in \(markdown.debugDescription)")
            return AttributedString()
        }
        return text
    }

    /// Inline style of the run of `attributed` whose characters are exactly `word`.
    private func style(_ attributed: AttributedString, _ word: String) -> InlinePresentationIntent? {
        run(attributed, word)?[AttributeScopes.FoundationAttributes.InlinePresentationIntentAttribute.self] ?? []
    }

    private func link(_ attributed: AttributedString, _ word: String) -> URL? {
        run(attributed, word)?[AttributeScopes.FoundationAttributes.LinkAttribute.self]
    }

    private func run(_ attributed: AttributedString, _ word: String) -> AttributedString.Runs.Run? {
        attributed.runs.first { characters(attributed[$0.range]) == word }
    }

    /// The reply as plain text: one line per block, in reading order.
    private func plain(_ blocks: [MarkdownBlock]) -> [String] {
        blocks.flatMap { block -> [String] in
            switch block {
            case .paragraph(let text): [characters(text)]
            case .heading(let level, let text): ["H\(level) \(characters(text))"]
            case .code(let language, let code): ["code \(language): \(code)"]
            case .quote(let inner): ["> " + plain(inner).joined(separator: "\n> ")]
            case .list(let start, let items):
                items.enumerated().map { index, item in
                    "\(start.map { "\($0 + index)." } ?? "•") " + plain(item).joined(separator: " / ")
                }
            case .table(_, let header, let rows): ([header] + rows).map { $0.map { characters($0) }.joined(separator: "|") }
            case .rule: ["---"]
            }
        }
    }

    private func quoteDepth(_ blocks: [MarkdownBlock]) -> Int {
        blocks.map { block in
            if case .quote(let inner) = block { return 1 + quoteDepth(inner) }
            return 0
        }.max() ?? 0
    }

    func testInlineFormattingIsPreserved() {
        let text = paragraph("a **粗** *斜* ~~删~~ `code` b")
        XCTAssertEqual(characters(text), "a 粗 斜 删 code b")
        XCTAssertEqual(style(text, "粗"), .stronglyEmphasized)
        XCTAssertEqual(style(text, "斜"), .emphasized)
        XCTAssertEqual(style(text, "删"), .strikethrough)
        XCTAssertEqual(style(text, "code"), .code)
        XCTAssertEqual(style(text, "a "), [])
        XCTAssertEqual(style(paragraph("***都***"), "都"), [.emphasized, .stronglyEmphasized])
    }

    func testOnlyOpenableSchemesBecomeLinks() {
        let text = paragraph("[官网](https://example.com) 和 [脚本](javascript:alert(1)) [大写](HTTPS://E.COM/X) [无协议](//example.com/x) [邮件](mailto:a@b.c)")
        XCTAssertEqual(characters(text), "官网 和 脚本 大写 无协议 邮件")
        XCTAssertEqual(link(text, "官网"), URL(string: "https://example.com"))
        XCTAssertNil(link(text, "脚本"))
        XCTAssertEqual(link(text, "大写")?.scheme?.lowercased(), "https")
        XCTAssertNil(link(text, "无协议"))
        XCTAssertEqual(link(text, "邮件"), URL(string: "mailto:a@b.c"))
    }

    func testSourceLineBreaksAreKept() {
        XCTAssertEqual(characters(paragraph("第一行\n第二行  \n第三行")), "第一行\n第二行\n第三行")
    }

    func testHeadingsCodeQuoteAndRule() {
        XCTAssertEqual(plain(parse("# 标题\n\n## 小标题\n\n```kotlin\nval x = 1\n```\n\n> 引用\n\n---\n")),
                       ["H1 标题", "H2 小标题", "code kotlin: val x = 1", "> 引用", "---"])
        XCTAssertEqual(plain(parse("## Title ##\n\n#hashtag 不是标题")), ["H2 Title", "#hashtag 不是标题"])
    }

    func testCodeBlockLanguageAndIndentedCode() {
        XCTAssertEqual(plain(parse("```bash -e\necho hi\n```")), ["code bash: echo hi"])
        XCTAssertEqual(plain(parse("```\n{\"ok\": true}\n```")), ["code : {\"ok\": true}"])
        XCTAssertEqual(plain(parse("    val a = 1")), ["code : val a = 1"])
        XCTAssertEqual(plain(parse("````\n```\ninner\n```\n````\n")), ["code : ```\ninner\n```"])
    }

    func testNestedListsKeepTheirStructure() {
        XCTAssertEqual(plain(parse("1. 一\n   - 甲\n   - 乙\n2. 二\n")), ["1. 一 / • 甲 / • 乙", "2. 二"])
        XCTAssertEqual(plain(parse("3. 三\n4. 四")), ["3. 三", "4. 四"])
        XCTAssertEqual(plain(parse("- - a\n- - b")), ["• • a", "• • b"])
        XCTAssertEqual(plain(parse("- 首行\n\n  续段\n\n- 次")), ["• 首行 / 续段", "• 次"])
        XCTAssertEqual(plain(parse("- 步骤\n\n  ```\n  code\n  ```\n")), ["• 步骤 / code : code"])
        XCTAssertEqual(plain(parse("> - x\n> - y")), ["> • x\n> • y"])
    }

    func testTableIsPaddedAndKeepsInlineFormatting() throws {
        let blocks = parse("| 名称 | 价格 |\n|---|---|\n| **苹果** | 5 |\n| 梨 |")
        XCTAssertEqual(plain(blocks), ["名称|价格", "苹果|5", "梨|"])
        guard case .table(_, let header, let rows)? = blocks.first else { return XCTFail("Expected a table") }
        XCTAssertEqual(header.count, 2)
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows.allSatisfy { $0.count == 2 })
        XCTAssertEqual(style(rows[0][0], "苹果"), .stronglyEmphasized)
    }

    func testBlankCellsDoNotShiftTheFollowingColumn() {
        let source = "| 看点 | 变动 | 说明 |\n| --- | --- | --- |\n| 营收 | | 增长 |\n| | 2% | 持平 |"
        for streaming in [false, true] {
            XCTAssertEqual(plain(parse(source, streaming: streaming)), ["看点|变动|说明", "营收||增长", "|2%|持平"])
        }
    }

    func testTableWidthFitsCompactPhonesAndScrollsOnlyWhenNecessary() {
        for width in [CGFloat(244), 284, 357, 366, 700] {
            let columns = MarkdownTableSizing.widths(ideal: [490, 720], viewport: width, readable: 88)
            XCTAssertEqual(columns, [width / 2, width / 2])
        }
        XCTAssertEqual(MarkdownTableSizing.widths(ideal: [56, 400, 400], viewport: 320, readable: 88), [56, 132, 132])
        XCTAssertEqual(MarkdownTableSizing.widths(ideal: [280, 300, 250, 390], viewport: 320, readable: 88), [240, 240, 240, 240])
        XCTAssertEqual(MarkdownTableSizing.widths(ideal: [410, 440], viewport: 284, readable: 160), [240, 240])
    }

    func testTableColumnAlignmentAndExtraCells() {
        XCTAssertEqual(plain(parse("| a | b |\n|---|---|\n| 1 | 2 | 3 |")), ["a|b", "1|2"])
        XCTAssertEqual(plain(parse("| a | b |\n|---|---|")), ["a|b"])
        guard case .table(let alignment, _, _)? = parse("| L | C | R |\n|:--|:-:|--:|\n| 1 | 2 | 3 |").first else {
            return XCTFail("Expected a table")
        }
        XCTAssertEqual(alignment, [.left, .center, .right])
    }

    func testTaskItemsShowBoxes() {
        XCTAssertEqual(plain(parse("- [ ] 待办\n- [x] 完成\n- [X] 大写\n- 普通")), ["• ☐ 待办", "• ☑ 完成", "• ☑ 大写", "• 普通"])
        // Only a list item starts with a task marker; a paragraph keeps its brackets.
        XCTAssertEqual(plain(parse("[ ] 不是列表")), ["[ ] 不是列表"])
    }

    func testHTMLIsShownAsText() {
        XCTAssertEqual(plain(parse("<div>\nblock\n</div>\n\nafter <b>x</b>")), ["<div>\nblock\n</div>", "after <b>x</b>"])
        XCTAssertEqual(style(paragraph("a <b>b</b>"), "<b>"), [])
    }

    func testPartialAndMalformedInputNeverThrows() {
        XCTAssertEqual(plain(parse("看这里:\n```py\nprint(1)")), ["看这里:", "code py: print(1)"])
        XCTAssertEqual(plain(parse("**没写完")), ["**没写完"])
        XCTAssertEqual(plain(parse("| a | b |\n|--")), ["| a | b |\n|--"])
        XCTAssertEqual(parse(""), [])
        XCTAssertEqual(parse("  \n\n"), [])
        XCTAssertFalse(parse(String(repeating: ">", count: 500) + " 很深").isEmpty)
        XCTAssertFalse(parse((1...30).map { String(repeating: "  ", count: $0) + "- l\($0)" }.joined(separator: "\n")).isEmpty)
        XCTAssertFalse(parse("[x](  \n ![](<) <div> \u{0} ` `` *_*_ \\").isEmpty)
        XCTAssertFalse(parse("a\u{0}b\u{1}c\u{7f}").isEmpty)
        XCTAssertEqual(characters(paragraph("a\r\nb")), "a\nb")
    }

    func testDeepNestingIsFlattenedInsteadOfRecursingForever() {
        let blocks = parse(String(repeating: "> ", count: 40) + "x")
        XCTAssertEqual(quoteDepth(blocks), MarkdownParser.maxDepth + 1)
        XCTAssertEqual(plain(blocks), [String(repeating: "> ", count: MarkdownParser.maxDepth + 1) + "x"])
    }

    func testStreamingClosesUnclosedInlineSyntax() {
        let bold = paragraph("先说 **重点", streaming: true)
        XCTAssertEqual(characters(bold), "先说 重点")
        XCTAssertEqual(style(bold, "重点"), .stronglyEmphasized)
        XCTAssertEqual(characters(paragraph("先说 **", streaming: true)), "先说")
        let code = paragraph("用 `command", streaming: true)
        XCTAssertEqual(characters(code), "用 command")
        XCTAssertEqual(style(code, "command"), .code)
        let strike = paragraph("~~旧内容", streaming: true)
        XCTAssertEqual(characters(strike), "旧内容")
        XCTAssertEqual(style(strike, "旧内容"), .strikethrough)
        // A finished reply is shown exactly as written.
        XCTAssertEqual(characters(paragraph("先说 **重点")), "先说 **重点")
    }

    func testStreamingHidesUnfinishedLinksAndPendingTables() {
        let text = paragraph("看 [官网](https://exam", streaming: true)
        XCTAssertEqual(characters(text), "看 官网")
        XCTAssertNil(link(text, "官网"))
        XCTAssertEqual(characters(paragraph("看 [官网", streaming: true)), "看 官网")
        XCTAssertEqual(characters(paragraph("看 [官网](https://example.com) 还有 [下", streaming: true)), "看 官网 还有 下")
        XCTAssertEqual(plain(parse("# 标题\n\n- 列表项", streaming: true)), ["H1 标题", "• 列表项"])
        XCTAssertEqual(plain(parse("```kotlin\nval x = 1", streaming: true)), ["code kotlin: val x = 1"])
        XCTAssertEqual(plain(parse("```\n[x](https://unfinished", streaming: true)), ["code : [x](https://unfinished"])
        XCTAssertEqual(plain(parse("| 名称 | 价格 |\n|---", streaming: true)), ["名称 · 价格"])
        XCTAssertEqual(plain(parse("| 名称 | 价格 |", streaming: true)), ["名称 · 价格"])
        XCTAssertEqual(plain(parse("| 名称 | 价格 |\n|---|---|\n| 苹果 | 5 |", streaming: true)), ["名称|价格", "苹果|5"])
    }

    func testStreamingLeavesFencedCodeAlone() {
        XCTAssertEqual(plain(parse("```\n[not a link](https://x **bold", streaming: true)), ["code : [not a link](https://x **bold"])
        XCTAssertEqual(plain(parse("```js\ncode\n``", streaming: true)), ["code js: code\n``"])
        // The closing fence has arrived: normal rules apply again.
        XCTAssertEqual(plain(parse("```\nx\n```\n**bold", streaming: true)), ["code : x", "bold"])
    }

    /// The reply is shown after every single character of it, so every prefix has to lay out without
    /// showing half-written syntax.
    func testEveryPrefixOfAStreamLaysOutCleanly() {
        let reply = "## 标题\n\n正文 **加粗**、`代码`、[链接](https://example.com)。\n\n- 一\n  - 二\n\n> 引用\n\n```swift\nlet x = 1\n```\n\n| 名称 | 价格 |\n|---|---|\n| 苹果 | 5 |\n\n---\n\n收尾。"
        for end in reply.indices {
            let prefix = String(reply[...end])
            let visible = plain(parse(prefix, streaming: true)).joined(separator: "\n")
            XCTAssertFalse(visible.contains("]("), "\(prefix.debugDescription) shows a raw link")
            XCTAssertFalse(visible.contains("**"), "\(prefix.debugDescription) shows a raw marker")
        }
        // Once the whole reply is in, the streamed preview is exactly the finished layout.
        XCTAssertEqual(parse(reply, streaming: true), parse(reply))
        XCTAssertEqual(plain(parse(reply)), ["H2 标题", "正文 加粗、代码、链接。", "• 一 / • 二", "> 引用", "code swift: let x = 1",
                                             "名称|价格", "苹果|5", "---", "收尾。"])
    }

    /// Builds the real view tree for every block kind. ImageRenderer does not paint scroll-view
    /// contents, so this guards against layout crashes, not pixels.
    @MainActor
    func testViewsLayOutEveryBlockKind() throws {
        let reply = "# 标题\n\n正文 **加粗** `代码`\n\n- 一\n  - 二\n- [x] 完成\n\n> 引用\n\n```swift\nlet x = 1\n```\n\n| 名称 | 价格 |\n|:--|--:|\n| 苹果 | 5 |\n\n---\n"
        for streaming in [false, true] {
            let renderer = ImageRenderer(content: MarkdownText(markdown: reply, streaming: streaming))
            renderer.proposedSize = ProposedViewSize(width: 357, height: nil)
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage, "Streaming \(streaming): the block views must render")
            XCTAssertEqual(image.width, 357)
            XCTAssertGreaterThan(image.height, 0)
        }
    }
}
