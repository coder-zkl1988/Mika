import Foundation
import Darwin

/// No Bonjour publication or network calls. Test the same address checks used by the device delegate.
@main enum DiscoveryTests {
    @MainActor static func main() throws {
        func ipv4(_ number: UInt32) -> Data {
            var a = sockaddr_in()
            a.sin_family = sa_family_t(AF_INET)
            a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            a.sin_addr.s_addr = number.bigEndian
            return withUnsafeBytes(of: &a) { Data($0) }
        }
        let mine: Set<Data> = [Data([192,0,2,42])]
        let own = ipv4(0xc000022a)
        let other = ipv4(0xc000022b)
        let resolver = PairDiscovery()
        let initial = try resolver.selection()
        precondition(initial == .init(port: 49152, source: "default"))
        for bad in [0, -1, 65536] { resolver.consider(port: bad, addresses: [own], local: mine) }
        resolver.consider(port: 55210, addresses: [other], local: mine)
        var short = own
        short[0] = 4
        var long = own
        long[0] = 252
        resolver.consider(port: 55211, addresses: [short, long, own.dropLast(), Data(), Data(count: 900)], local: mine)
        let ignored = try resolver.selection()
        precondition(ignored == initial)
        resolver.consider(port: 54789, addresses: [other, own], local: mine)
        resolver.consider(port: 54789, addresses: [own], local: mine)
        let found = try resolver.selection()
        precondition(found == .init(port: 54789, source: "bonjour"))
        resolver.consider(port: 55331, addresses: [own], local: mine)
        do { _ = try resolver.selection(); fatalError("Multiple local ports must stop discovery") }
        catch PairDiscovery.Failure.ambiguous { }
        let v6 = PairDiscovery()
        var address = sockaddr_in6()
        address.sin6_family = sa_family_t(AF_INET6)
        address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
        address.sin6_addr = in6addr_loopback
        let addr6 = withUnsafeBytes(of: &address) { Data($0) }
        v6.consider(port: 49152, addresses: [addr6], local: [Data(repeating: 0, count: 15) + Data([1])])
        let matched = try v6.selection()
        precondition(matched == .init(port: 49152, source: "bonjour"))
        let denied = PairDiscovery()
        denied.netServiceBrowser(NetServiceBrowser(), didNotSearch: [:])
        let failed = try denied.selection()
        precondition(failed == .init(port: 49152, source: "discovery-failed"))
        print("PASS: Bonjour local IPv4/IPv6, alternate port, default, duplicates, conflicts, malformed and nonlocal addresses")
    }
}
