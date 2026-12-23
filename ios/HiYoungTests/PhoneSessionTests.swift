import XCTest
import UIKit
@testable import WanDot

@MainActor final class PhoneSessionTests: XCTestCase {
    func testProtocolBudgetAndResultBinding() async throws {
        let origin = try IntegrationTests.fixture()
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        defer { try? FileManager.default.removeItem(at: root) }
        let app = AppStore(directory: root, keychain: Keychain(service: Identifier.make()))
        try app.guestVault.prepare()
        let session = try await IntegrationTests.signIn(app.api)
        for enterprise in [false, true] {
            for responses in [false, true] {
                var chat = Conversation(title: "local", id: Identifier.make(), cloud: enterprise)
                chat.lines.append(ChatLine(body: VisibleMessage(.user, responses ? "phone-probe-budget" : "phone-probe-rounds")))
                let target = ChatTarget(base: enterprise ? Server.api(origin) : origin.appending(path: "v1"),
                    token: enterprise ? session.access : "", model: ModelChoice(id: responses ? "soyoung:2" : "soyoung:1", label: "Probe", responses: responses))
                let phone = PhoneSession { true }
                let service = ChatService()
                let normal = try service.payload(chat, target: target, vault: app.guestVault)
                XCTAssertFalse(String(decoding: normal, as: UTF8.self).contains(PhoneSession.name))
                let result = try await service.reply(to: chat, target: target, vault: app.guestVault, phone: phone,
                                                     onProgress: { _ in }, onText: { _ in })
                XCTAssertEqual(result.text, responses ? "phone-ok-10" : "phone-ok-7")
                XCTAssertEqual(phone.used, responses ? 10 : 7)
                do {
                    _ = try await service.reply(to: chat, target: target, vault: app.guestVault, phone: phone,
                                                onProgress: { _ in }, onText: { _ in })
                    XCTFail("Do not restart a dispatched turn on transport retry")
                } catch HiError.interrupted {}
            }
        }
    }

    func testOnlyExplicitLocalSendGetsTools() async throws {
        let root = URL.temporaryDirectory.appending(path: Identifier.make())
        defer { try? FileManager.default.removeItem(at: root) }
        let app = AppStore(directory: root, keychain: Keychain(service: Identifier.make()))
        try app.guestVault.prepare()
        app.communicationActive = true
        app.personal = PersonalModel(base: try IntegrationTests.fixture().appending(path: "v1"), name: "test-model", key: "", vision: false)
        app.draft.text = "phone-probe-rounds"
        app.send(phoneTools: true)
        XCTAssertNotNil(app.phoneSession)
        await app.replyTask?.value
        XCTAssertNil(app.phoneSession)
        XCTAssertEqual(app.current?.lines.last?.body.text, "phone-ok-7")
        let external = try await app.answerExternal(title: "Remote", text: "phone-external-probe", threadID: nil,
                                                    trustedOwner: true, allowTools: true)
        XCTAssertEqual(external.text, "external-tools-isolated")
        XCTAssertNil(app.phoneSession)
        app.draft.text = "plain"
        app.send(learn: false)
        XCTAssertNil(app.phoneSession)
        await app.replyTask?.value
        XCTAssertNil(app.lastReplyError)
    }

