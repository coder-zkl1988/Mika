import Foundation
import Network
import Darwin

/// Observe only interface state. Never record IP addresses or contact other LAN hosts.
enum LocalRoute {
    static func interfaces() -> (developerVPN: Bool, wifi: String) {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return (false, "unknown") }
        defer { freeifaddrs(list) }
        var entry = list
        var developer = false
        var wifi = false
        while let node = entry {
            defer { entry = node.pointee.ifa_next }
            guard let address = node.pointee.ifa_addr,
                  Int32(node.pointee.ifa_flags) & IFF_UP != 0 else { continue }
            let name = String(cString: node.pointee.ifa_name)
            let family = Int32(address.pointee.sa_family)
            if name == "en0", family == AF_INET || family == AF_INET6 { wifi = true }
            guard family == AF_INET, name.hasPrefix("utun") else { continue }
            let ip = address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr.bigEndian }
            if Trial.localTunnel(name: name, ipv4: ip) { developer = true }
        }
        return (developer, wifi ? "address-present" : "no-address")
    }

    @MainActor static func reachable(vpn: Bool) async -> Bool {
        if vpn && !interfaces().developerVPN { return false }
        let connection = NWConnection(host: NWEndpoint.Host(vpn ? Trial.developerPeer : "127.0.0.1"), port: 49152, using: .tcp)
        connection.start(queue: .main)
        defer { connection.cancel() }
        for _ in 0..<20 {
            switch connection.state {
            case .ready: return true
            case .cancelled, .failed: return false
            default: break
            }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
        }
        return false
    }
}
