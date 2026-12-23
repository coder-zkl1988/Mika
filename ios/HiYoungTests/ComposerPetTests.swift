import XCTest
@testable import WanDot

@MainActor
final class ComposerPetTests: XCTestCase {
    func testKeepsThePetOnTheRoundedInputEvenAfterResizing() {
        XCTAssertEqual(ComposerPet.center(width: 320, position: 0.25), 80)
        XCTAssertEqual(ComposerPet.center(width: 320, position: 0.25, drag: -200), 31)
        XCTAssertEqual(ComposerPet.center(width: 280, position: 0.25, drag: 500), 249)
        XCTAssertEqual(ComposerPet.center(width: 46, position: 0.25), 23)
    }

    func testLiveReplyAndOutcomeSelectDifferentExpressions() {
        var progress = ReplyProgress(questionID: "request")
        func job(_ running: Bool, hasReply: Bool = false, failed: Bool = false) -> ComposerJob {
            .reply(running: running, progress: progress, streaming: false, hasReply: hasReply, failed: failed)
        }
        progress.record(.start(.model))
        XCTAssertEqual(job(true), .thinking)
        XCTAssertEqual(ComposerJob.reply(running: true, progress: progress, streaming: true,
                                           hasReply: false, failed: false), .writing)
        progress.record(.finish(.done))
        progress.record(.start(.tool("read_file")))
        XCTAssertEqual(job(true), .acting)
        progress.record(.finish(.stopped))
        XCTAssertNil(job(false, failed: true).reaction(after: .acting))
        progress = ReplyProgress()
        XCTAssertEqual(job(false, failed: true).reaction(after: .thinking), .oops)
        XCTAssertEqual(job(false, hasReply: true).reaction(after: .writing), .success)
        XCTAssertNil(job(false, hasReply: true).reaction(after: .idle))
        XCTAssertEqual(ComposerJob.thinking.mood(listening: true, preparing: false, typing: false), .listening)
        XCTAssertEqual(ComposerJob.idle.mood(listening: false, preparing: false, typing: true), .typing)
    }

    func testIdleAndInteractiveGestures() {
        XCTAssertEqual(ComposerPetPose(mood: .idle, time: 5).eyes, .wink)
        XCTAssertEqual(ComposerPetPose(mood: .idle, time: 9).detail, .sprout)
        XCTAssertEqual(ComposerPetPose(mood: .idle, time: 30).eyes, .sleep)
        XCTAssertEqual(ComposerPetPose(mood: .waiting, time: 9).detail, .question)
        XCTAssertEqual(ComposerPetPose(mood: .affection, time: 0.4).detail, .heart)
        XCTAssertEqual(ComposerPetPose(mood: .success, time: 0.4).detail, .stars)
        for mood in PetMood.allCases {
            XCTAssertEqual(ComposerPetPose(mood: mood, time: 0.2, reduced: true),
                           ComposerPetPose(mood: mood, time: 9, reduced: true))
            for frame in 0...840 {
                let pose = ComposerPetPose(mood: mood, time: Double(frame) / 20)
                XCTAssertLessThanOrEqual(pose.lift + 30 * (1 - pose.pressure), 40)
            }
        }
    }
}
