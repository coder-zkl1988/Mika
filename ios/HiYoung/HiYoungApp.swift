import SwiftUI

@main
struct IYoungApp: App {
    @State private var app = AppStore()
    @State private var dictation = Dictation()
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("appLanguage") private var appLanguageRaw = AppLanguage.system.rawValue
    @AppStorage("themeAccent") private var themeAccentRaw = ThemeAccent.ink.rawValue

    var body: some Scene {
        let language = AppLanguage(rawValue: appLanguageRaw) ?? .system
        let accent = ThemeAccent(rawValue: themeAccentRaw) ?? .ink
        WindowGroup {
            RootContainer(language: language, accent: accent)
                .environment(app)
                .environment(dictation)
                .environment(\.appLanguage, language)
                .environment(\.themeAccent, accent)
                .environment(\.layoutDirection, language.layoutDirection)
                .preferredColorScheme(appearance == 0 ? nil : appearance == 1 ? .light : .dark)
        }
    }
}

private struct RootContainer: View {
    let language: AppLanguage
    let accent: ThemeAccent
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let view = MainView()
            .tint(Brand.accent(for: accent, colorScheme: colorScheme))
        if let locale = language.locale {
            view.environment(\.locale, locale)
        } else {
            view
        }
    }
}
