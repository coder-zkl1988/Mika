import XCTest

@testable import WanDot

final class DeviceLinkTests: XCTestCase {
    private let pin = String(repeating: "a", count: 64)
    private let ticket = String(repeating: "b", count: 64)
    func testPrivateEndpointAndFingerprint() {
        for host in ["192.168.1.20", "10.0.0.2", "172.16.1.1"] {
            XCTAssertNotNil(LocalDesktop(host + ":4455#" + pin))
        }
        for host in ["1.2.3.4", "127.0.0.1", "172.32.0.1", "192.168.0.256", "192.168.01.1", "server.local"] {
            XCTAssertNil(LocalDesktop(host + ":4455#" + pin))
        }
        XCTAssertNil(LocalDesktop("192.168.1.2:443#short"))
    }
    @MainActor func testBothApprovalsAndTicketRequiredForRelay() {
        let link = DeviceLink()
        let offer: ChannelJSON = ["type": "offer", "ticket": ticket, "pin": pin, "name": "Test"]
        XCTAssertEqual(link.handle(offer, target: nil)["type"] as? String, "waiting")
        let check: ChannelJSON = ["type": "check", "ticket": ticket, "approved": true]
        _ = link.handle(check, target: nil)
        XCTAssertFalse(link.connected)
        link.approve()
        _ = link.handle(["type": "connected", "ticket": ticket], target: nil)
        XCTAssertFalse(link.connected)
        _ = link.handle(check, target: nil)
        XCTAssertTrue(link.connected)
        XCTAssertFalse(link.direct)
        link.startSharing()
        XCTAssertFalse(link.sharingPending)
        let message: ChannelJSON = ["type": "message", "text": "test", "id": "1", "ticket": ticket]
        _ = link.handle(message, target: nil)
        _ = link.handle(message, target: nil)
        XCTAssertEqual(link.lines.count, 1)
        _ = link.handle(["type": "disconnect", "ticket": "other"], target: nil)
        XCTAssertTrue(link.connected)
        _ = link.handle(["type": "disconnect", "ticket": ticket], target: nil)
        XCTAssertTrue(link.lines.isEmpty)
        XCTAssertFalse(link.paired)
    }
}
