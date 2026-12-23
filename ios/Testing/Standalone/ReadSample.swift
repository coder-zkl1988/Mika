import Foundation
import UIKit

/// One user-initiated read in an isolated development app. Never issue input, mount an image,
/// persist a pairing record, or retain the user's screen or the app catalogue.
@MainActor final class ReadSample {
    enum Failure: Error { case file, routeChanged, cancelled, missingFixtures, wrongScreen }
    let usesDeveloperRoute: Bool
    private var valid = true
    private let deadline = ContinuousClock.now.advanced(by: .seconds(90))
    private lazy var probe = CoreDeviceProbe { [weak self] in
        guard let self else { return false }
        return self.valid && .now < self.deadline && UIApplication.shared.isProtectedDataAvailable &&
            UIDevice.current.batteryState == .unplugged
    }

    init(usesDeveloperRoute: Bool) { self.usesDeveloperRoute = usesDeveloperRoute }

    static func withPairing(_ source: PairSource, use: (inout Data) throws -> Void) throws {
        guard UIApplication.shared.applicationState == .active else { throw Failure.cancelled }
        switch source {
        case .local: try PairSession.shared.withRecord(use)
        case let .file(selected):
            guard selected.isFileURL, selected.startAccessingSecurityScopedResource() else { throw Failure.file }
            defer { selected.stopAccessingSecurityScopedResource() }
            let info = try selected.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey, .isUbiquitousItemKey])
            guard info.isRegularFile == true, info.isSymbolicLink != true, info.isUbiquitousItem != true,
                  let length = info.fileSize, (1...65536).contains(length) else { throw Failure.file }
            let file = try FileHandle(forReadingFrom: selected)
            defer { try? file.close() }
            guard var bytes = try file.read(upToCount: 65537) else { throw Failure.file }
            defer { bytes.resetBytes(in: bytes.startIndex..<bytes.endIndex) }
            guard bytes.count == length else { throw Failure.file }
            try use(&bytes)
        }
    }

    func connect(selected: PairSource) async throws {
        try Self.withPairing(selected) { bytes in
            if usesDeveloperRoute && !LocalRoute.interfaces().developerVPN { throw Failure.routeChanged }
            try probe.start(pairing: &bytes, host: usesDeveloperRoute ? Trial.developerPeer : "127.0.0.1", port: PairSession.shared.portForTrial(vpn: usesDeveloperRoute))
        }
        guard try await probe.hasInstalledApps([Trial.hostID, Trial.boardID]) else { throw Failure.missingFixtures }
    }

    func diagnose(_ error: Error) -> DeveloperIssue {
        if let code = probe.failureCode { return DeveloperIssue(code: code) }
        switch error {
        case Failure.routeChanged: return .tunnel
        case Failure.file, is CocoaError: return .record
        case CoreDeviceProbe.Failure.rejected(1): return .pairing
        case CoreDeviceProbe.Failure.unavailable: return .service
        case Failure.missingFixtures: return .runner
        default: return .unknown
        }
    }

    func readBoard() async throws -> Int {
        guard valid, UIApplication.shared.applicationState == .background else { throw Failure.cancelled }
        let frame = try await probe.screenshot()
        guard valid, UIApplication.shared.applicationState == .background, frame.orientation == 1 else {
            throw Failure.wrongScreen
        }
        let image = frame.image
        // Only retain a six-digit result and only when the fixture label is present.
        let marker = try await Task.detached(priority: .userInitiated) { () -> Int in
            try BoardMarker.read(image)
        }.value
        try Task.checkCancellation()
        guard valid, UIApplication.shared.applicationState == .background else { throw Failure.cancelled }
        return marker
    }

    func stop() async throws {
        valid = false
        try await probe.stop()
    }
}
