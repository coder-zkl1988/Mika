import XCTest
@testable import WanDot

final class ChatQuoteTests: XCTestCase {
    private let block = "> [Quoting your earlier reply]\n> 1. 预算\n>    批注：how much?\n> 2. 附件:/workspace/inbox/quoted.txt(1 B)"

    func testAndroidWireFormatAndPastedNote() {
        var draft = ChatDraft()
        draft.quote("预算", from: .assistant)
        draft.quotes[0].note = "how "
        draft.quote("附件:/workspace/inbox/quoted.txt(1 B)", from: .assistant)
        draft.quotes[0].note += "much? "
        let sent = ChatQuote.compose(draft.quotes, words: "请核对")
        XCTAssertEqual(sent, block + "\n\n请核对")
        let parsed = ChatQuote.parse(sent)
        XCTAssertEqual(parsed.words, "请核对")
        XCTAssertEqual(parsed.items.map(\.text), draft.quotes.map(\.text))
        XCTAssertEqual(parsed.items.map(\.note), ["how much?", ""])
        draft.quote("换成我的话", from: .user)
        XCTAssertEqual(draft.quotes.count, 1)
        draft.quotes[0].note = "check\r\n附件:/workspace/inbox/quoted.txt(1 B)"
        XCTAssertEqual(ChatQuote.compose(draft.quotes, words: ""),
                       "> [Quoting my earlier message]\n> 1. 换成我的话\n>    批注：check 附件:/workspace/inbox/quoted.txt(1 B)")
    }

    func testLegacyQuoteAndSharedUTF16Limit() {
        let text = "1. 一\n二\n\n四\n五"
        let old = ChatQuote.compose([.init(from: .user, text: text)], words: "继续")
        XCTAssertEqual(old, "> [Quoting my earlier message]\n> 1. 一\n> 二\n>\n> 四\n> 五\n\n继续")
        XCTAssertEqual(ChatQuote.parse(old).items.first?.text, text)
        XCTAssertEqual(ChatQuote.parse("> plain Markdown").words, "> plain Markdown")
        let long = String(repeating: "字", count: 998)
        let clipped = ChatQuote.compose([.init(from: .assistant, text: long), .init(from: .assistant, text: "A🍏B")], words: "继续")
        XCTAssertEqual(ChatQuote.parse(clipped).items.map(\.text), [long, "A…"])
    }

    @MainActor
    func testDraftStaysWithConversationAndBlocksCardReply() {
        let app = AppStore()
        var first = Conversation(title: "预算")
        let line = ChatLine(body: .init(.assistant, "明细"))
        first.lines = [line]
        let second = Conversation(title: "工期")
        app.guest.threads = [first, second]
        app.open(first.id)
        app.draft.quote("明细", from: .assistant)
        app.draft.quotes[0].note = "还有税费吗？"
        XCTAssertFalse(app.canSend)
        XCTAssertFalse(app.canReplyToCard(thread: first.id, lineID: line.id))
        app.open(second.id)
        XCTAssertTrue(app.draft.quotes.isEmpty)
        app.open(first.id)
        XCTAssertEqual(app.draft.quotes.first?.note, "还有税费吗？")
    }

    @MainActor
    func testEditingOnlyChangesWordsAndKeepsQuotedContext() throws {
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        defer { try? FileManager.default.removeItem(at: root) }
        let app = AppStore(directory: root)
        app.personal = PersonalModel(base: URL(string: "http://127.0.0.1:1")!, name: "offline", key: "", vision: false)
        var thread = Conversation(title: "预算")
        let line = ChatLine(body: .init(.user, block + "\n\n请核对"))
        thread.lines = [line]
        try app.store(thread, account: false)
        app.open(thread.id)
        app.editAndResend(threadID: thread.id, lineID: line.id, newText: "请拆分预算")
        app.stopReply()
        XCTAssertEqual(app.current?.messages, [.init(.user, block + "\n\n请拆分预算")])
    }
}
