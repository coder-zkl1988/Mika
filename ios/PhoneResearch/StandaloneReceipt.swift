#if MIKA_PHONE_CORE
import Foundation
import Security

/// The research runner accepts no arbitrary actions, bundle identifiers, URLs or input strings.
/// Its only response is an encrypted completion receipt for a single, fresh QA run.
enum StandaloneReceipt {
    enum Failure: Error { case invalid }
    static let prefix = "DSH_PHONE_READY_V1:"
    static let host = "com.hiyoung.harness.ios.pc11start"
    static let board = "com.hiyoung.harness.ios.pc11board"
    static let runner = "com.hiyoung.harness.ios.research.xctrunner"
    static func label(_ id: UUID) -> String { "PC11 " + String(id.uuidString.prefix(8)) }

    private static func message(_ id: UUID) -> Data {
        Data("Mika-PC11-v1/\(id.uuidString)/board/tap1/scroll1/chinese-match/return".utf8)
    }

    struct Challenge {
        let id: UUID
        let publicKey: String
        private let key: SecKey

        init(id: UUID = UUID()) throws {
            let options: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                                          kSecAttrKeySizeInBits as String: 2048,
                                          kSecAttrIsPermanent as String: false]
            guard let key = SecKeyCreateRandomKey(options as CFDictionary, nil),
                  let pub = SecKeyCopyPublicKey(key),
                  let bytes = SecKeyCopyExternalRepresentation(pub, nil) as Data? else { throw Failure.invalid }
            self.id = id
            self.key = key
            publicKey = bytes.base64EncodedString()
        }

        func accepts(_ ticket: String) -> Bool {
            guard ticket.utf8.count == 344, let bytes = Data(base64Encoded: ticket), bytes.count == 256,
                  let result = SecKeyCreateDecryptedData(key, .rsaEncryptionOAEPSHA256, bytes as CFData, nil) as Data?
            else { return false }
            return result == message(id)
        }
    }

    static func make(id: UUID, publicKey: String) throws -> String {
        let options: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                                      kSecAttrKeyClass as String: kSecAttrKeyClassPublic,
                                      kSecAttrKeySizeInBits as String: 2048]
        guard publicKey.utf8.count <= 512, let bytes = Data(base64Encoded: publicKey),
              let key = SecKeyCreateWithData(bytes as CFData, options as CFDictionary, nil),
              SecKeyGetBlockSize(key) == 256,
              let result = SecKeyCreateEncryptedData(key, .rsaEncryptionOAEPSHA256, message(id) as CFData, nil) as Data?
        else { throw Failure.invalid }
        return result.base64EncodedString()
    }
}
#endif
