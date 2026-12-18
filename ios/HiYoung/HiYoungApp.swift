import SwiftUI

@main
struct IYoungApp: App {
    @State private var app = AppStore()
    @State private var dictation = Dictation()
    @AppStorage("appearance") private var appearance = 0

    var body: some Scene {
        WindowGroup {
            MainView()
                .environment(app)
                .environment(dictation)
                .preferredColorScheme(appearance == 0 ? nil : appearance == 1 ? .light : .dark)
        }
    }
}
