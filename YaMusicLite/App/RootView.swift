import SwiftUI

struct RootView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        ZStack(alignment: .top) {
            Theme.background.ignoresSafeArea()

            if appState.isCheckingSession && !appState.isAuthenticated {
                VStack(spacing: 16) {
                    Image(systemName: "waveform.circle.fill")
                        .font(.system(size: 56))
                        .foregroundStyle(settings.accentColor)
                    ProgressView()
                        .tint(settings.accentColor)
                    Text("Загрузка медиатеки...")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if appState.isAuthenticated {
                MainTabScaffold()
            } else {
                AuthView()
            }

            if let toast = appState.toastMessage {
                Text(toast)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.foreground)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(Theme.elevated)
                    .overlay(
                        Capsule()
                            .stroke(Theme.line, lineWidth: 1)
                    )
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.55), radius: 12, y: 4)
                    .padding(.top, 12)
                    .padding(.horizontal, 20)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(100)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: appState.toastMessage)
        .tint(settings.accentColor)
        .fullScreenCover(isPresented: $appState.showFullPlayer) {
            FullPlayerView()
                .environmentObject(appState)
                .environmentObject(appState.player)
                .environmentObject(appState.settings)
        }
        .sheet(isPresented: $appState.showSettings) {
            SettingsView()
                .environmentObject(appState)
                .environmentObject(appState.player)
                .environmentObject(appState.settings)
                .preferredColorScheme(.dark)
                .tint(settings.accentColor)
        }
        .sheet(item: $appState.trackForPlaylistSheet) { track in
            AddToPlaylistSheetView(track: track)
                .environmentObject(appState)
                .environmentObject(appState.settings)
        }
    }
}

private struct MainTabScaffold: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HomeView()
                    .opacity(appState.selectedTab == .home ? 1 : 0)
                    .allowsHitTesting(appState.selectedTab == .home)
                    .zIndex(appState.selectedTab == .home ? 1 : 0)

                SearchView()
                    .opacity(appState.selectedTab == .search ? 1 : 0)
                    .allowsHitTesting(appState.selectedTab == .search)
                    .zIndex(appState.selectedTab == .search ? 1 : 0)

                LibraryView()
                    .opacity(appState.selectedTab == .library ? 1 : 0)
                    .allowsHitTesting(appState.selectedTab == .library)
                    .zIndex(appState.selectedTab == .library ? 1 : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if player.currentTrack != nil {
                MiniPlayerBar()
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                    .padding(.bottom, 6)
                    .background(Theme.background)
            }

            CustomTabBar(selectedTab: $appState.selectedTab) { tab in
                appState.resetTab(tab)
            }
        }
        .background(Theme.background.ignoresSafeArea())
    }
}

private struct CustomTabBar: View {
    @Binding var selectedTab: MainTab
    let onReselect: (MainTab) -> Void

    var body: some View {
        HStack(spacing: 0) {
            tabItem(.home, title: "Главная", activeIcon: "house.fill", inactiveIcon: "house")
            tabItem(.search, title: "Поиск", activeIcon: "magnifyingglass", inactiveIcon: "magnifyingglass")
            tabItem(.library, title: "Медиатека", activeIcon: "heart.fill", inactiveIcon: "heart")
        }
        .padding(.top, 9)
        .padding(.bottom, 6)
        .background(
            Color(hex: 0x050507)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Color.white.opacity(0.06))
                        .frame(height: 0.6)
                }
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func tabItem(_ tab: MainTab, title: String, activeIcon: String, inactiveIcon: String) -> some View {
        let isSelected = selectedTab == tab
        return Button {
            if selectedTab == tab {
                onReselect(tab)
            } else {
                selectedTab = tab
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: isSelected ? activeIcon : inactiveIcon)
                    .font(.system(size: 20, weight: isSelected ? .semibold : .regular))
                Text(title)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
            }
            .foregroundStyle(isSelected ? Color.white : Theme.foregroundFaint)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
