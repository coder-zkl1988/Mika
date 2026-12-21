import Foundation
import SwiftUI

/// Languages offered in this release. Earlier builds also saved ja, ko, es, pt, ru, ar, fa, id, tr, vi,
/// ug and ug-Latn; read stored values with `init(storedValue:)` so those fall back to System.
enum AppLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en

    var id: String { rawValue }

    var nativeName: String {
        switch self {
        case .system: L10n.text("跟随系统", "跟隨系統", "System")
        case .zhHans: "简体中文"
        case .zhHant: "繁體中文"
        case .en: "English"
        }
    }

    var locale: Locale? {
        self == .system ? nil : Locale(identifier: rawValue)
    }

    /// Every release language is written left to right.
    var layoutDirection: LayoutDirection { .leftToRight }

    var resolved: AppLanguage {
        self == .system ? Self.systemMatch(in: Locale.preferredLanguages) : self
    }

    /// The release language closest to the device's preferred languages.
    static func systemMatch(in preferredLanguages: [String]) -> AppLanguage {
        for code in preferredLanguages {
            let lower = code.lowercased()
            if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-hk") || lower.hasPrefix("zh-mo") { return .zhHant }
            if lower.hasPrefix("zh") { return .zhHans }
            if lower == "en" || lower.hasPrefix("en-") { return .en }
        }
        return .en
    }

    var isChinese: Bool {
        let r = resolved
        return r == .zhHans || r == .zhHant
    }

    /// Voice input follows the chosen language. System keeps following the device language, including
    /// languages that are no longer offered, so the shorter picker does not break dictation for them.
    var speechIdentifier: String {
        switch self {
        case .zhHans: "zh-CN"
        case .zhHant: "zh-TW"
        case .en: "en-US"
        case .system: Self.systemSpeechMatch(in: Locale.preferredLanguages)
        }
    }

    /// Speech locale for the device's preferred languages. Anything unrecognized uses US English.
    static func systemSpeechMatch(in preferredLanguages: [String]) -> String {
        for code in preferredLanguages {
            let lower = code.lowercased()
            if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-hk") || lower.hasPrefix("zh-mo") { return "zh-TW" }
            if lower.hasPrefix("zh") { return "zh-CN" }
            if lower.hasPrefix("ja") { return "ja-JP" }
            if lower.hasPrefix("ko") { return "ko-KR" }
            if lower.hasPrefix("es") { return "es-ES" }
            if lower.hasPrefix("pt") { return "pt-BR" }
            if lower.hasPrefix("ru") { return "ru-RU" }
            if lower.hasPrefix("ar") { return "ar-MA" }
            if lower.hasPrefix("fa") { return "fa-IR" }
            if lower.hasPrefix("id") || lower.hasPrefix("in") { return "id-ID" }
            if lower.hasPrefix("tr") { return "tr-TR" }
            if lower.hasPrefix("vi") { return "vi-VN" }
            if lower.hasPrefix("ug-latn") || lower.hasPrefix("ug") { return "ug-CN" }
            if lower.hasPrefix("en") { return "en-US" }
        }
        return "en-US"
    }

    /// Reads a value that was saved as `rawValue`. A language that is no longer offered, a corrupt or an
    /// empty value all resolve to System instead of failing, so an upgraded install always has a valid language.
    init(storedValue: String) {
        self = AppLanguage(rawValue: storedValue) ?? .system
    }

    static var current: AppLanguage {
        AppLanguage(storedValue: UserDefaults.standard.string(forKey: "appLanguage") ?? AppLanguage.system.rawValue)
    }
}

enum ThemeAccent: String, CaseIterable, Identifiable, Codable, Sendable {
    case ink, pine, ocean, amber, rose, violet
    var id: String { rawValue }

    var label: String {
        switch self {
        case .ink: L10n.text("墨黑", "墨黑", "Ink")
        case .pine: L10n.text("松绿", "松綠", "Pine")
        case .ocean: L10n.text("海蓝", "海藍", "Ocean")
        case .amber: L10n.text("琥珀", "琥珀", "Amber")
        case .rose: L10n.text("玫瑰", "玫瑰", "Rose")
        case .violet: L10n.text("紫罗兰", "紫羅蘭", "Violet")
        }
    }

