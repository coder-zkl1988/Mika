#if MIKA_PHONE_CORE && os(iOS) && !targetEnvironment(simulator)
import CryptoKit
import XCTest

// These tests call the linked Rust code. None reads the user's apps, clipboard or screen.
@MainActor final class CoreDeviceProbeTests: XCTestCase {
    func testLinkedVersionAndNotices() throws {
        let dir = try XCTUnwrap(Bundle(for: Self.self).resourceURL).appending(path: "PhoneCoreNotices")
        let source = try JSONSerialization.jsonObject(with: Data(contentsOf: dir.appending(path: "SOURCE.json")))
        let commit = try XCTUnwrap((source as? [String: Any])?["commit"] as? String)
        XCTAssertEqual(CoreDeviceProbe.identity, "dsh-phone-core:1;idevice=" + commit)
        for name in ["AGPL-3.0.txt", "NOTICES.txt", "LICENSE.idevice.txt", "manifest.json", "THIRD_PARTY_CRATES.json"] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appending(path: name).path))
        }
    }

    func testInvalidPairingIsRejectedAndCleared() throws {
        let probe = CoreDeviceProbe { true }
        var bytes = Data("invalid".utf8)
        XCTAssertThrowsError(try probe.start(pairing: &bytes, host: "127.0.0.1", port: 1)) {
            XCTAssertEqual($0 as? CoreDeviceProbe.Failure, .rejected(1))
        }
        XCTAssertTrue(bytes.allSatisfy { $0 == 0 })
        XCTAssertNil(CoreDeviceProbe.active)
    }

    func testRequestRequiresLiveOwner() throws {
        for name in ["apps", "screenshot"] {
            let request = try JSONEncoder().encode(["op": name])
            let result = request.withUnsafeBytes { raw in
                dsh_phone_core_request(0, 1, raw.bindMemory(to: UInt8.self).baseAddress, raw.count) { _, _, _, _, _, _ in
                    XCTFail("A rejected request must not receive a callback")
                }
            }
            XCTAssertEqual(result, 3)
        }
        dsh_phone_core_cancel(0, 1)
        dsh_phone_core_stop(0)
    }

    func testNativeWorkerStopsAndReleasesOwnership() async throws {
        // Generate a disposable, unpaired record in memory. Port 1 is not a pairing service.
        for _ in 0..<2 {
            let key = Curve25519.Signing.PrivateKey()
            var bytes = try PropertyListSerialization.data(fromPropertyList: [
                "public_key": key.publicKey.rawRepresentation, "private_key": key.rawRepresentation,
                "identifier": UUID().uuidString
            ] as [String: Any], format: .binary, options: 0)
            let probe = CoreDeviceProbe { true }
            try probe.start(pairing: &bytes, host: "127.0.0.1", port: 1)
            XCTAssertTrue(bytes.allSatisfy { $0 == 0 })
            XCTAssertTrue(CoreDeviceProbe.active === probe)
            try await probe.stop()
            XCTAssertNil(CoreDeviceProbe.active)
        }
    }
}
#endif
