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
                .task {
                    await appState.bootstrap()
                }
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .background || newPhase == .inactive {
                        appState.player.persistSession()
                    } else if newPhase == .active {
                        appState.player.reconcileSleepTimerOnForeground()
                    }
                }
        }
    }
}