    var swatchColor: Color {
        switch self {
        case .ink: Color(red: 0.12, green: 0.13, blue: 0.16)
        case .pine: Color(red: 0.20, green: 0.52, blue: 0.32)
        case .ocean: Color(red: 0.12, green: 0.44, blue: 0.78)
        case .amber: Color(red: 0.76, green: 0.48, blue: 0.12)
        case .rose: Color(red: 0.78, green: 0.22, blue: 0.38)
        case .violet: Color(red: 0.45, green: 0.30, blue: 0.78)
        }
    }

    func tintColor(colorScheme: ColorScheme) -> Color {
        if self == .ink { return Brand.ink }
        if colorScheme == .dark {
            switch self {
            case .ink: return Brand.ink
            case .pine: return Color(red: 0.56, green: 0.87, blue: 0.44)
            case .ocean: return Color(red: 0.44, green: 0.72, blue: 0.98)
            case .amber: return Color(red: 0.96, green: 0.72, blue: 0.34)
            case .rose: return Color(red: 0.96, green: 0.50, blue: 0.62)
            case .violet: return Color(red: 0.72, green: 0.60, blue: 0.98)
            }
        }
        return swatchColor
    }
}

enum L10n {
    /// `zhHant` falls back to the Simplified text. Pass `for` to resolve for a language other than the current one.
    static func text(_ zhHans: String, _ zhHant: String? = nil, _ en: String,
                     for language: AppLanguage = .current) -> String {
        switch language.resolved {
        case .zhHans: return zhHans
        case .zhHant: return zhHant ?? zhHans
        default: return en
        }
    }

    static var workspaceSyncNotice: String {
        text("服务器支持时，同一企业账号的 iOS 和 Android 还会同步人格、记忆、项目、常用任务、纯文本技能，以及云端对话的置顶、归档和项目归属。密钥和本机计划不参与同步。",
             "伺服器支援時，同一企業帳號的 iOS 和 Android 還會同步人格、記憶、專案、常用任務、純文字技能，以及雲端對話的置頂、封存和專案歸屬。金鑰和本機計畫不參與同步。",
             "On supported servers, iOS and Android also sync your persona, memories, projects, saved tasks, text skills and cloud chat pins, archives and project assignments. Keys and scheduled plans stay on this device.")
    }

    static func appDisplayName(for language: AppLanguage = .current) -> String {
        switch language.resolved {
        case .zhHans, .zhHant: "新氧豌豆"
        default: "WanDot"
        }
    }
}

private struct AppLanguageKey: EnvironmentKey {
    static let defaultValue: AppLanguage = .system
}

private struct ThemeAccentKey: EnvironmentKey {
    static let defaultValue: ThemeAccent = .ink
}

extension EnvironmentValues {
    var appLanguage: AppLanguage {
        get { self[AppLanguageKey.self] }
        set { self[AppLanguageKey.self] = newValue }
    }

    var themeAccent: ThemeAccent {
        get { self[ThemeAccentKey.self] }
        set { self[ThemeAccentKey.self] = newValue }
    }
}

enum SkinStorage {
    static var fileURL: URL {
        URL.applicationSupportDirectory.appending(path: "HiYoung/skin.jpg")
    }

    static var exists: Bool {
        FileManager.default.fileExists(atPath: fileURL.path)
    }

    static func save(imageData: Data) throws {
        guard let image = UIImage(data: imageData) else { throw HiError.corruptFile }
        let maxSide: CGFloat = 1600
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let targetSize = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let renderer = UIGraphicsImageRenderer(size: targetSize)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        guard let jpeg = resized.jpegData(compressionQuality: 0.84) else { throw HiError.corruptFile }
        var folder = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try jpeg.write(to: fileURL, options: [.atomic, .completeFileProtection])
        bumpVersion()
    }

    static func loadImage() -> UIImage? {
        guard exists, let data = try? Data(contentsOf: fileURL) else { return nil }
        return UIImage(data: data)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: fileURL)
        bumpVersion()
    }

    private static func bumpVersion() {
        let next = UserDefaults.standard.integer(forKey: "skinVersion") + 1
        UserDefaults.standard.set(next, forKey: "skinVersion")
    }
}
