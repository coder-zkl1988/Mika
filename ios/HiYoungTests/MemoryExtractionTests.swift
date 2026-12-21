import XCTest
@testable import WanDot

final class MemoryExtractionTests: XCTestCase {
    private let tea = MemoryItem(kind: .preference, text: "I prefer tea", pinned: true)

    private func apply(_ op: String, _ utterance: String, quote: String? = nil, content: String? = nil,
                       current: [MemoryItem]? = nil) throws -> [MemoryItem] {
        let row = ["op": op, "quote": quote ?? utterance, "content": content ?? utterance,
                   "kind": "preference", "target": "#1"]
        let reply = try JSONSerialization.data(withJSONObject: ["ops": [row]])
        return try MemoryExtraction.apply(String(decoding: reply, as: UTF8.self), utterance: utterance,
                                          related: [tea], to: current ?? [tea])
    }

    func testUnsubstantiatedTemporaryAndDuplicateMemoriesAreIgnored() throws {
        XCTAssertEqual(try apply("add", "Hello", quote: "I drink coffee", content: "I drink coffee"), [tea])
        XCTAssertEqual(try apply("add", "I like tea", content: "I like coffee"), [tea])
        XCTAssertEqual(try apply("add", "I PREFER TEA"), [tea])
        XCTAssertEqual(try apply("update", "This time I prefer coffee", content: "I prefer coffee"), [tea])
        XCTAssertEqual(try apply("update", "这次我喜欢红茶", content: "我喜欢红茶"), [tea])
        XCTAssertEqual(try apply("add", "不要记住我喜欢喝茶", content: "我喜欢喝茶"), [tea])
        XCTAssertEqual(try apply("add", "I do not like tea", content: "like tea"), [tea])
        XCTAssertEqual(try apply("update", "I work in Paris"), [tea])
        XCTAssertThrowsError(try MemoryExtraction.apply("not JSON", utterance: "I like tea", related: [], to: []))
    }

    func testOnlyExplicitRelevantForgetRequestsCanDeleteAnUnchangedNote() throws {
        for text in ["I like tea", "Please forget coffee", "Don't forget tea", "Never delete tea",
                     "Do not forget tea", "Can I remove tea from this recipe?", "请不要忘记 tea"] {
            XCTAssertEqual(try apply("forget", text), [tea], text)
        }
        XCTAssertEqual(try apply("forget", "Please forget my tea preference"), [])
        var newer = tea
        newer.text = "Manual edit"
        XCTAssertEqual(try apply("forget", "Forget tea", current: [newer]), [newer])
        XCTAssertEqual(try apply("update", "I prefer green tea", current: [newer]), [newer])
        XCTAssertEqual(try apply("update", "I prefer green tea", current: []), [])
    }

    func testSecretsDoNotEnterRecallOrExtraction() throws {
        for phrase in ["支付密码 123456", "動態碼 1234", "我的驗證碼是 １２３４", "One-time code: 1234",
                       "API_KEY=example", "Bearer abcd", "4111 1111 1111 1111", "sk-example-test"] {
            XCTAssertTrue(MemoryExtraction.sensitive(phrase), phrase)
            XCTAssertEqual(try apply("add", phrase), [tea])
        }
        var workspace = WorkspaceSnapshot()
        workspace.memories = [tea, MemoryItem(kind: .fact, text: "tea password: private")]
        XCTAssertFalse(workspace.systemAddendum(fallbackAssistantName: "Test")?.contains("private") ?? true)
        let related = MemoryExtraction.related(to: "tea", in: workspace.memories)
        XCTAssertEqual(related, [tea])
        let payload = try MemoryExtraction.request("tea", related: related)
        XCTAssertFalse(payload.contains("private"))
        XCTAssertFalse(payload.contains(tea.id))
        XCTAssertTrue(payload.contains("#1"))
    }

    func testBoundedSelectionAndWrites() throws {
        let memories = (1...12).map { MemoryItem(kind: .fact, text: "喜欢喝茶 \($0)", updatedAt: Int64($0)) }
        let related = MemoryExtraction.related(to: "请推荐喝茶的地方", in: memories)
        XCTAssertEqual(related.count, 10)
        XCTAssertEqual(related.first?.text, "喜欢喝茶 12")
        let texts = (1...6).map { "I prefer tea \($0)" }
        let ops = texts.map { ["op": "add", "quote": $0, "content": $0, "kind": "preference"] }
        let bytes = try JSONSerialization.data(withJSONObject: ["ops": ops])
        let result = try MemoryExtraction.apply(String(decoding: bytes, as: UTF8.self),
                                                utterance: texts.joined(separator: "; "), related: [], to: [])
        XCTAssertEqual(result.count, 5)
    }
}