    func testUntrustedRequests() throws {
        for malformed in [#"{"action":"tap"}"#, #"{"action":"handoff","text":"Enter code"}"#,
                          #"{"action":"share","text":"\u202ehidden"}"#, #"{"action":"share","text":" "}"#,
                          #"{"action":"navigate","text":"shop","url":"https://example.org"}"#,
                          #"{"action":"calendar","text":"x","start":"2026-12-22T10:00:00Z","end":"2026-12-22T09:00:00Z"}"#] {
            XCTAssertThrowsError(try PhoneAction.parse(malformed))
        }
        XCTAssertEqual(try PhoneAction.parse(#"{"action":"navigate","text":"北京站"}"#), .navigate("北京站"))
        XCTAssertNoThrow(try PhoneAction.parse(#"{"action":"calendar","text":"meeting","start":"2026-12-22T10:00:00Z","end":"2026-12-22T11:00:00Z"}"#))
    }

    private func waitForProposal(_ session: PhoneSession) async throws -> UUID {
        for _ in 0..<100 {
            if let proposal = session.pending { return proposal.id }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw HiError.interrupted
    }

    func testHandoffAndNoRepeat() async throws {
        let session = PhoneSession { true }
        let call = Task { try await session.call(id: "one", arguments: #"{"action":"handoff"}"#) }
        let id = try await waitForProposal(session)
        XCTAssertFalse(session.authorize(UUID()))
        XCTAssertTrue(session.authorize(id))
        XCTAssertFalse(session.authorize(id))
        session.resolve(id, .resumed)
        let result = try await call.value
        XCTAssertFalse(result.isError)
        let retry = try await session.call(id: "two", arguments: #"{"action":"handoff"}"#)
        XCTAssertTrue(retry.isError)
        XCTAssertNil(session.pending)
    }

    func testCancelledWhileWaiting() async throws {
        let session = PhoneSession { true }
        let call = Task { try await session.call(id: "a", arguments: #"{"action":"share","text":"hello"}"#) }
        let id = try await waitForProposal(session)
        call.cancel()
        do { _ = try await call.value; XCTFail() } catch is CancellationError {}
        XCTAssertNil(session.pending)
        XCTAssertFalse(session.authorize(id))
    }

    func testRevokedBeforeConfirmation() async throws {
        let app = AppStore(directory: URL.temporaryDirectory.appending(path: Identifier.make()), keychain: Keychain(service: Identifier.make()))
        app.communicationActive = true
        let session = PhoneSession { app.communicationActive }
        let call = Task { try await session.call(id: "one", arguments: #"{"action":"navigate","text":"北京站"}"#) }
        let id = try await waitForProposal(session)
        app.communicationActive = false
        XCTAssertFalse(session.authorize(id))
        session.resolve(id, .opened)
        do { _ = try await call.value; XCTFail() } catch HiError.interrupted {}
        XCTAssertNil(session.pending)
    }

    func testUnavailableAndCancelledSystemEditorsNeverRetry() async throws {
        for (json, outcome) in [
            (#"{"action":"share","text":"sample"}"#, PhoneSession.Outcome.declined),
            (#"{"action":"navigate","text":"offline"}"#, .unavailable),
            (#"{"action":"calendar","text":"test","start":"2026-12-22T10:00:00Z","end":"2026-12-22T11:00:00Z"}"#, .declined)
        ] {
            let session = PhoneSession { true }
            let call = Task { try await session.call(id: "one", arguments: json) }
            let id = try await waitForProposal(session)
            XCTAssertTrue(session.authorize(id))
            session.resolve(id, outcome)
            session.resolve(id, .saved)
            let result = try await call.value
            XCTAssertTrue(result.isError)
            XCTAssertEqual(result.text, outcome.rawValue)
            XCTAssertTrue(session.stopped)
            XCTAssertNil(session.pending)
        }
    }

    func testDeadlineIncludesWaitingAndDoesNotRenew() async throws {
        let start = ContinuousClock.now
        var instant = start
        let session = PhoneSession(now: { instant }, current: { true })
        instant = start.advanced(by: .seconds(1799))
        _ = try await session.call(id: "read", arguments: #"{"action":"capabilities"}"#)
        let call = Task { try await session.call(id: "one", arguments: #"{"action":"handoff"}"#) }
        let id = try await waitForProposal(session)
        instant = start.advanced(by: .seconds(1800))
        XCTAssertFalse(session.authorize(id))
        XCTAssertNil(session.pending)
        do { _ = try await call.value; XCTFail() } catch HiError.interrupted {}
        XCTAssertTrue(session.stopped)
    }

    func testOldApprovalDoesNotCrossSessionsOrResumeAfterStop() async throws {
        let first = PhoneSession { true }
        let second = PhoneSession { true }
        let action = #"{"action":"share","text":"only a draft"}"#
        let oldCall = Task { try await first.call(id: "a", arguments: action) }
        let newCall = Task { try await second.call(id: "a", arguments: action) }
        let oldID = try await waitForProposal(first)
        let newID = try await waitForProposal(second)
        XCTAssertFalse(second.authorize(oldID))
        first.stop()
        XCTAssertFalse(first.authorize(oldID))
        XCTAssertTrue(second.authorize(newID))
        second.stop()
        second.resolve(newID, .shared)
        let before = try await oldCall.value
        let after = try await newCall.value
        XCTAssertEqual(before.text, PhoneSession.Outcome.declined.rawValue)
        XCTAssertEqual(after.text, PhoneSession.Outcome.unavailable.rawValue)
    }

    func testLocalOCR() async throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 550, height: 130)).image { ctx in
            UIColor.white.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 550, height: 130))
            ("WanDot 731" as NSString).draw(at: CGPoint(x: 20, y: 20), withAttributes: [.font: UIFont.systemFont(ofSize: 62), .foregroundColor: UIColor.black])
        }
        let text = try await LocalPhotoText.recognize(XCTUnwrap(image.pngData()))
        XCTAssertTrue(text.contains("731"))
    }
}
