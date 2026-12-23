import Foundation
import Security

/// Apple Security provides the complete authenticated encryption operation. A new recipient is
/// created by the iPhone for one foreground exchange. No app key is exported or shipped with it.
enum PairEnvelope {
    enum Failure: Error { case invalid }
    static let algorithm = SecKeyAlgorithm.eciesEncryptionCofactorX963SHA256AESGCM
    static let sample = Data("Mika QA • transport check, no pairing material".utf8)

    struct Offer: Codable {
        let id: UUID
        let key: Data
        let created: Date
        let checkOnly: Bool
    }

    final class Receiver {
        private var secret: SecKey?
        let offer: Offer
        private let expires = ContinuousClock.now.advanced(by: .seconds(300))

        init(checkOnly: Bool, id: UUID = UUID()) throws {
            let options = [kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
                           kSecAttrKeySizeInBits as String: 256, kSecAttrIsPermanent as String: false] as [String: Any]
            guard let key = SecKeyCreateRandomKey(options as CFDictionary, nil),
                  let pub = SecKeyCopyPublicKey(key), let raw = SecKeyCopyExternalRepresentation(pub, nil) as Data?,
                  raw.count == 65, SecKeyIsAlgorithmSupported(key, .decrypt, algorithm) else { throw Failure.invalid }
            secret = key
            offer = Offer(id: id, key: raw, created: .now, checkOnly: checkOnly)
        }

        func open(_ box: Data) throws -> Data {
            defer { secret = nil }
            guard let secret, ContinuousClock.now < expires, (1...66048).contains(box.count),
                  let value = SecKeyCreateDecryptedData(secret, algorithm, box as CFData, nil) as Data?,
                  (1...65536).contains(value.count) else { throw Failure.invalid }
            return value
        }
    }

    static func seal(_ data: Data, to offer: Offer) throws -> Data {
        let attributes = [kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
                          kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
                          kSecAttrKeySizeInBits as String: 256] as [String: Any]
        guard (1...65536).contains(data.count), offer.key.count == 65,
              (-10...300).contains(Date().timeIntervalSince(offer.created)),
              let pub = SecKeyCreateWithData(offer.key as CFData, attributes as CFDictionary, nil),
              SecKeyIsAlgorithmSupported(pub, .encrypt, algorithm),
              let result = SecKeyCreateEncryptedData(pub, algorithm, data as CFData, nil) as Data? else {
            throw Failure.invalid
        }
        return result
    }
}
