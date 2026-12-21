import Compression
import CryptoKit
import Foundation

// MARK: - Minimal Zero-Dependency ZIP (Store + CRC32)

enum ZipArchive {
    private static let localHeaderSig: UInt32 = 0x04034b50
    private static let centralHeaderSig: UInt32 = 0x02014b50
    private static let endOfCentralDirSig: UInt32 = 0x06054b50
    private static let maxEntries = 4096
    fileprivate static let maxUncompressedTotal = 256 * 1024 * 1024
    fileprivate static var tooLarge: HiError {
        .detail(L10n.text("备份解压后的总大小不能超过 256 MB。", "備份解壓縮後的總大小不能超過 256 MB。", "The uncompressed backup must not exceed 256 MB."))
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                let mask = UInt32(bitPattern: -Int32(crc & 1))
                crc = (crc >> 1) ^ (0xEDB8_8320 & mask)
            }
        }
        return ~crc
    }

    static func encode(_ entries: [String: Data]) throws -> Data {
        guard entries.count <= maxEntries else { throw HiError.limit }
        guard entries.values.reduce(0, { $0 + $1.count }) <= maxUncompressedTotal else { throw tooLarge }
        var out = Data()
        var central = Data()
        var count: UInt16 = 0
        for name in entries.keys.sorted() {
            guard isSafeEntryName(name), let content = entries[name] else { throw HiError.corruptFile }
            let nameData = Data(name.utf8)
            guard nameData.count <= Int(UInt16.max), content.count <= Int(UInt32.max) else { throw HiError.fileTooLarge }
            let offset = UInt32(out.count)
            let crc = crc32(content)
            let size = UInt32(content.count)
            let nameLen = UInt16(nameData.count)

            // Local file header
            out.appendLE(localHeaderSig)
            out.appendLE(UInt16(20)) // version needed
            out.appendLE(UInt16(0x0800)) // UTF-8
            out.appendLE(UInt16(0)) // compression: store
            out.appendLE(UInt16(0)) // mod time
            out.appendLE(UInt16(0x5421)) // mod date
            out.appendLE(crc)
            out.appendLE(size)
            out.appendLE(size)
            out.appendLE(nameLen)
            out.appendLE(UInt16(0)) // extra len
            out.append(nameData)
            out.append(content)

            // Central directory header
            central.appendLE(centralHeaderSig)
            central.appendLE(UInt16(20))
            central.appendLE(UInt16(20))
            central.appendLE(UInt16(0x0800))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0x5421))
            central.appendLE(crc)
            central.appendLE(size)
            central.appendLE(size)
            central.appendLE(nameLen)
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt16(0))
            central.appendLE(UInt32(0))
            central.appendLE(offset)
            central.append(nameData)
            count &+= 1
        }
        let centralOffset = UInt32(out.count)
        let centralSize = UInt32(central.count)
        out.append(central)

        out.appendLE(endOfCentralDirSig)
        out.appendLE(UInt16(0))
        out.appendLE(UInt16(0))
        out.appendLE(count)
        out.appendLE(count)
        out.appendLE(centralSize)
        out.appendLE(centralOffset)
        out.appendLE(UInt16(0))
        return out
    }

    static func decode(_ data: Data) throws -> [String: Data] {
        guard data.count >= 22 else { throw HiError.corruptFile }
        // Locate End of Central Directory (no zip comment or up to 64 KB comment)
        var eocdPos: Int?
        let minStart = max(0, data.count - 22 - 65535)
        for i in stride(from: data.count - 22, through: minStart, by: -1) {
            if data.readLE32(at: i) == endOfCentralDirSig {
                eocdPos = i
                break
            }
        }
        guard let eocd = eocdPos else { throw HiError.corruptFile }
        let entryCount = Int(data.readLE16(at: eocd + 10))
        let centralSize = Int(data.readLE32(at: eocd + 12))
        let centralOffset = Int(data.readLE32(at: eocd + 16))
        guard entryCount <= maxEntries, centralOffset >= 0, centralSize >= 0,
              centralOffset + centralSize <= eocd else { throw HiError.corruptFile }

        var result: [String: Data] = [:]
        var cursor = centralOffset
        var totalSize = 0
        for _ in 0..<entryCount {
            guard cursor + 46 <= centralOffset + centralSize,
                  data.readLE32(at: cursor) == centralHeaderSig else { throw HiError.corruptFile }
            let method = data.readLE16(at: cursor + 10)
            guard method == 0 || method == 8 else { throw HiError.unsupported }
            let expectedCRC = data.readLE32(at: cursor + 16)
            let compSize = Int(data.readLE32(at: cursor + 20))
            let uncompSize = Int(data.readLE32(at: cursor + 24))
            let nameLen = Int(data.readLE16(at: cursor + 28))
            let extraLen = Int(data.readLE16(at: cursor + 30))
            let commentLen = Int(data.readLE16(at: cursor + 32))
            let localOffset = Int(data.readLE32(at: cursor + 42))
            guard compSize >= 0, uncompSize >= 0,
                  cursor + 46 + nameLen + extraLen + commentLen <= centralOffset + centralSize else {
                throw HiError.corruptFile
            }
            if method == 0 && compSize != uncompSize {
                throw HiError.corruptFile
            }
            let nameStart = data.startIndex + cursor + 46
            let nameData = Data(data[nameStart..<(nameStart + nameLen)])
            let name = String(decoding: nameData, as: UTF8.self)
            guard isSafeEntryName(name), result[name] == nil else { throw HiError.corruptFile }
            cursor += 46 + nameLen + extraLen + commentLen

            guard localOffset >= 0, localOffset + 30 <= centralOffset,
                  data.readLE32(at: localOffset) == localHeaderSig else { throw HiError.corruptFile }
            let localNameLen = Int(data.readLE16(at: localOffset + 26))
            let localExtraLen = Int(data.readLE16(at: localOffset + 28))
            let payloadStart = localOffset + 30 + localNameLen + localExtraLen
            let payloadEnd = payloadStart + compSize
            guard payloadEnd <= centralOffset else { throw HiError.corruptFile }
            guard uncompSize <= maxUncompressedTotal - totalSize else { throw HiError.fileTooLarge }
            totalSize += uncompSize

            let sliceStart = data.startIndex + payloadStart
            let sliceEnd = data.startIndex + payloadEnd
            let rawSlice = Data(data[sliceStart..<sliceEnd])
            let payload: Data
            if method == 0 {
                payload = rawSlice
            } else {
                payload = try inflateRawDeflate(rawSlice, expectedSize: uncompSize)
            }
            guard crc32(payload) == expectedCRC else { throw HiError.corruptFile }
            result[name] = payload
        }
        return result
    }

    static func inflateRawDeflate(_ compressed: Data, expectedSize: Int) throws -> Data {
        if expectedSize == 0 { return Data() }
        guard expectedSize > 0, expectedSize <= maxUncompressedTotal else { throw HiError.fileTooLarge }
        var output = Data(count: expectedSize)
        let decodedCount = output.withUnsafeMutableBytes { dstBuf -> Int in
            guard let dstPtr = dstBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compressed.withUnsafeBytes { srcBuf -> Int in
                guard let srcPtr = srcBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(dstPtr, expectedSize, srcPtr, compressed.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard decodedCount == expectedSize else { throw HiError.corruptFile }
        return output
    }

    static func isSafeEntryName(_ name: String) -> Bool {
        guard !name.isEmpty, !name.hasPrefix("/"), !name.contains("\\"), !name.contains("\0") else { return false }
        let components = name.split(separator: "/", omittingEmptySubsequences: false)
        return !components.contains("..") && !components.contains(".") && !components.contains("")
    }
}

private extension Data {
    mutating func appendLE(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendLE(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    func readLE16(at offset: Int) -> UInt16 {
        let base = startIndex + offset
        return UInt16(self[base]) | (UInt16(self[base + 1]) << 8)
    }

    func readLE32(at offset: Int) -> UInt32 {
        let base = startIndex + offset
        return UInt32(self[base])
            | (UInt32(self[base + 1]) << 8)
            | (UInt32(self[base + 2]) << 16)
            | (UInt32(self[base + 3]) << 24)
    }
}

// MARK: - Backup Service

enum BackupRestoreMode: String, CaseIterable, Sendable {
    case merge, replace
}

struct BackupSettingsSnapshot: Codable, Equatable, Sendable {
    var appearance: Int
    var appLanguage: String
    var themeAccent: String
}

struct BackupManifest: Codable, Equatable, Sendable {
    let formatVersion: Int
    let appVersion: String
    let exportedAt: Date
    let threadCount: Int
    let memoryCount: Int
    let skillCount: Int
    let planCount: Int
    let projectCount: Int
    let attachmentCount: Int
    let includesSecrets: Bool
}

enum BackupService {
    static let currentFormatVersion = 1

    @MainActor
    static func exportArchive(app: AppStore, includeSecrets: Bool) throws -> (data: Data, manifest: BackupManifest) {
        var entries: [String: Data] = [:]
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        entries["guest_library.json"] = try encoder.encode(app.guest)
        // Header values are secrets: even an un-migrated workspace must not carry them into an archive.
        entries["workspace.json"] = try encoder.encode(app.workspaceWithoutSecrets())

        let defaults = UserDefaults.standard
        let settings = BackupSettingsSnapshot(
            appearance: defaults.integer(forKey: "appearance"),
            appLanguage: defaults.string(forKey: "appLanguage") ?? AppLanguage.system.rawValue,
            themeAccent: defaults.string(forKey: "themeAccent") ?? ThemeAccent.ink.rawValue
        )
        entries["settings.json"] = try encoder.encode(settings)

        if includeSecrets {
            if let personal = app.personal {
                entries["personal.json"] = try encoder.encode(personal)
            }
            if !app.personalProfiles.isEmpty {
                entries["personal_profiles.json"] = try encoder.encode(app.personalProfiles)
            }
            if !app.mcpTokens.isEmpty {
                entries["mcp_tokens.json"] = try encoder.encode(app.mcpTokens)
            }
            if !app.mcpHeaderValues.isEmpty {
                entries["mcp_headers.json"] = try encoder.encode(app.mcpHeaderValues)
            }
        }

        var attachmentCount = 0
        var remaining = ZipArchive.maxUncompressedTotal - entries.values.reduce(0) { $0 + $1.count }
        for thread in app.guest.threads {
            for file in thread.files {
                let key = "attachments/\(thread.id)/\(file.sha256)"
                guard entries[key] == nil else { continue }
                let url = try app.guestVault.file(file, in: thread.id)
                guard app.guestVault.available(file, in: thread.id) else { throw HiError.missingFile }
                guard file.size <= remaining else { throw ZipArchive.tooLarge }
                let bytes = try Data(contentsOf: url)
                remaining -= bytes.count
                guard SHA256.hash(data: bytes).map({ String(format: "%02x", $0) }).joined() == file.sha256 else {
                    throw HiError.corruptFile
                }
                entries[key] = bytes
                attachmentCount += 1
            }
        }

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.65"
        let manifest = BackupManifest(
            formatVersion: currentFormatVersion,
            appVersion: version,
            exportedAt: Date(),
            threadCount: app.guest.threads.count,
            memoryCount: app.backupWorkspace.memories.count,
            skillCount: app.backupWorkspace.skills.count,
            planCount: app.backupWorkspace.plans.count,
            projectCount: app.backupWorkspace.projects.count,
            attachmentCount: attachmentCount,
            includesSecrets: includeSecrets
        )
        entries["manifest.json"] = try encoder.encode(manifest)
        let data = try ZipArchive.encode(entries)
        return (data, manifest)
    }

    static func inspect(_ data: Data) throws -> BackupManifest {
        let entries = try ZipArchive.decode(data)
        guard let manifestData = entries["manifest.json"] else { throw HiError.corruptFile }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let manifest = try decoder.decode(BackupManifest.self, from: manifestData)
        guard manifest.formatVersion <= currentFormatVersion else {
            throw HiError.detail(L10n.text("备份来自更新版本的客户端，请先升级后再恢复。", "備份來自更新版本的用戶端，請先升級後再還原。", "Backup is from a newer app version."))
        }
        return manifest
    }

    @MainActor
    static func restore(_ data: Data, mode: BackupRestoreMode, into app: AppStore) async throws -> BackupManifest {
        guard app.session == nil, !app.loginBusy, !app.restoringBackup, app.generatingID == nil, !app.importing else {
            throw HiError.detail(L10n.text("请先退出企业账号并等待当前操作完成，再恢复本机备份。", "請先登出企業帳號並等待目前操作完成，再還原本機備份。", "Sign out and finish pending operations before restoring local data."))
        }
        app.restoringBackup = true
        defer { app.restoringBackup = false }
        app.cancelMemoryExtraction()
        let entries = try ZipArchive.decode(data)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let manifestData = entries["manifest.json"] else { throw HiError.corruptFile }
        let manifest = try decoder.decode(BackupManifest.self, from: manifestData)
        guard manifest.formatVersion <= currentFormatVersion else {
            throw HiError.detail(L10n.text("备份来自更新版本的客户端，请先升级后再恢复。", "備份來自更新版本的用戶端，請先升級後再還原。", "Backup is from a newer app version."))
        }

        guard manifest.formatVersion == currentFormatVersion, let libraryData = entries["guest_library.json"],
              let workspaceData = entries["workspace.json"] else { throw HiError.corruptFile }
        let imported = try decoder.decode(Library.self, from: libraryData)
        let archived = try decoder.decode(WorkspaceSnapshot.self, from: workspaceData)
        let settings = try entries["settings.json"].map { try decoder.decode(BackupSettingsSnapshot.self, from: $0) }
        let profiles = try entries["personal_profiles.json"].map { try decoder.decode([PersonalProviderProfile].self, from: $0) }
        let personal = try entries["personal.json"].map { try decoder.decode(PersonalModel.self, from: $0) }
        let tokens = try entries["mcp_tokens.json"].map { try decoder.decode([String: String].self, from: $0) }
        let headers = try entries["mcp_headers.json"].map { try decoder.decode([String: [String: String]].self, from: $0) }
        func unique<T: Identifiable>(_ rows: [T]) -> Bool where T.ID == String {
            Set(rows.map(\.id)).count == rows.count && rows.allSatisfy { !$0.id.trimmed.isEmpty }
        }
        guard imported.cursor == 0, imported.accountWorkspace == nil, imported.workspaceBase == nil,
              imported.pendingThreadFlags == nil,
              unique(imported.threads), unique(imported.tasks ?? []), unique(archived.mcpServers),
              unique(archived.memories), unique(archived.projects), unique(archived.skills), unique(archived.plans),
              unique(profiles ?? []), ProxyAddress.isValidInput(archived.proxyAddress),
              manifest.includesSecrets || (profiles == nil && personal == nil && tokens == nil && headers == nil),
              manifest.threadCount == imported.threads.count, manifest.memoryCount == archived.memories.count,
              manifest.projectCount == archived.projects.count, manifest.skillCount == archived.skills.count,
              manifest.planCount == archived.plans.count else { throw HiError.corruptFile }
        for config in (profiles ?? []).map(\.asPersonalModel) + [personal].compactMap({ $0 }) {
            _ = try Server.address(config.base.absoluteString, allowPath: true)
            guard !config.name.trimmed.isEmpty, config.name.count <= 256,
                  config.key.utf8.allSatisfy({ (33...126).contains($0) }) else { throw HiError.corruptFile }
        }
        for server in archived.mcpServers { _ = try Server.address(server.url, allowPath: true) }
        for thread in imported.threads {
            guard thread.id.isHex(32), thread.remoteID == nil, thread.sourceID == nil, thread.revision == 0,
                  !thread.pending, !thread.removing, unique(thread.lines) else { throw HiError.corruptFile }
            for file in thread.lines.flatMap(\.body.files) {
                try file.validate()
                guard let payload = entries["attachments/\(thread.id)/\(file.sha256)"], payload.count == file.size else {
                    throw HiError.corruptFile
                }
            }
        }

        // Earlier v1 builds counted different filenames for the same bytes separately.
        let originals = imported.threads.reduce(0) { $0 + Set($1.files.map(\.sha256)).count }
        guard entries.keys.filter({ $0.hasPrefix("attachments/") }).count == originals,
              manifest.attachmentCount == originals || manifest.attachmentCount == imported.threads.reduce(0, { $0 + $1.files.count })
        else { throw HiError.corruptFile }

        let oldLibrary = app.guest, oldWorkspace = app.workspace
        func combined<T: Identifiable>(_ old: [T], _ incoming: [T]) -> [T] {
            guard mode == .merge else { return incoming }
            let ids = Set(old.map(\.id))
            return old + incoming.filter { !ids.contains($0.id) }
        }
        var library = mode == .merge ? oldLibrary : imported
        library.threads = combined(oldLibrary.threads, imported.threads)
        if imported.tasks != nil { library.tasks = combined(oldLibrary.tasks ?? [], imported.tasks ?? []) }
        var next = mode == .merge ? oldWorkspace : archived
        next.memories = combined(oldWorkspace.memories, archived.memories)
        next.skills = combined(oldWorkspace.skills, archived.skills)
        next.plans = combined(oldWorkspace.plans, archived.plans)
        next.projects = combined(oldWorkspace.projects, archived.projects)
        next.mcpServers = combined(oldWorkspace.mcpServers, archived.mcpServers)
        next.usageLedger = combined(oldWorkspace.usageLedger, archived.usageLedger)
        if next.persona.isDefault { next.persona = archived.persona }
        if next.proxyAddress.isEmpty { next.proxyAddress = archived.proxyAddress }

        // The vault verifies hashes before atomically installing each content-addressed file. Do not
        // prune the old originals until the complete replacement and its index have been saved.
        let existingIDs = Set(oldLibrary.threads.map(\.id))
        var staged = [(String, Attachment)]()
        var committed = false
        defer {
            if !committed {
                for (id, file) in staged { app.guestVault.remove(file, in: id) }
            }
        }
        for thread in imported.threads where mode == .replace || !existingIDs.contains(thread.id) {
            for file in thread.files {
                guard let bytes = entries["attachments/\(thread.id)/\(file.sha256)"] else { throw HiError.corruptFile }
                let temp = URL.temporaryDirectory.appending(path: Identifier.make())
                try bytes.write(to: temp, options: .completeFileProtection)
                defer { try? FileManager.default.removeItem(at: temp) }
                let path = try app.guestVault.file(file, in: thread.id)
                let existed = FileManager.default.fileExists(atPath: path.path)
                _ = try await app.guestVault.store(temp, as: file.name, in: thread.id, expected: file)
                if !existed { staged.append((thread.id, file)) }
            }
        }
        try Task.checkCancellation()
        guard oldLibrary == app.guest, oldWorkspace == app.workspace, app.session == nil else { throw HiError.interrupted }

        // Resolve secrets against the final server list, not just the IDs in the ZIP.
        let oldTokens = app.mcpTokens, oldHeaders = app.mcpHeaderValues
        var nextTokens = [String: String](), nextHeaders = [String: [String: String]]()
        for i in next.mcpServers.indices {
            let server = next.mcpServers[i], id = server.id
            let old = oldWorkspace.mcpServers.first { $0.id == id }
            let source = archived.mcpServers.first { $0.id == id }
            let keep = old.map { CredentialOrigin.isSameOrigin($0.url, server.url) } == true
            let adopt = source.map { CredentialOrigin.isSameOrigin($0.url, server.url) } == true
            let keepLocal = keep && (mode == .merge || !manifest.includesSecrets)
            let token = (keepLocal ? oldTokens[id] : nil) ?? (adopt ? tokens?[id] : nil)
            if let token, !token.isEmpty {
                guard token.utf8.allSatisfy({ (33...126).contains($0) }) else { throw HiError.corruptFile }
                nextTokens[id] = token
            }
            let incoming = adopt && manifest.includesSecrets ? headers?[id] ?? source?.headers : nil
            let values = app.sanitizedHeaderValues((keepLocal ? oldHeaders[id] : nil) ?? incoming ?? [:])
            if !values.isEmpty { nextHeaders[id] = values }
            next.mcpServers[i].headers = values.mapValues { _ in "" }
        }
        let nextProfiles = profiles.map { combined(app.personalProfiles, $0) } ?? app.personalProfiles
        let nextPersonal = mode == .replace ? personal ?? app.personal : app.personal ?? personal
        try app.commitWorkspaceWithMCP(next, tokens: nextTokens, headers: nextHeaders) {
            do {
                if nextProfiles != app.personalProfiles { try app.keychain.write(nextProfiles, key: "personal_profiles") }
                if let nextPersonal, nextPersonal != app.personal { try app.keychain.write(nextPersonal, key: "personal") }
                try app.commit(library, account: false)
            } catch {
                if nextProfiles != app.personalProfiles { try app.keychain.write(app.personalProfiles, key: "personal_profiles") }
                if nextPersonal != app.personal {
                    if let previous = app.personal { try app.keychain.write(previous, key: "personal") }
                    else { try app.keychain.remove("personal") }
                }
                throw error
            }
        }
        committed = true
        app.personalProfiles = nextProfiles
        app.personal = nextPersonal
        app.mcpTesting.removeAll()
        app.mcpHealth.removeAll()
        if mode == .replace {
            let retained = Dictionary(uniqueKeysWithValues: library.threads.map { ($0.id, Set($0.files.map(\.sha256))) })
            for thread in oldLibrary.threads {
                for file in thread.files where retained[thread.id]?.contains(file.sha256) != true {
                    app.guestVault.remove(file, in: thread.id)
                }
            }
            app.clearPreview()
            app.drafts.removeAll()
            app.newChat()
            if let settings {
                UserDefaults.standard.set(settings.appearance, forKey: "appearance")
                UserDefaults.standard.set(AppLanguage(storedValue: settings.appLanguage).rawValue, forKey: "appLanguage")
                UserDefaults.standard.set(settings.themeAccent, forKey: "themeAccent")
            }
        }
        if next.proxyAddress != oldWorkspace.proxyAddress {
            app.api = HarnessAPI(http: ProxyAddress.parse(next.proxyAddress).map(HTTPClient.withProxy) ?? .shared)
        }
        app.refreshPlanReminders()
        return manifest
    }
}
