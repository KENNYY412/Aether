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

            ToastOverlayView(message: appState.toastMessage)
        }
        .animation(.easeInOut(duration: 0.22), value: appState.toastMessage)
        .tint(settings.accentColor)
        .fullScreenCover(isPresented: $appState.showFullPlayer, onDismiss: {
            if appState.pendingShowSettings {
                appState.pendingShowSettings = false
                appState.showSettings = true
            }
        }) {
            FullPlayerView()
                .environmentObject(appState)
                .environmentObject(appState.player)
                .environmentObject(appState.settings)
        }
        .sheet(isPresented: $appState.showSettings, onDismiss: {
            if appState.pendingShowOnboarding {
                appState.pendingShowOnboarding = false
                appState.showOnboarding = true
            }
        }) {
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
                    .accessibilityHidden(appState.selectedTab != .home)
                    .zIndex(appState.selectedTab == .home ? 1 : 0)

                ExploreView()
                    .opacity(appState.selectedTab == .explore ? 1 : 0)
                    .allowsHitTesting(appState.selectedTab == .explore)
                    .accessibilityHidden(appState.selectedTab != .explore)
                    .zIndex(appState.selectedTab == .explore ? 1 : 0)

                SearchView()
                    .opacity(appState.selectedTab == .search ? 1 : 0)
                    .allowsHitTesting(appState.selectedTab == .search)
                    .accessibilityHidden(appState.selectedTab != .search)
                    .zIndex(appState.selectedTab == .search ? 1 : 0)

                LibraryView()
                    .opacity(appState.selectedTab == .library ? 1 : 0)
                    .allowsHitTesting(appState.selectedTab == .library)
                    .accessibilityHidden(appState.selectedTab != .library)
                    .zIndex(appState.selectedTab == .library ? 1 : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            if let dl = appState.batchDownloadProgress {
                BatchDownloadBanner(progress: dl) {
                    appState.cancelBatchDownload()
                }
                .padding(.horizontal, 12)
                .padding(.top, 6)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if player.currentTrack != nil {
                MiniPlayerBar()
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                    .padding(.bottom, 6)
                    .background(appState.settings.hasCustomBackground ? Color.black.opacity(0.42) : Theme.background)
            }

            CustomTabBar(selectedTab: $appState.selectedTab, hasCustomBackground: appState.settings.hasCustomBackground) { tab in
                appState.resetTab(tab)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: appState.batchDownloadProgress != nil)
        .onChange(of: appState.selectedTab) { _ in
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        }
        .onAppear {
            if !appState.settings.hasCompletedOnboarding {
                appState.showOnboarding = true
            }
        }
        .fullScreenCover(isPresented: $appState.showOnboarding) {
            OnboardingView {
                appState.settings.hasCompletedOnboarding = true
                appState.showOnboarding = false
            }
            .environmentObject(appState.settings)
        }
        .background(Theme.background.ignoresSafeArea())
    }
}

private struct CustomTabBar: View {
    @Binding var selectedTab: MainTab
    let hasCustomBackground: Bool
    let onReselect: (MainTab) -> Void

    var body: some View {
        HStack(spacing: 0) {
            tabItem(.home, title: "Главная", activeIcon: "house.fill", inactiveIcon: "house")
            tabItem(.explore, title: "Новинки", activeIcon: "flame.fill", inactiveIcon: "flame")
            tabItem(.search, title: "Поиск", activeIcon: "magnifyingglass", inactiveIcon: "magnifyingglass")
            tabItem(.library, title: "Медиатека", activeIcon: "heart.fill", inactiveIcon: "heart")
        }
        .padding(.top, 9)
        .padding(.bottom, 6)
        .background(
            Group {
                if hasCustomBackground {
                    Rectangle()
                        .fill(.ultraThinMaterial)
                        .overlay(Color.black.opacity(0.45))
                } else {
                    Color(hex: 0x050507)
                }
            }
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color.white.opacity(hasCustomBackground ? 0.12 : 0.06))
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

private struct BatchDownloadBanner: View {
    @EnvironmentObject private var settings: SettingsStore
    let progress: BatchDownloadProgress
    let onStop: () -> Void

    private var fraction: Double {
        guard progress.total > 0 else { return 0 }
        return min(1, max(0, Double(progress.completed) / Double(progress.total)))
    }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                ProgressView()
                    .scaleEffect(0.75)
                    .tint(settings.accentColor)

                VStack(alignment: .leading, spacing: 1) {
                    Text("Скачивание: \(progress.label)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                    Text("\(progress.completed) из \(progress.total)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Theme.foregroundDim)
                }

                Spacer(minLength: 8)

                Button {
                    onStop()
                } label: {
                    Text("Стоп")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.danger)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.danger.opacity(0.14))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.1))
                    Capsule()
                        .fill(settings.accentColor)
                        .frame(width: max(4, geo.size.width * fraction))
                        .animation(.easeOut(duration: 0.2), value: fraction)
                }
            }
            .frame(height: 3)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Theme.line, lineWidth: 0.9)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct ToastOverlayView: View {
    let message: String?

    var body: some View {
        if let toast = message {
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
                .allowsHitTesting(false)
                .zIndex(100)
        }
    }
}
