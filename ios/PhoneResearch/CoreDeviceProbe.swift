#if MIKA_PHONE_CORE && os(iOS) && !targetEnvironment(simulator)
import Foundation
import ImageIO

// Native strings and byte buffers are borrowed only during the C callback.
private func decoded<T: Decodable>(_ type: T.Type, _ pointer: UnsafePointer<CChar>?) -> T? {
    guard let pointer else { return nil }
    let size = strnlen(pointer, 8193)
    guard size <= 8192 else { return nil }
    return try? JSONDecoder().decode(type, from: Data(bytes: pointer, count: size))
}

private struct NativeEvent: Decodable, Sendable {
    let code: String?
    let vpnReachable: Bool?
    let pairingVerified: Bool?
    let lockdownReady: Bool?
    let ddiMounted: Bool?
    let capabilities: [String: Bool]?
    let cleanupConfirmed: Bool?
}

private struct NativeResult: Decodable, Sendable {
    let kind: String
    let outcome: String
    let cleanupConfirmed: Bool
    let mayHaveActed: Bool
    let contentType: String
    let nativeFrameId: UUID?
    let width: Int?
    let height: Int?
    let interfaceOrientation: Int?
}

private func didChange(_ handle: UInt64, _ id: UnsafePointer<CChar>?, _ kind: Int32, _ info: UnsafePointer<CChar>?) {
    guard let id, strnlen(id, 37) == 36, let run = UUID(uuidString: String(cString: id)) else { return }
    let event = decoded(NativeEvent.self, info)
    Task { @MainActor in
        guard let owner = CoreDeviceProbe.active, owner.run == run, owner.handle == handle else { return }
        owner.receive(kind, event)
    }
}

private func didRead(_ handle: UInt64, _ request: UInt64, _ status: Int32, _ info: UnsafePointer<CChar>?,
                     _ bytes: UnsafePointer<UInt8>?, _ count: Int) {
    let header = decoded(NativeResult.self, info)
    let limit = header?.kind == "apps" ? 1_048_576 : 16_777_216
    let data = status == 0 && (1...limit).contains(count) ? bytes.map { Data(bytes: $0, count: count) } : nil
    Task { @MainActor in
        guard let owner = CoreDeviceProbe.active, owner.handle == handle, owner.request == request else { return }
        owner.receive(header, data)
    }
}

/// Read-only integration for the isolated research target. No credentials are loaded implicitly.
@MainActor final class CoreDeviceProbe {
    enum Failure: Error, Equatable {
        case unavailable, busy, rejected(Int32), timeout, closed, invalidReply, cleanupUnconfirmed
    }
    struct Observation {
        let frameID: UUID
        let orientation: Int
        let image: CGImage
    }
    private enum Operation: String { case apps, screenshot }
    private struct AppList: Decodable {
        struct App: Decodable { let id: String }
        let apps: [App]
    }

    // The native library has one owner. A terminal callback is required before another start.
    private(set) static var active: CoreDeviceProbe?
    fileprivate let run = UUID()
    fileprivate private(set) var handle: UInt64 = 0
    fileprivate private(set) var request: UInt64?
    private var sequence: UInt64 = 0
    private(set) var failureCode: String?
    private(set) var tunnelReached = false
    private(set) var pairingVerified = false
    private(set) var lockdownReady = false
    private(set) var ddiMounted = false
    private var closed = false
    private var stopping = false
    private var failed = false
    private var response: (NativeResult, Data)?
    // The reference probes for the *presence* of a media mask. Even a zero mask can
    // report touch=true. Never export those optimistic input flags as permission.
    private var capabilities: [String: Bool]?
    private let authorized: @MainActor () -> Bool

    init(authorized: @escaping @MainActor () -> Bool) { self.authorized = authorized }

    static var identity: String? { dsh_phone_core_build_identity().map { String(cString: $0) } }

    // Ownership of the supplied buffer is consumed even on validation failure.
    func start(pairing: inout Data, host: String, port: UInt16) throws {
        defer { pairing.resetBytes(in: pairing.startIndex..<pairing.endIndex) }
        try Task.checkCancellation()
        guard Self.active == nil else { throw Failure.busy }
        guard handle == 0, !stopping, authorized(), port != 0,
              host == "127.0.0.1" || host == "10.7.0.1" else { throw Failure.unavailable }
        let config = try JSONSerialization.data(withJSONObject: ["runId": run.uuidString.lowercased(),
            "host": host, "port": Int(port), "allowDDIMount": false] as [String: Any])
        Self.active = self
        let code = config.withUnsafeBytes { meta in
            pairing.withUnsafeBytes { bytes in
                dsh_phone_core_start_bytes(meta.bindMemory(to: UInt8.self).baseAddress, meta.count,
                                           bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count, didChange, &handle)
            }
        }
        guard code == 0 else {
            Self.active = nil
            throw Failure.rejected(code)
        }
    }

