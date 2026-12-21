import Foundation
import SwiftUI

enum AppLanguage: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en
    case ja
    case ko
    case es
    case pt
    case ru
    case ar
    case fa
    case id
    case tr
    case vi
    case ug
    case ugLatn = "ug-Latn"

    var id: String { rawValue }

    var nativeName: String {
        switch self {
        case .system: "跟随系统 / System"
        case .zhHans: "简体中文"
        case .zhHant: "繁體中文"
        case .en: "English"
        case .ja: "日本語"
        case .ko: "한국어"
        case .es: "Español"
        case .pt: "Português"
        case .ru: "Русский"
        case .ar: "العربية"
        case .fa: "فارسی"
        case .id: "Bahasa Indonesia"
        case .tr: "Türkçe"
        case .vi: "Tiếng Việt"
        case .ug: "ئۇيغۇرچە"
        case .ugLatn: "Uyghurche (Latin)"
        }
    }

    var locale: Locale? {
        self == .system ? nil : Locale(identifier: rawValue)
    }

    var layoutDirection: LayoutDirection {
        switch resolved {
        case .ar, .fa, .ug: .rightToLeft
        default: .leftToRight
        }
    }

    var resolved: AppLanguage {
        if self != .system { return self }
        for code in Locale.preferredLanguages {
            let lower = code.lowercased()
            if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-hk") || lower.hasPrefix("zh-mo") { return .zhHant }
            if lower.hasPrefix("zh") { return .zhHans }
            if lower.hasPrefix("ja") { return .ja }
            if lower.hasPrefix("ko") { return .ko }
            if lower.hasPrefix("es") { return .es }
            if lower.hasPrefix("pt") { return .pt }
            if lower.hasPrefix("ru") { return .ru }
            if lower.hasPrefix("ar") { return .ar }
            if lower.hasPrefix("fa") { return .fa }
            if lower.hasPrefix("id") || lower.hasPrefix("in") { return .id }
            if lower.hasPrefix("tr") { return .tr }
            if lower.hasPrefix("vi") { return .vi }
            if lower.hasPrefix("ug-latn") { return .ugLatn }
            if lower.hasPrefix("ug") { return .ug }
            if lower.hasPrefix("en") { return .en }
        }
        return .en
    }

    var isChinese: Bool {
        let r = resolved
        return r == .zhHans || r == .zhHant
    }

    var speechIdentifier: String {
        switch resolved {
        case .zhHans: "zh-CN"
        case .zhHant: "zh-TW"
        case .ja: "ja-JP"
        case .ko: "ko-KR"
        case .es: "es-ES"
        case .pt: "pt-BR"
        case .ru: "ru-RU"
        case .ar: "ar-MA"
        case .fa: "fa-IR"
        case .id: "id-ID"
        case .tr: "tr-TR"
        case .vi: "vi-VN"
        case .ug, .ugLatn: "ug-CN"
        default: "en-US"
        }
    }

    static var current: AppLanguage {
        let raw = UserDefaults.standard.string(forKey: "appLanguage") ?? AppLanguage.system.rawValue
        return AppLanguage(rawValue: raw) ?? .system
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
    static func text(_ zhHans: String, _ zhHant: String? = nil, _ en: String) -> String {
        switch AppLanguage.current.resolved {
        case .zhHans: return zhHans
        case .zhHant: return zhHant ?? zhHans
        default: return en
        }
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
