import SwiftUI

private enum ReleaseFilterMode: String, CaseIterable, Identifiable {
    case all = "Все"
    case personal = "По интересам"

    var id: String { rawValue }
}

struct ExploreView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore

    @State private var path = NavigationPath()
    @State private var releaseFilter: ReleaseFilterMode = .all
    @State private var showAllReleases = false

    private var hasPersonalReleases: Bool {
        appState.newReleases.contains(where: \.isPersonal)
    }

    private var visibleReleases: [YMNewRelease] {
        if releaseFilter == .personal && hasPersonalReleases {
            return appState.newReleases.filter(\.isPersonal)
        }
        return appState.newReleases
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { scrollProxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 26) {
                        Color.clear
                            .frame(height: 0)
                            .id("exploreTop")

                        topHeader

                        if appState.isLoadingExplore && appState.newReleases.isEmpty && appState.chartTracks.isEmpty {
                            VStack(spacing: 12) {
                                ProgressView()
                                    .tint(settings.accentColor)
                                Text("Подбираем свежие релизы и тренды...")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.foregroundDim)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 64)
                        } else if let err = appState.exploreError, appState.newReleases.isEmpty && appState.chartTracks.isEmpty {
                            VStack(spacing: 14) {
                                Image(systemName: "wifi.exclamationmark")
                                    .font(.system(size: 36))
                                    .foregroundStyle(Theme.foregroundFaint)
                                Text(err)
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.foregroundDim)
                                    .multilineTextAlignment(.center)
                                Button {
                                    Task { await appState.refreshExplore() }
                                } label: {
                                    Label("Повторить", systemImage: "arrow.clockwise")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(settings.accentForegroundColor)
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 10)
                                        .background(settings.accentColor)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 52)
                        } else {
                            newReleasesSection
                            trendsSection
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 28)
                }
                .aetherBackground(isActive: appState.selectedTab == .explore)
                .toolbar(.hidden, for: .navigationBar)
                .refreshable {
                    await appState.refreshExplore()
                }
                .onChange(of: appState.tabResetCounts[.explore]) { _ in
                    if !path.isEmpty {
                        path = NavigationPath()
                    }
                    withAnimation(.easeOut(duration: 0.24)) {
                        scrollProxy.scrollTo("exploreTop", anchor: .top)
                    }
                }
                .task {
                    if appState.newReleases.isEmpty && appState.chartTracks.isEmpty && !appState.isLoadingExplore {
                        await appState.refreshExplore()
                    }
                }
            }
            .navigationDestination(for: AppRoute.self) { route in
                switch route {
                case .likedTracks:
                    LikedTracksView(path: $path)
                case .playlists:
                    PlaylistsListView(path: $path)
                case .downloads:
                    DownloadsView(path: $path)
                case .likedAlbums:
                    LikedAlbumsView(path: $path)
                case .likedArtists:
                    LikedArtistsView(path: $path)
                case .stats:
                    StatsView(path: $path)
                case .playlist(let playlist):
                    PlaylistDetailView(playlist: playlist, path: $path)
                case .externalPlaylist(let playlist):
                    ExternalPlaylistDetailView(playlist: playlist, path: $path)
                case .album(let id, let title):
                    AlbumDetailView(albumId: id, initialTitle: title, path: $path)
                case .artist(let id, let name):
                    ArtistDetailView(artistId: id, initialName: name, path: $path)
                case .artistTracks(let id, let name):
                    ArtistTracksView(artistId: id, artistName: name, path: $path)
                }
            }
            .sheet(isPresented: $showAllReleases) {
                AllNewReleasesSheet(releases: visibleReleases) { release in
                    showAllReleases = false
                    path.append(AppRoute.album(release.id, release.title))
                }
                .environmentObject(settings)
                .environmentObject(player)
                .preferredColorScheme(.dark)
            }
            .onChange(of: appState.pendingRouteByTab[.explore]) { route in
                guard let route else { return }
                path.append(route)
                appState.pendingRouteByTab[.explore] = nil
            }
        }
    }

    // MARK: - Top Header

    private var topHeader: some View {
        HStack(alignment: .center) {
            Text("Новинки")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.foreground)

            Spacer()

            Button {
                appState.showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.foregroundDim)
                    .frame(width: 36, height: 36)
                    .background(settings.surfaceFill)
                    .overlay(Circle().stroke(settings.surfaceBorder, lineWidth: 0.8))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Настройки")
        }
    }

    // MARK: - Section 1: New Releases (Rounded Square Cards)

    private var newReleasesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Новые релизы")
                        .font(.title3.bold())
                        .foregroundStyle(Theme.foreground)
                    Text(hasPersonalReleases ? "По твоим интересам и свежие дропы" : "Свежие альбомы и синглы")
                        .font(.caption)
                        .foregroundStyle(Theme.foregroundDim)
                }

                Spacer()

                if visibleReleases.count > 4 {
                    Button {
                        showAllReleases = true
                    } label: {
                        HStack(spacing: 3) {
                            Text("Все")
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(settings.accentColor)
                    }
                    .buttonStyle(.plain)
                }
            }

            if hasPersonalReleases {
                HStack(spacing: 8) {
                    ForEach(ReleaseFilterMode.allCases) { mode in
                        let selected = releaseFilter == mode
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            withAnimation(.easeInOut(duration: 0.18)) {
                                releaseFilter = mode
                            }
                        } label: {
                            Text(mode.rawValue)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(selected ? settings.accentForegroundColor : Theme.foregroundDim)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 6)
                                .background(selected ? settings.accentColor : settings.surfaceFill)
                                .overlay(
                                    Capsule().stroke(selected ? Color.clear : settings.surfaceBorder, lineWidth: 0.8)
                                )
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if visibleReleases.isEmpty {
                Text("Новые релизы пока не загрузились - потяни вниз, чтобы обновить.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.foregroundFaint)
                    .padding(.vertical, 12)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(visibleReleases.prefix(24)) { release in
                            releaseCard(release, size: 156)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func releaseCard(_ release: YMNewRelease, size: CGFloat) -> some View {
        Button {
            path.append(AppRoute.album(release.id, release.title))
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topLeading) {
                    CachedAsyncImage(urlString: release.coverURL, cornerRadius: 18, placeholderIcon: "opticaldisc")
                        .frame(width: size, height: size)
                        .overlay(
                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                .stroke(Color.white.opacity(0.10), lineWidth: 0.8)
                        )

                    if release.isPersonal {
                        Text("Для тебя")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(settings.accentForegroundColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(settings.accentColor.opacity(0.94))
                            .clipShape(Capsule())
                            .padding(8)
                    } else if let badge = release.typeBadge {
                        Text(badge)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Color.black.opacity(0.62))
                            .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.6))
                            .clipShape(Capsule())
                            .padding(8)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(release.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                    Text(release.artistNames)
                        .font(.caption)
                        .foregroundStyle(Theme.foregroundDim)
                        .lineLimit(1)
                }
                .frame(width: size, alignment: .leading)
            }
        }
        .buttonStyle(.plain)
    }

    // MARK: - Section 2: Trends / Chart

    private var trendsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Тренды")
                        .font(.title3.bold())
                        .foregroundStyle(Theme.foreground)
                    Text("Топ-чарт прямо сейчас")
                        .font(.caption)
                        .foregroundStyle(Theme.foregroundDim)
                }

                Spacer()

                if !appState.chartTracks.isEmpty {
                    Button {
                        let tracks = appState.chartTracks.map(\.track)
                        Task { await player.play(tracks: tracks, startIndex: 0) }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "play.fill")
                                .font(.caption2.bold())
                            Text("Слушать")
                                .font(.caption.weight(.bold))
                        }
                        .foregroundStyle(settings.accentForegroundColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(settings.accentColor)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            // Region pills (Россия / Мир)
            HStack(spacing: 8) {
                ForEach(YMChartRegion.allCases) { region in
                    let selected = appState.chartRegion == region
                    Button {
                        guard appState.chartRegion != region else { return }
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        Task { await appState.switchChartRegion(region) }
                    } label: {
                        Text(region.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(selected ? settings.accentForegroundColor : Theme.foregroundDim)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(selected ? settings.accentColor : settings.surfaceFill)
                            .overlay(
                                Capsule().stroke(selected ? Color.clear : settings.surfaceBorder, lineWidth: 0.8)
                            )
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if appState.isLoadingExplore && !appState.chartTracks.isEmpty {
                    ProgressView()
                        .scaleEffect(0.75)
                        .tint(settings.accentColor)
                        .padding(.leading, 4)
                }
            }

            if appState.chartTracks.isEmpty {
                Text("Чарт временно недоступен")
                    .font(.subheadline)
                    .foregroundStyle(Theme.foregroundFaint)
                    .padding(.vertical, 16)
            } else {
                let allTracks = appState.chartTracks.map(\.track)
                LazyVStack(spacing: 2) {
                    ForEach(Array(appState.chartTracks.enumerated()), id: \.element.id) { idx, item in
                        HStack(spacing: 4) {
                            chartRankColumn(item)
                                .frame(width: 30)

                            TrackRowView(
                                track: item.track,
                                onTap: {
                                    Task { await player.play(tracks: allTracks, startIndex: idx) }
                                },
                                onOpenArtist: { artist in
                                    path.append(AppRoute.artist(artist.id, artist.name))
                                },
                                onOpenAlbum: { albumId, title in
                                    path.append(AppRoute.album(albumId, title))
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    private func chartRankColumn(_ item: YMChartTrackItem) -> some View {
        VStack(spacing: 2) {
            Text("\(item.position)")
                .font(.system(size: 14, weight: item.position <= 3 ? .heavy : .semibold).monospacedDigit())
                .foregroundStyle(item.position <= 3 ? settings.accentColor : Theme.foregroundDim)

            switch item.progress {
            case "up":
                Image(systemName: "arrowtriangle.up.fill")
                    .font(.system(size: 7))
                    .foregroundStyle(Theme.success)
            case "down":
                Image(systemName: "arrowtriangle.down.fill")
                    .font(.system(size: 7))
                    .foregroundStyle(Theme.danger)
            case "new":
                Text("NEW")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(settings.accentColor)
            default:
                Circle()
                    .fill(Theme.foregroundFaint.opacity(0.55))
                    .frame(width: 3.5, height: 3.5)
            }
        }
    }
}

private struct AllNewReleasesSheet: View {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    let releases: [YMNewRelease]
    let onSelect: (YMNewRelease) -> Void

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(releases) { release in
                        Button {
                            onSelect(release)
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                ZStack(alignment: .topLeading) {
                                    CachedAsyncImage(urlString: release.coverURL, cornerRadius: 18, placeholderIcon: "opticaldisc")
                                        .aspectRatio(1, contentMode: .fit)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 18, style: .continuous)
                                                .stroke(Color.white.opacity(0.10), lineWidth: 0.8)
                                        )

                                    if release.isPersonal {
                                        Text("Для тебя")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(settings.accentForegroundColor)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3.5)
                                            .background(settings.accentColor.opacity(0.94))
                                            .clipShape(Capsule())
                                            .padding(8)
                                    } else if let badge = release.typeBadge {
                                        Text(badge)
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3.5)
                                            .background(Color.black.opacity(0.62))
                                            .clipShape(Capsule())
                                            .padding(8)
                                    }
                                }

                                Text(release.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.foreground)
                                    .lineLimit(1)
                                Text(release.artistNames)
                                    .font(.caption)
                                    .foregroundStyle(Theme.foregroundDim)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
            .aetherBackground()
            .navigationTitle("Новые релизы")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}