    fileprivate func receive(_ kind: Int32, _ event: NativeEvent?) {
        switch kind {
        case 0, 5:
            tunnelReached = tunnelReached || event?.vpnReachable == true
            pairingVerified = pairingVerified || event?.pairingVerified == true
            lockdownReady = lockdownReady || event?.lockdownReady == true
            ddiMounted = ddiMounted || event?.ddiMounted == true
        case 1 where !stopping:
            guard let caps = event?.capabilities, caps["servicesReady"] == true else { failed = true; return }
            capabilities = caps.filter { $0.key == "apps" || $0.key == "screenshot" }
        case 1: break
        case 2, 3, 4:
            if let code = event?.code, code.utf8.count <= 64, code.hasPrefix("ERR_PHONE_"),
               code.utf8.allSatisfy({ $0 == 95 || (65...90).contains($0) }) { failureCode = code }
            closed = true
            capabilities = nil
            response = nil
            if kind != 4, event?.cleanupConfirmed == true { Self.active = nil }
        default: failed = true
        }
    }

    fileprivate func receive(_ header: NativeResult?, _ bytes: Data?) {
        guard !stopping, let header, let bytes, header.outcome == "read", !header.mayHaveActed,
              header.cleanupConfirmed else { failed = true; return }
        response = (header, bytes)
    }

    private func wait(seconds: Int, until done: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        while true {
            try Task.checkCancellation()
            guard !closed, !stopping, Self.active === self, authorized() else { throw Failure.closed }
            guard !failed else { throw Failure.invalidReply }
            guard ContinuousClock.now < deadline else { throw Failure.timeout }
            if done() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func read(_ operation: Operation) async throws -> (NativeResult, Data) {
        guard request == nil else { throw Failure.busy }
        try await wait(seconds: 150) { capabilities != nil }
        // The actor can be re-entered by a second reader during the readiness wait.
        guard request == nil else { throw Failure.busy }
        guard capabilities?[operation.rawValue] == true else { throw Failure.unavailable }
        sequence += 1
        request = sequence
        defer { request = nil; response = nil }
        let body = try JSONEncoder().encode(["op": operation.rawValue])
        let code = body.withUnsafeBytes {
            dsh_phone_core_request(handle, sequence, $0.bindMemory(to: UInt8.self).baseAddress, $0.count, didRead)
        }
        guard code == 0 else { throw Failure.rejected(code) }
        do {
            try await wait(seconds: 35) { response != nil }
        } catch {
            dsh_phone_core_cancel(handle, sequence)
            throw error
        }
        guard let response, response.0.kind == operation.rawValue else { throw Failure.invalidReply }
        return response
    }

    func hasQAApp() async throws -> Bool {
        try await hasInstalledApps(["com.hiyoung.harness.ios.phoneqa"])
    }

    func hasInstalledApps(_ expected: Set<String>) async throws -> Bool {
        guard !expected.isEmpty else { return false }
        let (info, bytes) = try await read(.apps)
        guard info.contentType == "application/json", let list = try? JSONDecoder().decode(AppList.self, from: bytes)
        else { throw Failure.invalidReply }
        return expected.isSubset(of: Set(list.apps.map { $0.id }))
    }

    func screenshot() async throws -> Observation {
        let (info, bytes) = try await read(.screenshot)
        guard let id = info.nativeFrameId, let orientation = info.interfaceOrientation,
              info.contentType == "image/png", let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              CGImageSourceGetType(source) as String? == "public.png",
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              image.width == info.width, image.height == info.height else { throw Failure.invalidReply }
        return Observation(frameID: id, orientation: orientation, image: image)
    }

    func stop() async throws {
        if Self.active !== self { return }
        if !stopping {
            stopping = true
            if let request { dsh_phone_core_cancel(handle, request) }
            dsh_phone_core_stop(handle)
        }
        // Cleanup must keep waiting even when the caller was cancelled.
        try await Task { @MainActor in
            let deadline = ContinuousClock.now.advanced(by: .seconds(45))
            while Self.active === self {
                guard !closed, ContinuousClock.now < deadline else { throw Failure.cleanupUnconfirmed }
                try await Task.sleep(for: .milliseconds(20))
            }
        }.value
    }
}
#endif
