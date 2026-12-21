import Foundation
import UIKit

enum AppBuildInfo {
    static var versionName: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.65"
    }

    static var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "66"
    }

    static var commitHash: String {
        if let raw = Bundle.main.infoDictionary?["WandotGitCommit"] as? String {
            let trimmed = raw.trimmed
            if !trimmed.isEmpty { return trimmed }
        }
        return "f9bb515"
    }

    static var isBeta: Bool {
        if let flag = Bundle.main.infoDictionary?["WandotBeta"] as? Bool { return flag }
        if let text = Bundle.main.infoDictionary?["WandotBeta"] as? String {
            return text == "YES" || text.lowercased() == "true"
        }
        return true
    }
}

enum Diagnostics {
    static let header = "新氧豌豆诊断信息 / WanDot diagnostics"

    @MainActor
    static func collect(app: AppStore) -> String {
        let version = AppBuildInfo.versionName
        let buildNumber = AppBuildInfo.buildNumber
        let commit = AppBuildInfo.commitHash
        let beta = AppBuildInfo.isBeta
        let appearance = UserDefaults.standard.integer(forKey: "appearance")
        let appearanceLabel = switch appearance {
        case 1: "light"
        case 2: "dark"
        default: "system"
        }
        let accent = UserDefaults.standard.string(forKey: "themeAccent") ?? "ink"
        let now = ISO8601DateFormatter().string(from: Date())

        var lines: [String] = [
            header,
            "generated: \(now)",
            "",
            "[App]",
            "version: \(version)\(beta ? " Beta" : "") (build \(commit), code \(buildNumber))",
            "language: \(AppLanguage.current.rawValue) (resolved: \(AppLanguage.current.resolved.rawValue))",
            "appearance: \(appearanceLabel), accent: \(accent)",
            "",
            "[Device]",
            "model: \(hardwareModel())",
            "ios: \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)",
            "locale: \(Locale.current.identifier)",
            "reduce motion: \(UIAccessibility.isReduceMotionEnabled ? "yes" : "no")",
            "",
            "[Account]",
            "signed in: \(app.session != nil ? "yes" : "no")",
            "origin host: \(app.session?.origin.host() ?? "none")",
            "pending sync items: \(app.enterprise.pendingCount)",
            "last sync: \(app.lastSync.map { ISO8601DateFormatter().string(from: $0) } ?? "never")",
            "sync error: \(app.syncError.map { String($0.prefix(160)) } ?? "none")",
            "threads: \(app.all.count)",
            "projects: \(app.workspace.projects.count)",
            "memories: \(app.workspace.memories.count)",
            "skills: \(app.workspace.skills.count)",
            "plans: \(app.workspace.plans.count)",
            "attachments: \(app.all.reduce(0) { $0 + $1.files.count })",
            "",
            "[Models]",
            "active model: \(app.model?.label ?? "none")",
            "active capabilities: \(activeCapabilities(app.model))",
            "enterprise models: \(app.models.count)",
            "personal profiles: \(app.personalProfiles.count)",
            "personal model host: \(app.personal?.base.host() ?? "none")",
            "mcp servers: \(app.workspace.mcpServers.count) (enabled: \(app.workspace.mcpServers.filter(\.enabled).count))",
            "",
            "[Network]",
            "connected: \(app.isConnected ? "yes" : "no")",
            "proxy: \(ProxyAddress.parse(app.workspace.proxyAddress)?.display ?? "none")",
            "",
            "[Storage]",
            "library writable: \(app.libraryWritable ? "yes" : "no")",
            "vault size bytes: \(directorySize(app.directory))",
        ]
        return sanitize(lines.joined(separator: "\n") + "\n")
    }

    nonisolated static func sanitize(_ text: String) -> String {
        var out = text
        let patterns: [(String, String)] = [
            (#"(?i)bearer\s+[A-Za-z0-9._\-+/=]{6,}"#, "Bearer <redacted>"),
            (#"\bsk-[A-Za-z0-9._\-]{8,}"#, "<redacted>"),
            (#"(https?://)[^:@/\s]+:[^@/\s]+@"#, "$1<redacted>@"),
            (#"(?i)\b(api[_-]?key|key|token|secret|password|passwd|authorization|cookie)\b(\s*[=:]\s*)\S+"#, "$1$2<redacted>"),
            (#"\beyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]*\b"#, "<jwt>"),
            (#"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#, "<email>"),
            (#"\b\d{1,3}(?:\.\d{1,3}){3}(?::\d{1,5})?\b"#, "<ip>"),
            (#"(?i)\bport\s*[=:]?\s*\d{2,5}\b"#, "port <n>"),
        ]
        for (pattern, replacement) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(out.startIndex..<out.endIndex, in: out)
                out = regex.stringByReplacingMatches(in: out, range: range, withTemplate: replacement)
            }
        }
        return out.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.count > 600 ? String($0.prefix(600)) + "…" : String($0) }
            .joined(separator: "\n")
    }

    private nonisolated static func activeCapabilities(_ model: ModelChoice?) -> String {
        guard let model else { return "none" }
        var caps = [model.vision ? "vision" : "text"]
        if model.streams { caps.append("stream") }
        if model.responses { caps.append("responses") }
        if let ctx = model.contextWindow { caps.append("\(ctx / 1000)k") }
        return caps.joined(separator: ", ")
    }

    private nonisolated static func hardwareModel() -> String {
        var system = utsname()
        uname(&system)
        return withUnsafePointer(to: &system.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
    }

    private nonisolated static func directorySize(_ url: URL) -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return 0 }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
               values.isRegularFile == true {
                total += Int64(values.fileSize ?? 0)
            }
        }
        return total
    }
}
