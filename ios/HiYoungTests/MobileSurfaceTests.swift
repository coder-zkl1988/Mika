import XCTest
@testable import WanDot

final class MobileSurfaceTests: XCTestCase {
    func testWeatherIsReadOnlyAndRequiresValidTemperatures() throws {
        let valid = sample.replacingOccurrences(of: #""component":"Choice","title":"When?","options":["Morning","Afternoon"]"#,
            with: #""component":"Weather","title":"Beijing","temperature":4,"low":-2,"high":8,"unit":"°C""#)
        let card = try XCTUnwrap(MobileSurface.read(valid).cards.first)
        XCTAssertFalse(card.decision)
        XCTAssertTrue(card.plain.contains("4°C"))
        XCTAssertTrue(MobileSurface.read(valid.replacingOccurrences(of: "-2", with: "20")).cards.isEmpty)
    }

    private var sample: String {
        MobileSurface.instructions.components(separatedBy: "Example:\n")[1].components(separatedBy: "\nUse a short")[0]
    }

    func testHistoryAndDecisionReplayWithoutExecutableMetadata() throws {
        let text = "Choose a time\n\n" + sample
        let message = VisibleMessage(.assistant, text)
        let restored = try JSONDecoder().decode(VisibleMessage.self, from: JSONEncoder().encode(message))
        let surface = MobileSurface.read(restored.text)
        let card = try XCTUnwrap(surface.cards.first)
        XCTAssertEqual(surface.prose, "Choose a time")
        XCTAssertFalse(surface.plain.contains("surfaceId"))
        XCTAssertEqual(card.labels, ["Morning", "Afternoon"])
        XCTAssertEqual(card.selected(card.reply([1])), [1])
        XCTAssertTrue(card.selected(card.reply([0,1])).isEmpty)
        XCTAssertTrue(card.selected("unrelated").isEmpty)
    }

    func testProgressStreamUsesOnlyCompleteEvents() throws {
        let start = #"[{"version":"1.0","createSurface":{"surfaceId":"r","catalogId":"urn:iyoung:cards:1"}},{"version":"1.0","updateComponents":{"surfaceId":"r","components":[{"id":"root","component":"Progress","title":"Report","steps":["Read","Compare"],"completed":0}]}}"#
        let patch = #",{"version":"1.0","updateDataModel":{"surfaceId":"r","path":"/root/completed","value":1}}"#
        let partial = "```a2ui\n" + start
        XCTAssertEqual(MobileSurface.read(partial + patch.prefix(25), streaming: true).cards.first?.completed, 0)
        XCTAssertEqual(MobileSurface.read(partial + patch, streaming: true).cards.first?.completed, 1)
        let full = partial + patch + "]\n```"
        XCTAssertEqual(MobileSurface.read(full).cards.first?.completed, 1)
        XCTAssertTrue(MobileSurface.read(full.replacingOccurrences(of: "completed\":0", with: "completed\":2")).cards.isEmpty)
        XCTAssertTrue(MobileSurface.read(full.replacingOccurrences(of: "value\":1", with: "value\":3")).cards.isEmpty)
    }

    func testMalformedAndUntrustedBlocksFallBackToText() {
        let invalid = ["Plain **Markdown**", String(sample.dropLast(8)), sample + "\ntext", sample + "\n" + sample,
            sample.replacingOccurrences(of: "Morning", with: String(repeating: "x", count: 33000)),
            sample.replacingOccurrences(of: "Afternoon", with: "Morning"),
            sample.replacingOccurrences(of: "Choice", with: "WebView"),
            sample.replacingOccurrences(of: "cards:1", with: "foreign:1"),
            sample.replacingOccurrences(of: "1.0", with: "0.8"),
            sample.replacingOccurrences(of: "\"options\"", with: "\"action\":\"open\",\"options\"")]
        for text in invalid { XCTAssertEqual(MobileSurface.read(text), MobileSurface(prose: text)) }
        XCTAssertTrue(MobileSurface.read(String(sample.dropLast(4)), streaming: true).cards.isEmpty)
    }

    @MainActor
    func testOldOrBusyCardCannotSendOrReplaceDraft() throws {
        let app = AppStore()
        let line = ChatLine(body: VisibleMessage(.assistant, sample))
        var thread = Conversation(title: "选择")
        thread.lines = [line]
        app.guest.threads = [thread]
        app.open(thread.id)
        XCTAssertTrue(app.canReplyToCard(thread: thread.id, lineID: line.id))
        app.draft.text = "草稿"
        app.replyToCard("ignored", thread: thread.id, lineID: line.id)
        XCTAssertEqual(app.draft.text, "草稿")
        app.draft.text = ""
        app.generatingID = thread.id
        XCTAssertFalse(app.canReplyToCard(thread: thread.id, lineID: line.id))
        app.generatingID = nil
        app.guest.threads[0].lines.append(ChatLine(body: VisibleMessage(.user, "Later")))
        XCTAssertFalse(app.canReplyToCard(thread: thread.id, lineID: line.id))
    }
}
