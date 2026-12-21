import XCTest
@testable import WanDot

final class LocalizationTests: XCTestCase {
    /// Languages earlier builds saved as `appLanguage`. They are no longer offered, but must still load.
    private let legacyLanguages = ["ja", "ko", "es", "pt", "ru", "ar", "fa", "id", "tr", "vi", "ug", "ug-Latn"]

    /// Pins the saved app language for one block and always puts the previous value back.
    private func withAppLanguage(_ raw: String?, _ body: () -> Void) {
        let defaults = UserDefaults.standard
        let previous = defaults.string(forKey: "appLanguage")
        defer {
            if let previous { defaults.set(previous, forKey: "appLanguage") }
            else { defaults.removeObject(forKey: "appLanguage") }
        }
        if let raw { defaults.set(raw, forKey: "appLanguage") }
        else { defaults.removeObject(forKey: "appLanguage") }
        body()
    }

    private func containsChinese(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) }
    }

    func testOnlyReleaseLanguagesAreOffered() {
        XCTAssertEqual(AppLanguage.allCases, [.system, .zhHans, .zhHant, .en])
        XCTAssertEqual(AppLanguage.allCases.map(\.rawValue), ["system", "zh-Hans", "zh-Hant", "en"])
        withAppLanguage("en") {
            XCTAssertEqual(AppLanguage.allCases.map(\.nativeName), ["System", "简体中文", "繁體中文", "English"])
        }
        XCTAssertNil(AppLanguage.system.locale)
        XCTAssertNotNil(AppLanguage.zhHans.locale)
        XCTAssertNotNil(AppLanguage.zhHant.locale)
        XCTAssertNotNil(AppLanguage.en.locale)
        XCTAssertTrue(AppLanguage.allCases.allSatisfy { $0.layoutDirection == .leftToRight })
    }

    func testSavedLegacyLanguagesFallBackToSystem() {
        XCTAssertEqual(AppLanguage(storedValue: "system"), .system)
        XCTAssertEqual(AppLanguage(storedValue: "zh-Hans"), .zhHans)
        XCTAssertEqual(AppLanguage(storedValue: "zh-Hant"), .zhHant)
        XCTAssertEqual(AppLanguage(storedValue: "en"), .en)
        for raw in legacyLanguages + ["", "fr", "zh_CN", "en-US", "ja-JP"] {
            XCTAssertNil(AppLanguage(rawValue: raw), "\(raw) must no longer be a language case")
            XCTAssertEqual(AppLanguage(storedValue: raw), .system, "\(raw) must fall back to System")
        }
        // An upgraded install keeps a valid language and never shows a removed one in the picker.
        for raw in legacyLanguages {
            withAppLanguage(raw) {
                XCTAssertEqual(AppLanguage.current, .system)
                XCTAssertTrue([.zhHans, .zhHant, .en].contains(AppLanguage.current.resolved))
            }
        }
    }

    func testSystemLanguageResolvesToTheClosestReleaseLanguage() {
        XCTAssertEqual(AppLanguage.systemMatch(in: []), .en)
        XCTAssertEqual(AppLanguage.systemMatch(in: ["en-GB", "zh-CN"]), .en)
        XCTAssertEqual(AppLanguage.systemMatch(in: ["ja-JP", "en-JP"]), .en)
        XCTAssertEqual(AppLanguage.systemMatch(in: ["fr-FR"]), .en)
        XCTAssertEqual(AppLanguage.systemMatch(in: ["zh"]), .zhHans)
        XCTAssertEqual(AppLanguage.systemMatch(in: ["zh-CN"]), .zhHans)
        XCTAssertEqual(AppLanguage.systemMatch(in: ["zh-Hans-CN"]), .zhHans)
        XCTAssertEqual(AppLanguage.systemMatch(in: ["zh-Hant"]), .zhHant)
        XCTAssertEqual(AppLanguage.systemMatch(in: ["zh-TW"]), .zhHant)
        XCTAssertEqual(AppLanguage.systemMatch(in: ["zh-HK"]), .zhHant)
        XCTAssertEqual(AppLanguage.systemMatch(in: ["zh-MO"]), .zhHant)
        XCTAssertEqual(AppLanguage.systemMatch(in: ["zh-Hant-HK", "zh-Hans-CN"]), .zhHant)
        XCTAssertEqual(AppLanguage.systemMatch(in: ["fr-FR", "zh-Hans-CN"]), .zhHans)
        XCTAssertEqual(AppLanguage.systemMatch(in: ["fr-FR", "zh-TW"]), .zhHant)
        // An explicit choice never follows the device language.
        withAppLanguage("zh-Hant") {
            XCTAssertEqual(AppLanguage.current, .zhHant)
            XCTAssertEqual(AppLanguage.current.resolved, .zhHant)
            XCTAssertEqual(AppLanguage.current.isChinese, true)
        }
    }

    func testVoiceInputKeepsFollowingTheChosenOrDeviceLanguage() {
        XCTAssertEqual(AppLanguage.zhHans.speechIdentifier, "zh-CN")
        XCTAssertEqual(AppLanguage.zhHant.speechIdentifier, "zh-TW")
        XCTAssertEqual(AppLanguage.en.speechIdentifier, "en-US")
        XCTAssertEqual(AppLanguage.systemSpeechMatch(in: []), "en-US")
        XCTAssertEqual(AppLanguage.systemSpeechMatch(in: ["en-GB"]), "en-US")
        XCTAssertEqual(AppLanguage.systemSpeechMatch(in: ["zh-Hans-CN"]), "zh-CN")
        XCTAssertEqual(AppLanguage.systemSpeechMatch(in: ["zh-TW"]), "zh-TW")
        // Languages that are no longer offered must still dictate in the language the device uses.
        XCTAssertEqual(AppLanguage.systemSpeechMatch(in: ["ja-JP"]), "ja-JP")
        XCTAssertEqual(AppLanguage.systemSpeechMatch(in: ["ko-KR"]), "ko-KR")
        XCTAssertEqual(AppLanguage.systemSpeechMatch(in: ["es-419"]), "es-ES")
        XCTAssertEqual(AppLanguage.systemSpeechMatch(in: ["ru"]), "ru-RU")
        XCTAssertEqual(AppLanguage.systemSpeechMatch(in: ["in-ID"]), "id-ID")
        XCTAssertEqual(AppLanguage.systemSpeechMatch(in: ["ug-Latn"]), "ug-CN")
        XCTAssertEqual(AppLanguage.systemSpeechMatch(in: ["fr-FR", "de-DE"]), "en-US")
        withAppLanguage("zh-Hant") { XCTAssertEqual(AppLanguage.current.speechIdentifier, "zh-TW") }
        withAppLanguage("en") { XCTAssertEqual(AppLanguage.current.speechIdentifier, "en-US") }
    }

    func testEveryReleaseLanguageGetsItsOwnText() {
        XCTAssertEqual(L10n.text("简体", "繁體", "English", for: .zhHans), "简体")
        XCTAssertEqual(L10n.text("简体", "繁體", "English", for: .zhHant), "繁體")
        XCTAssertEqual(L10n.text("简体", "繁體", "English", for: .en), "English")
        // Without a Traditional text the Simplified one is used.
        XCTAssertEqual(L10n.text("共用", nil, "Shared", for: .zhHant), "共用")
        XCTAssertEqual(L10n.text("共用", nil, "Shared", for: .en), "Shared")
        XCTAssertEqual(L10n.appDisplayName(for: .zhHans), "新氧豌豆")
        XCTAssertEqual(L10n.appDisplayName(for: .zhHant), "新氧豌豆")
        XCTAssertEqual(L10n.appDisplayName(for: .en), "WanDot")
        // Without an explicit language the saved one decides.
        withAppLanguage("en") {
            XCTAssertEqual(AppLanguage.current, .en)
            XCTAssertEqual(L10n.text("简体", "繁體", "English"), "English")
            XCTAssertEqual(L10n.appDisplayName(), "WanDot")
        }
        withAppLanguage("zh-Hans") {
            XCTAssertEqual(L10n.text("简体", "繁體", "English"), "简体")
            XCTAssertEqual(L10n.appDisplayName(), "新氧豌豆")
        }
        withAppLanguage("zh-Hant") {
            XCTAssertEqual(L10n.text("简体", "繁體", "English"), "繁體")
            XCTAssertEqual(L10n.appDisplayName(), "新氧豌豆")
        }
    }

    func testErrorsEffortLabelsAndPanelTitlesSpeakEveryReleaseLanguage() {
        let errors: [HiError] = [.invalidServer, .invalidResponse, .serviceDisabled, .refused, .expired, .network, .missingModel,
                                 .unsupported, .fileTooLarge, .corruptFile, .missingFile, .limit, .interrupted, .keychain, .noReply, .server(503)]
        withAppLanguage("en") {
            XCTAssertEqual(HiError.fileTooLarge.localizedDescription, "Each attachment must be 200 MB or smaller.")
            XCTAssertEqual(HiError.server(422).localizedDescription, "The server could not complete the request (HTTP 422).")
            XCTAssertEqual(HiError.message(CancellationError()), "Canceled")
            XCTAssertEqual(HiError.message(URLError(.notConnectedToInternet)), "Cannot reach the server right now. Check your connection and try again.")
            XCTAssertEqual(PersonalEffort.allCases.map(\.label), ["Default", "Off", "Minimal", "Low", "Medium", "High", "Extra high", "Max"])
            XCTAssertEqual(Panel.about.title, "About \(AppName.localized)")
            for error in errors {
                XCTAssertFalse(error.localizedDescription.isEmpty)
            }
            // The bundle name follows the device language, so only the other messages are checked for leaked Chinese.
            for error in errors where error != .invalidResponse {
                XCTAssertFalse(containsChinese(error.localizedDescription), error.localizedDescription)
            }
        }
        withAppLanguage("zh-Hans") {
            XCTAssertEqual(HiError.fileTooLarge.localizedDescription, "单个附件不能超过 200 MB。")
            XCTAssertEqual(HiError.message(CancellationError()), "已取消")
            XCTAssertEqual(PersonalEffort.allCases.map(\.label), ["默认", "关闭", "最低", "低", "中", "高", "极高", "最大"])
            XCTAssertEqual(Panel.about.title, "关于\(AppName.localized)")
        }
        withAppLanguage("zh-Hant") {
            XCTAssertEqual(HiError.fileTooLarge.localizedDescription, "單個附件不能超過 200 MB。")
            XCTAssertEqual(HiError.message(CancellationError()), "已取消")
            XCTAssertEqual(PersonalEffort.allCases.map(\.label), ["預設", "關閉", "最低", "低", "中", "高", "極高", "最大"])
            XCTAssertEqual(Panel.about.title, "關於\(AppName.localized)")
        }
    }

    func testEnglishInterfaceCarriesNoChineseLabels() {
        withAppLanguage("en") {
            var labels = FileTypeFilter.allCases.map(\.label)
            labels += SearchArchiveFilter.allCases.map(\.label)
            labels += UsageRangeOption.allCases.map(\.label)
            labels += MemoryKind.allCases.map(\.label)
            labels += PlanSchedule.allCases.map(\.label)
            labels += [SkillOrigin.manual, .teach, SkillOrigin.`import`, .url].map(\.label)
            labels += PersonaBase.allCases.flatMap { [$0.label, $0.description] }
            labels += ThemeAccent.allCases.map(\.label)
            labels += Starter.allCases.flatMap { [$0.title, $0.prompt] }
            labels += MCPPreset.catalog.map(\.summary)
            labels += ProviderPreset.catalog.map(\.name)
            labels.append(L10n.appDisplayName())
            XCTAssertFalse(labels.isEmpty)
            for label in labels {
                XCTAssertFalse(containsChinese(label), label)
            }
        }
    }

    func testConfirmationCardFollowsTheInterfaceLanguage() {
        let block = #"""
        ```a2ui
        [{"version":"1.0","createSurface":{"surfaceId":"c","catalogId":"urn:iyoung:cards:1"}},{"version":"1.0","updateComponents":{"surfaceId":"c","components":[{"id":"root","component":"Confirmation","title":"Deploy?"}]}}]
        ```
        """#
        withAppLanguage("en") {
            let card = MobileSurface.read(block).cards.first
            XCTAssertEqual(card?.component, "Confirmation")
            XCTAssertEqual(card?.labels, ["Cancel", "Confirm"])
            XCTAssertEqual(card?.reply([1]), "Deploy?\n✓ Confirm")
            XCTAssertEqual(card?.selected("Deploy?\n✓ Confirm"), [1])
            XCTAssertEqual(card?.selected("Deploy?\n✓ 确认"), [1])
        }
        withAppLanguage("zh-Hans") {
            let card = MobileSurface.read(block).cards.first
            XCTAssertEqual(card?.labels, ["取消", "确认"])
            XCTAssertEqual(card?.reply([1]), "Deploy?\n✓ 确认")
            XCTAssertEqual(card?.selected("Deploy?\n✓ 确认"), [1])
        }
    }
}
