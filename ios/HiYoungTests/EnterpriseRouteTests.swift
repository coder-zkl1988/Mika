import XCTest
import UIKit
@testable import WanDot

final class EnterpriseRouteTests: XCTestCase {
    func testAutoFollowsMainAndStaysInAuthorizedCatalog() throws {
        let a = ModelChoice(id: "soyoung:1", label: "plain", tools: true)
        let b = ModelChoice(id: "soyoung:2", label: "vision", vision: true, tools: false)
        let c = ModelChoice(id: "soyoung:3", label: "both", vision: true, tools: true)
        let catalog = EnterpriseCatalog(models: [a, b, c], routes: nil)
        XCTAssertEqual(catalog.main(previous: a.id), a)
        XCTAssertEqual(catalog.vision(main: a.id, selection: nil, previous: nil), b)
        XCTAssertEqual(catalog.vision(main: c.id, selection: nil, previous: b.id), c)
        XCTAssertEqual(catalog.vision(main: c.id, selection: b.id, previous: nil), b)
        XCTAssertNil(catalog.vision(main: c.id, selection: "off", previous: nil))
        XCTAssertNil(catalog.vision(main: c.id, selection: "revoked", previous: nil))
        XCTAssertNil(EnterpriseCatalog(models: [a], routes: nil).vision(main: a.id, selection: nil, previous: nil))
    }

    @MainActor func testVisionRequestIncludesImageWithoutChangingMain() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appending(path: "sample.png")
        let random = UUID().uuidString.prefix(8)
        let png = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 80)).pngData { _ in
            String(random).draw(at: CGPoint(x: 10, y: 10), withAttributes: nil)
        }
        try png.write(to: file)
        let vault = Vault(root: root, owner: "route-test")
        var thread = Conversation(title: "Image")
        let picture = try await vault.store(file, as: "sample.png", in: thread.id)
        thread.lines = [ChatLine(body: .init(.user, "Read the image", files: [picture]))]
        let wire = #"{"object":"list","data":[{"id":"soyoung:1","capabilities":{"streaming":true,"vision":true},"input_modalities":["text"]},{"id":"soyoung:2","capabilities":{"streaming":true,"tools":false},"input_modalities":["image"]}]}"#
        let catalog = try EnterpriseCatalog(models: HarnessAPI.decodeModels(Data(wire.utf8)), routes: nil)
        let main = catalog.main(previous: "soyoung:1")
        let vision = try XCTUnwrap(catalog.vision(main: main?.id, selection: nil, previous: nil))
        let target = ChatTarget(base: URL(string: "https://example.invalid")!, token: "", model: vision)
        let data = try ChatService(http: .shared).payload(thread, target: target, vault: vault)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(payload["model"] as? String, "soyoung:2")
        let messages = try XCTUnwrap(payload["messages"] as? [[String: Any]])
        let content = try XCTUnwrap(messages.last?["content"] as? [[String: Any]])
        XCTAssertEqual(content.last?["type"] as? String, "image_url")
        XCTAssertEqual(main?.id, "soyoung:1")
        XCTAssertNil(payload["tools"])
    }

    func testMediaReferencesAndVoiceEnvelopeDoNotRequireLiveServices() throws {
        let job = EnterpriseMediaJob(id: UUID().uuidString, role: "image_gen", message: "user1", status: "unknown")
        var saved = Library()
        saved.mediaJobs = ["thread": job]
        saved.disabledServices = ["tts"]
        let data = try JSONEncoder().encode(saved)
        let restored = try JSONDecoder().decode(Library.self, from: data)
        XCTAssertEqual(restored.mediaJobs?["thread"], job)
        XCTAssertFalse(job.terminal)
        XCTAssertEqual(restored.disabledServices, ["tts"])
        XCTAssertFalse(String(decoding: data, as: UTF8.self).contains("https://"))
        let raw = Data([1, 2, 3, 4])
        let container = VoiceContainer.wav(raw, sampleRate: 16000)
        XCTAssertEqual(container.count, 48)
        XCTAssertEqual(container.suffix(raw.count), raw)
        XCTAssertEqual(container[24..<28], Data([0x80, 0x3e, 0, 0]))
    }

    func testOnlySupportedAvailableRoutesInPriorityOrder() throws {
        let wire = #"{"version":1,"revision":"r1","routes":[{"role":"vision","kind":"model","routeId":"second","priority":2,"enabled":true},{"role":"vision","kind":"model","routeId":"first","priority":1,"enabled":true},{"role":"asr","kind":"tool","routeId":"asr","enabled":false}]}"#
        let catalog = try JSONDecoder().decode(EnterpriseRoutes.self, from: Data(wire.utf8))
        XCTAssertEqual(catalog.candidates("vision", kind: "model").map(\.routeId), ["first", "second"])
        XCTAssertTrue(catalog.candidates("asr", kind: "tool").isEmpty)
        XCTAssertTrue(EnterpriseRoutes(version: 2, revision: "r1", routes: catalog.routes).candidates("vision", kind: "model").isEmpty)
    }
}
