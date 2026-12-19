import Compression
import CryptoKit
import Foundation

// MARK: - Minimal Zero-Dependency ZIP (Store + CRC32)

enum ZipArchive {
    private static let localHeaderSig: UInt32 = 0x04034b50
    private static let centralHeaderSig: UInt32 = 0x02014b50
    private static let endOfCentralDirSig: UInt32 = 0x06054b50
    private static let maxEntries = 4096
    private static let maxUncompressedTotal = 256 * 1024 * 1024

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
            guard isSafeEntryName(name) else { throw HiError.corruptFile }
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
        entries["workspace.json"] = try encoder.encode(app.workspace)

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
        }

        var attachmentCount = 0
        for thread in app.guest.threads {
            for file in thread.files where app.guestVault.available(file, in: thread.id) {
                if let url = try? app.guestVault.file(file, in: thread.id),
                   let bytes = try? Data(contentsOf: url) {
                    entries["attachments/\(thread.id)/\(file.sha256)"] = bytes
                    attachmentCount += 1
                }
            }
        }

        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.65"
        let manifest = BackupManifest(
            formatVersion: currentFormatVersion,
            appVersion: version,
            exportedAt: Date(),
            threadCount: app.guest.threads.count,
            memoryCount: app.workspace.memories.count,
            skillCount: app.workspace.skills.count,
            planCount: app.workspace.plans.count,
            projectCount: app.workspace.projects.count,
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
        let entries = try ZipArchive.decode(data)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let manifestData = entries["manifest.json"] else { throw HiError.corruptFile }
        let manifest = try decoder.decode(BackupManifest.self, from: manifestData)
        guard manifest.formatVersion <= currentFormatVersion else {
            throw HiError.detail(L10n.text("备份来自更新版本的客户端，请先升级后再恢复。", "備份來自更新版本的用戶端，請先升級後再還原。", "Backup is from a newer app version."))
        }

        let importedLibrary: Library = try entries["guest_library.json"].map { try decoder.decode(Library.self, from: $0) } ?? Library()
        let importedWorkspace: WorkspaceSnapshot = try entries["workspace.json"].map { try decoder.decode(WorkspaceSnapshot.self, from: $0) } ?? WorkspaceSnapshot()
        let previousProxy = app.workspace.proxyAddress

        func stageAttachments(for threads: [Conversation]) async throws {
            for thread in threads {
                for file in thread.files {
                    let key = "attachments/\(thread.id)/\(file.sha256)"
                    if let fileData = entries[key] {
                        let temp = URL.temporaryDirectory.appending(path: Identifier.make())
                        try fileData.write(to: temp)
                        defer { try? FileManager.default.removeItem(at: temp) }
                        _ = try await app.guestVault.store(temp, as: file.name, in: thread.id, expected: file)
                    }
                }
            }
        }

        switch mode {
        case .replace:
            for existing in app.guest.threads {
                app.guestVault.eraseFiles(existing.id)
            }
            try await stageAttachments(for: importedLibrary.threads)
            try app.commit(importedLibrary, account: false)
            app.workspace = importedWorkspace
            try app.saveWorkspace()
            app.mcpHealth.removeAll()
            if let active = app.activeID, !app.all.contains(where: { $0.id == active }) {
                app.activeID = nil
            }
            if entries["mcp_tokens.json"] == nil {
                let validServerIDs = Set(app.workspace.mcpServers.map(\.id))
                app.mcpTokens = app.mcpTokens.filter { validServerIDs.contains($0.key) }
                try? app.keychain.write(app.mcpTokens, key: "mcp_tokens")
            }
            if let settingsData = entries["settings.json"],
               let settings = try? decoder.decode(BackupSettingsSnapshot.self, from: settingsData) {
                UserDefaults.standard.set(settings.appearance, forKey: "appearance")
                UserDefaults.standard.set(settings.appLanguage, forKey: "appLanguage")
                UserDefaults.standard.set(settings.themeAccent, forKey: "themeAccent")
            }
        case .merge:
            var nextLib = app.guest
            let existingIDs = Set(nextLib.threads.map(\.id))
            let newThreads = importedLibrary.threads.filter { !existingIDs.contains($0.id) }
            try await stageAttachments(for: newThreads)
            nextLib.threads.append(contentsOf: newThreads)
            var tasks = nextLib.tasks ?? []
            let taskIDs = Set(tasks.map(\.id))
            for task in importedLibrary.tasks ?? [] where !taskIDs.contains(task.id) {
                tasks.append(task)
            }
            nextLib.tasks = tasks.isEmpty ? nil : tasks
            try app.commit(nextLib, account: false)

            var nextWS = app.workspace
            let existingMem = Set(nextWS.memories.map(\.id))
            nextWS.memories.append(contentsOf: importedWorkspace.memories.filter { !existingMem.contains($0.id) })
            let existingSkills = Set(nextWS.skills.map(\.id))
            nextWS.skills.append(contentsOf: importedWorkspace.skills.filter { !existingSkills.contains($0.id) })
            let existingPlans = Set(nextWS.plans.map(\.id))
            nextWS.plans.append(contentsOf: importedWorkspace.plans.filter { !existingPlans.contains($0.id) })
            let existingProjects = Set(nextWS.projects.map(\.id))
            nextWS.projects.append(contentsOf: importedWorkspace.projects.filter { !existingProjects.contains($0.id) })
            let existingMCP = Set(nextWS.mcpServers.map(\.id))
            nextWS.mcpServers.append(contentsOf: importedWorkspace.mcpServers.filter { !existingMCP.contains($0.id) })
            let existingUsage = Set(nextWS.usageLedger.map(\.id))
            nextWS.usageLedger.append(contentsOf: importedWorkspace.usageLedger.filter { !existingUsage.contains($0.id) })
            if nextWS.persona.isDefault && !importedWorkspace.persona.isDefault {
                nextWS.persona = importedWorkspace.persona
            }
            if nextWS.proxyAddress.isEmpty && !importedWorkspace.proxyAddress.isEmpty {
                nextWS.proxyAddress = importedWorkspace.proxyAddress
            }
            app.workspace = nextWS
            try app.saveWorkspace()
        }

        if let profilesData = entries["personal_profiles.json"],
           let profiles = try? decoder.decode([PersonalProviderProfile].self, from: profilesData) {
            if mode == .replace {
                app.personalProfiles = profiles
            } else {
                let ids = Set(app.personalProfiles.map(\.id))
                app.personalProfiles.append(contentsOf: profiles.filter { !ids.contains($0.id) })
            }
            try? app.keychain.write(app.personalProfiles, key: "personal_profiles")
        }
        if let personalData = entries["personal.json"],
           let personal = try? decoder.decode(PersonalModel.self, from: personalData),
           mode == .replace || app.personal == nil {
            try? app.keychain.write(personal, key: "personal")
            app.personal = personal
        }
        if let tokenData = entries["mcp_tokens.json"],
           let tokens = try? decoder.decode([String: String].self, from: tokenData) {
            if mode == .replace {
                app.mcpTokens = tokens
            } else {
                for (k, v) in tokens where app.mcpTokens[k] == nil {
                    app.mcpTokens[k] = v
                }
            }
            try? app.keychain.write(app.mcpTokens, key: "mcp_tokens")
        }
        if app.workspace.proxyAddress != previousProxy {
            app.api = HarnessAPI(http: ProxyAddress.parse(app.workspace.proxyAddress).map(HTTPClient.withProxy) ?? .shared)
        }
        await PlanScheduler.shared.sync(plans: app.workspace.plans)
        if !app.workspace.mcpServers.isEmpty {
            Task { await app.testAllEnabledMCPServers() }
        }
        return manifest
    }
}
