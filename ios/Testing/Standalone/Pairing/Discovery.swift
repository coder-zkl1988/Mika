import Foundation
import Darwin

/// Use a single public Bonjour service type. A LAN address is never a connection destination.
/// Accept a port only when the advertised address is assigned to this device.
@MainActor final class PairDiscovery: NSObject, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
    struct Result: Equatable {
        let port: UInt16
        let source: String
    }

    private let browser = NetServiceBrowser()
    private var pending = [NetService]()
    private var ports = Set<UInt16>()
    private var denied = false
    private var finished = false

    static func localPort() async throws -> Result {
        let scan = PairDiscovery()
        scan.browser.delegate = scan
        scan.browser.searchForServices(ofType: "_remotepairing._tcp.", inDomain: "local.")
        defer {
            scan.finished = true
            scan.browser.stop()
            scan.browser.delegate = nil
            for service in scan.pending { service.delegate = nil; service.stop() }
            scan.pending.removeAll()
        }
        // Keep the main run loop available to the iOS permission prompt and service resolver.
        for _ in 0..<30 {
            try await Task.sleep(for: .milliseconds(150))
            if scan.denied { break }
        }
        try Task.checkCancellation()
        return try scan.selection()
    }

    enum Failure: Error { case ambiguous }

    func selection() throws -> Result {
        if ports.count > 1 { throw Failure.ambiguous }
        if let port = ports.first { return Result(port: port, source: "bonjour") }
        return Result(port: 49152, source: denied ? "discovery-failed" : "default")
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) { denied = true }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        guard !finished, pending.count < 32 else { return }
        pending.append(service)
        service.delegate = self
        service.resolve(withTimeout: 3)
    }

    func netServiceDidResolveAddress(_ service: NetService) {
        consider(port: service.port, addresses: service.addresses ?? [], local: Self.interfaceAddresses())
    }

    func consider(port rawPort: Int, addresses: [Data], local: Set<Data>) {
        guard !finished, let port = UInt16(exactly: rawPort), port > 0 else { return }
        for bytes in addresses {
            guard bytes.count >= MemoryLayout<sockaddr>.size,
                  bytes.count <= MemoryLayout<sockaddr_storage>.size else { continue }
            var aligned = sockaddr_storage()
            _ = withUnsafeMutableBytes(of: &aligned) { bytes.copyBytes(to: $0) }
            let address = withUnsafePointer(to: &aligned) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socket -> Data? in
                    guard Int(socket.pointee.sa_len) <= bytes.count else { return nil }
                    return Self.address(socket)
                }
            }
            if let address, local.contains(address) { ports.insert(port); return }
        }
    }

    private static func address(_ socket: UnsafePointer<sockaddr>) -> Data? {
        let family = Int32(socket.pointee.sa_family)
        let length = Int(socket.pointee.sa_len)
        if family == AF_INET, length >= MemoryLayout<sockaddr_in>.size {
            var ip = socket.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            guard ip.s_addr != 0 else { return nil }
            return withUnsafeBytes(of: &ip) { Data($0) }
        }
        if family == AF_INET6, length >= MemoryLayout<sockaddr_in6>.size {
            var ip = socket.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
            return withUnsafeBytes(of: &ip) { $0.allSatisfy { $0 == 0 } ? nil : Data($0) }
        }
        return nil
    }

    private static func interfaceAddresses() -> Set<Data> {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var result = Set<Data>()
        var node = list
        while let entry = node {
            defer { node = entry.pointee.ifa_next }
            guard Int32(entry.pointee.ifa_flags) & IFF_UP != 0, let socket = entry.pointee.ifa_addr,
                  let value = address(socket) else { continue }
            result.insert(value)
        }
        return result
    }
}
