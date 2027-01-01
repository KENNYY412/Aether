import SwiftUI

@main
struct YaMusicLiteApp: App {
    @StateObject private var appState = AppState.shared
    @Environment(\.scenePhase) private var scenePhase

    init() {
        Theme.configureSystemAppearance()
        // Ensure AppState.shared (and AetherPlaybackBridge) is wired even on headless background AppIntent launches
        _ = AppState.shared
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
                .onOpenURL { url in
                    Task { await appState.handleDeepLink(url) }
                }
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .background {
                        appState.player.persistSession()
                        appState.scheduleWidgetSync()
                    } else if newPhase == .inactive {
                        appState.player.persistSession()
                    } else if newPhase == .active {
                        appState.player.reconcileSleepTimerOnForeground()
                        Task { await appState.consumePendingWidgetActionIfAny() }
                    }
                }
        }
    }
}
