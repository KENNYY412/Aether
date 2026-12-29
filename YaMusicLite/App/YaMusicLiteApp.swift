import SwiftUI

@main
struct YaMusicLiteApp: App {
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Theme.configureSystemAppearance()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .environmentObject(appState.player)
                .environmentObject(appState.settings)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .task {
                    await appState.bootstrap()
                }
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .background || newPhase == .inactive {
                        appState.player.persistSession()
                    }
                }
        }
    }
}
