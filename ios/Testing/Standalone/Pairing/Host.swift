import Foundation

/// macOS-only USB client. The Rust callback passes bytes directly to Security.framework in this
/// process. Even the calling Python process only handles the public offer and opaque ciphertext.
private var receiver: PairEnvelope.Offer?
private var destination: URL?

private func protect(_ bytes: UnsafePointer<UInt8>?, _ count: Int) -> Bool {
    guard let bytes, let receiver, let destination, !receiver.checkOnly, (1...65536).contains(count) else { return false }
    let borrowed = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: bytes), count: count, deallocator: .none)
    do {
        let encrypted = try PairEnvelope.seal(borrowed, to: receiver)
        try encrypted.write(to: destination, options: .withoutOverwriting)
        return true
    } catch { return false }
}

@main enum Host {
    static func main() {
        do { try run() } catch { exit(31) }
    }
    static func run() throws {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let mode = args.first else { exit(30) }
        if mode == "test" {
            let first = try PairEnvelope.Receiver(checkOnly: true)
            let box = try PairEnvelope.seal(PairEnvelope.sample, to: first.offer)
            let other = try PairEnvelope.Receiver(checkOnly: true)
            guard (try? other.open(box)) == nil, try first.open(box) == PairEnvelope.sample,
                  (try? first.open(box)) == nil else { exit(32) }
            let large = try PairEnvelope.Receiver(checkOnly: false)
            let sample = Data(repeating: 49, count: 65536)
            guard try large.open(PairEnvelope.seal(sample, to: large.offer)) == sample else { exit(33) }
            return
        }
        if mode == "transfer" || mode == "pair" {
            guard args.count == 3 else { exit(30) }
            let bytes = try Data(contentsOf: URL(fileURLWithPath: args[1]))
            guard bytes.count < 2048 else { exit(30) }
            let offer = try JSONDecoder().decode(PairEnvelope.Offer.self, from: bytes)
            guard offer.checkOnly == (mode == "transfer") else { exit(30) }
            let target = URL(fileURLWithPath: args[2])
            let test = try PairEnvelope.seal(PairEnvelope.sample, to: offer)
            if mode == "transfer" {
                try test.write(to: target, options: .withoutOverwriting)
                return
            }
            receiver = offer
            destination = target
        } else if mode != "probe" { exit(30) }
        guard let target = readLine(), (3...96).contains(target.utf8.count) else { exit(30) }
        let address = Array(target.utf8)
        let code = address.withUnsafeBufferPointer { mika_usb_pair($0.baseAddress, $0.count, mode == "pair", protect) }
        exit(code)
    }
}
