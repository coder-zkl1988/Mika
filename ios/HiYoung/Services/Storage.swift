import Foundation
import CryptoKit
import Security

struct Keychain {
    private let service: String

    init(service: String = (Bundle.main.bundleIdentifier ?? "com.hiyoung.harness.ios") + ".login") {
        self.service = service
    }

    private func query(_ key: String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrAccount as String:key,
         kSecAttrService as String:service, kSecAttrSynchronizable as String:false]
    }

    func read<T: Decodable>(_ type: T.Type, key: String) throws -> T? {
        var params = query(key)
        params[kSecReturnData as String] = true
        params[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(params as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw HiError.keychain }
        return try JSONDecoder().decode(T.self, from: data)
    }

    func write<T: Encodable>(_ value: T, key: String) throws {
        let item = query(key)
        let fields: [String:Any] = [
            kSecValueData as String:try JSONEncoder().encode(value),
            kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(item as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            let new = item.merging(fields) { _, rhs in rhs }
            guard SecItemAdd(new as CFDictionary, nil) == errSecSuccess else { throw HiError.keychain }
        } else if status != errSecSuccess { throw HiError.keychain }
    }

    func remove(_ key: String) throws {
        let status = SecItemDelete(query(key) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw HiError.keychain }
    }
}

/// The private profile and each enterprise identity have distinct storage roots.
struct Vault: Sendable {
    let root: URL
    // Preserve the existing on-device library across display-name changes.
    init(root: URL = URL.applicationSupportDirectory.appending(path: "HiYoung"), owner: String? = nil) {
        self.root = root.appending(path: owner.map { "account-" + $0.fingerprint } ?? "private")
    }
    var index: URL { root.appending(path: "library.json") }

    func prepare() throws {
        var folder = root
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                 attributes: [.protectionKey: FileProtectionType.complete])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    func load() throws -> Library {
        if !FileManager.default.fileExists(atPath: index.path) { return Library() }
        let library = try JSONDecoder().decode(Library.self, from: Data(contentsOf: index))
        var local = Set<String>(), remote = Set<String>()
        for thread in library.threads {
            guard thread.id.isHex(32), local.insert(thread.id).inserted else { throw HiError.invalidResponse }
            if let ref = thread.remoteID {
                guard ref.isHex(32), remote.insert(ref).inserted else { throw HiError.invalidResponse }
            }
            for file in thread.files { try file.validate() }
        }
        return library
    }

    func save(_ library: Library) throws {
        try prepare()
        try JSONEncoder().encode(library).write(to: index, options: [.atomic, .completeFileProtection])
    }

    private func directory(_ id: String) throws -> URL {
        guard id.isHex(32) else { throw HiError.corruptFile }
        return root.appending(path: "files").appending(path: id)
    }

    func file(_ file: Attachment, in id: String) throws -> URL {
        try file.validate()
        return try directory(id).appending(path: file.sha256)
    }

    func available(_ item: Attachment, in id: String) -> Bool {
        guard let url = try? file(item, in: id),
              let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        else { return false }
        return values.isRegularFile == true && Int64(values.fileSize ?? -1) == item.size
    }

    /// Copy in bounded chunks while hashing. A partial file is never visible as a completed download.
    private static func stream(_ source: URL, into dest: URL?, maximum: Int64) throws -> (Int64, String) {
        let reader = try FileHandle(forReadingFrom: source)
        defer { try? reader.close() }
        let writer = try dest.map { try FileHandle(forWritingTo: $0) }
        defer { try? writer?.close() }
        var size: Int64 = 0
        var digest = SHA256()
        while let data = try reader.read(upToCount: 512 * 1024), !data.isEmpty {
            try Task.checkCancellation()
            size += Int64(data.count)
            guard size <= maximum else {
                throw maximum == Attachment.maxSize ? HiError.fileTooLarge : HiError.corruptFile
            }
            digest.update(data: data)
            try writer?.write(contentsOf: data)
        }
        return (size, digest.finalize().map { String(format: "%02x", $0) }.joined())
    }

    func validFile(_ item: Attachment, in id: String) async throws -> URL {
        let url = try file(item, in: id)
        guard available(item, in: id) else { throw HiError.missingFile }
        let pair = try Self.stream(url, into: nil, maximum: item.size)
        guard pair == (item.size, item.sha256) else { throw HiError.corruptFile }
        return url
    }

    func store(_ source: URL, as name: String, in id: String, expected: Attachment? = nil) async throws -> Attachment {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        // A user can shrink an oversized file and choose the same URL again.
        var selected = source
        selected.removeAllCachedResourceValues()
        let fileInfo = try selected.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard fileInfo.isRegularFile == true else { throw HiError.corruptFile }
        if Int64(fileInfo.fileSize ?? 0) > Attachment.maxSize { throw HiError.fileTooLarge }
        try prepare()
        let folder = try directory(id)
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
        let part = folder.appending(path: Identifier.make() + ".part")
        guard fm.createFile(atPath: part.path, contents: nil, attributes: [.protectionKey: FileProtectionType.complete]) else {
            throw HiError.detail(L10n.text("无法保存附件，请检查剩余空间。", "無法儲存附件，請檢查剩餘空間。", "Could not save the attachment. Check available storage."))
        }
        defer { try? fm.removeItem(at: part) }
        let (size, hash) = try Self.stream(selected, into: part, maximum: expected?.size ?? Attachment.maxSize)
        let item = Attachment(name: name, size: size, sha256: hash)
        try item.validate()
        if let expected, expected != item { throw HiError.corruptFile }
        let final = try file(item, in: id)
        try Task.checkCancellation()
        if fm.fileExists(atPath: final.path) {
            _ = try fm.replaceItemAt(final, withItemAt: part)
        } else {
            try fm.moveItem(at: part, to: final)
        }
        return item
    }

    func eraseFiles(_ id: String) {
        guard let url = try? directory(id) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func remove(_ item: Attachment, in id: String) {
        guard let path = try? file(item, in: id) else { return }
        try? FileManager.default.removeItem(at: path)
    }

    func preview(_ item: Attachment, in id: String) async throws -> URL {
        let url = try await validFile(item, in: id)
        let directory = URL.temporaryDirectory.appending(path: "HiYoungPreview").appending(path: Identifier.make())
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: item.name)
        try FileManager.default.copyItem(at: url, to: file)
        return file
    }
}
