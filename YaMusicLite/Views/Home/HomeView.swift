import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore

    @State private var path = NavigationPath()
    @State private var showWaveSettings = false
    @State private var showCustomizeSheet = false
    @State private var optimisticMood: String? = nil

    private var isMyWaveActive: Bool {
        player.isWave
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { scrollProxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 26) {
                        Color.clear
                            .frame(height: 0)
                            .id("homeTop")

                        topHeader

                        let enabledWidgets = settings.homeWidgets.filter(\.isEnabled)
                        if enabledWidgets.isEmpty {
                            VStack(spacing: 12) {
                                Image(systemName: "square.grid.2x2")
                                    .font(.system(size: 36))
                                    .foregroundStyle(Theme.foregroundFaint)
                                Text("Все виджеты скрыты")
                                    .font(.headline)
                                    .foregroundStyle(Theme.foreground)
                                Text("Включи нужные блоки, чтобы настроить Главную под себя.")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.foregroundDim)
                                    .multilineTextAlignment(.center)
                                Button {
                                    showCustomizeSheet = true
                                } label: {
                                    Text("Настроить главный экран")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(settings.accentForegroundColor)
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 10)
                                        .background(settings.accentColor)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .padding(.top, 4)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 48)
                        } else {
                            ForEach(enabledWidgets) { widget in
                                widgetView(for: widget.kind)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 28)
                }
                .aetherBackground(isActive: appState.selectedTab == .home)
                .toolbar(.hidden, for: .navigationBar)
                .refreshable {
                    await appState.refreshHome()
                    await appState.refreshLibrary()
                }
                .onChange(of: appState.tabResetCounts[.home]) { _ in
                    if !path.isEmpty {
                        path = NavigationPath()
                    }
                    withAnimation(.easeOut(duration: 0.24)) {
                        scrollProxy.scrollTo("homeTop", anchor: .top)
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
            .sheet(isPresented: $showWaveSettings) {
                WaveSettingsSheet(info: appState.stationInfo)
                    .environmentObject(appState)
                    .environmentObject(player)
                    .environmentObject(settings)
            }
            .sheet(isPresented: $showCustomizeSheet) {
                HomeCustomizeSheet()
                    .environmentObject(settings)
            }
            .onChange(of: appState.pendingRouteByTab[.home]) { route in
                guard let route else { return }
                path.append(route)
                appState.pendingRouteByTab[.home] = nil
            }
        }
    }

    // MARK: - Minimal Top Header

    private var topHeader: some View {
        HStack(alignment: .center) {
            Text("Главная")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(Theme.foreground)

            Spacer()

            HStack(spacing: 10) {
                Button {
                    showCustomizeSheet = true
                } label: {
                    Image(systemName: "square.grid.2x2")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.foregroundDim)
                        .frame(width: 36, height: 36)
                        .background(Theme.surface)
                        .overlay(Circle().stroke(Theme.line, lineWidth: 0.8))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Настроить главный экран")

                Button {
                    appState.showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Theme.foregroundDim)
                        .frame(width: 36, height: 36)
                        .background(Theme.surface)
                        .overlay(Circle().stroke(Theme.line, lineWidth: 0.8))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Настройки")
            }
        }
    }

    // MARK: - Modular Widget Router

    @ViewBuilder
    private func widgetView(for kind: HomeWidgetKind) -> some View {
        switch kind {
        case .myWave:
            myWaveSection
        case .quickAccess:
            quickAccessGridSection
        case .wavePresets:
            if !appState.wheelItems.isEmpty {
                wheelSection
            }
        case .stations:
            if !appState.stations.isEmpty {
                stationsSection
            }
        case .recentTracks:
            recentTracksSection
        case .playlists:
            if !appState.visiblePlaylists.isEmpty {
                playlistsShelfSection
            }
        }
    }

    // MARK: - 1. My Wave Widget (All mashiro controls + selectable visualizer)

    private var myWaveSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            WaveVisualizerView(
                style: settings.waveVisualStyle,
                accentColor: settings.accentColor,
                accentForegroundColor: settings.accentForegroundColor,
                activeTitle: (player.isWave || player.isStartingWave) ? player.stationName : "Моя волна",
                subtitle: player.isStartingWave ? "Подбираем свежие треки..." : waveSubtitle,
                isWavePlaying: isMyWaveActive && player.isPlaying,
                isLoading: player.isStartingWave || (isMyWaveActive && player.isLoadingTrack),
                isVisible: appState.selectedTab == .home
                    && path.isEmpty
                    && !appState.showFullPlayer
                    && !appState.showSettings
                    && !showWaveSettings
                    && !showCustomizeSheet
                    && !appState.showOnboarding,
                onPlayToggle: {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    if player.isStartingWave { return }
                    if isMyWaveActive && player.currentTrack != nil {
                        player.togglePlayPause()
                    } else {
                        Task {
                            await player.startWave(
                                station: YandexAPIClient.defaultStation,
                                name: "Моя волна"
                            )
                        }
                    }
                },
                onOpenSettings: {
                    showWaveSettings = true
                }
            )

            // Quick mood pills (like Screenshot #5) with instant optimistic selection
            let moods = appState.stationInfo?.moods ?? YMStationInfo.defaultMoodOptions
            let currentMood = optimisticMood ?? appState.stationInfo?.moodEnergy ?? "all"

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(moods) { mood in
                        let isSelected = mood.value == currentMood
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            optimisticMood = mood.value
                            Task {
                                _ = await appState.updateWaveSettings(
                                    moodEnergy: mood.value,
                                    diversity: appState.stationInfo?.diversity,
                                    language: appState.stationInfo?.language
                                )
                                if optimisticMood == mood.value {
                                    optimisticMood = nil
                                }
                            }
                        } label: {
                            Text(mood.name)
                                .font(.caption.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? Color.white : Theme.foregroundDim)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(isSelected ? Theme.elevated : Theme.surface)
                                .overlay(
                                    Capsule().stroke(isSelected ? settings.accentColor.opacity(0.65) : Theme.line, lineWidth: isSelected ? 1.1 : 0.8)
                                )
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    // Mashiro-style quick diversity & language pills via settings sheet
                    Button {
                        showWaveSettings = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "slider.horizontal.3")
                            Text("Все фильтры")
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(settings.accentColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Theme.surface)
                        .overlay(Capsule().stroke(settings.accentColor.opacity(0.35), lineWidth: 0.8))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }

            // Mashiro-style quick wave preset chips (from /wheel/new wave seeds)
            let waveSeeds = appState.wheelItems.filter { $0.kind == "wave" }
            if !waveSeeds.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Button {
                            Task {
                                await player.startWave(station: YandexAPIClient.defaultStation, name: "Моя волна")
                            }
                        } label: {
                            let active = player.isWave && player.stationId == YandexAPIClient.defaultStation
                            Text("Моя волна")
                                .font(.caption.weight(active ? .bold : .medium))
                                .foregroundStyle(active ? settings.accentForegroundColor : Theme.foreground)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(active ? settings.accentColor : Theme.surface2)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        ForEach(waveSeeds.prefix(8)) { item in
                            let sid = item.station ?? item.id
                            let active = player.isWave && player.stationId == sid
                            Button {
                                Task { await player.startWave(station: sid, name: item.name) }
                            } label: {
                                Text(item.name)
                                    .font(.caption.weight(active ? .bold : .medium))
                                    .foregroundStyle(active ? settings.accentForegroundColor : Theme.foreground)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(active ? settings.accentColor : Theme.surface2)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var waveSubtitle: String {
        if isMyWaveActive, let current = player.currentTrack {
            return "\(current.title) - \(current.artistNames)"
        }
        return "Поток под твой вкус"
    }

    // MARK: - 2. Quick Access 2x2 Grid (Spotify / Screenshot #7)

    private var quickAccessGridSection: some View {
        let topPlaylists = Array(appState.visiblePlaylists.prefix(3))
        let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

        return LazyVGrid(columns: cols, spacing: 10) {
            // Liked tracks tile -> switches straight to Favorites-first Library tab
            Button {
                appState.selectedTab = .library
                appState.resetTab(.library)
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(settings.accentColor.opacity(0.2))
                            .frame(width: 44, height: 44)
                        Image(systemName: "heart.fill")
                            .font(.subheadline)
                            .foregroundStyle(settings.accentColor)
                    }
                    Text("Мне нравится")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                }
                .padding(6)
                .frame(height: 56)
                .background(Theme.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Theme.line, lineWidth: 0.8)
                )
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)

            ForEach(topPlaylists) { playlist in
                Button {
                    path.append(AppRoute.playlist(playlist))
                } label: {
                    HStack(spacing: 10) {
                        CachedAsyncImage(urlString: playlist.coverURL, cornerRadius: 8, placeholderIcon: "music.note.list")
                            .frame(width: 44, height: 44)
                        Text(playlist.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.foreground)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                    }
                    .padding(6)
                    .frame(height: 56)
                    .background(Theme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Theme.line, lineWidth: 0.8)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - 3. Editorial Carousel ("Для тебя")

    @ViewBuilder
    private var wheelSection: some View {
        let nonWave = appState.wheelItems.filter { $0.kind != "wave" }
        if !nonWave.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeaderView(title: "Для тебя")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(nonWave) { item in
                            Button {
                                handleWheelTap(item)
                            } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    CachedAsyncImage(urlString: item.coverURL, cornerRadius: 14)
                                        .frame(width: 140, height: 140)
                                    Text(item.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(Theme.foreground)
                                        .lineLimit(1)
                                    if let desc = item.description, !desc.isEmpty {
                                        Text(desc)
                                            .font(.caption)
                                            .foregroundStyle(Theme.foregroundDim)
                                            .lineLimit(1)
                                    }
                                }
                                .frame(width: 140, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func handleWheelTap(_ item: YMWheelItem) {
        switch item.kind {
        case "wave":
            let targetStation = item.station ?? YandexAPIClient.defaultStation
            Task { await player.startWave(station: targetStation, name: item.name) }
        case "album":
            path.append(AppRoute.album(item.id, item.name))
        case "artist":
            path.append(AppRoute.artist(item.id, item.name))
        default:
            break
        }
    }

    // MARK: - 4. Stations Widget

    private var stationsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderView(title: "Станции")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(appState.stations.prefix(14)) { st in
                        let isActive = player.isWave && player.stationId == st.id
                        Button {
                            Task { await player.startWave(station: st.id, name: st.name) }
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Color(hexString: st.colorHex) ?? settings.accentColor)
                                    .frame(width: 9, height: 9)
                                Text(st.name)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(isActive ? settings.accentColor : Theme.foreground)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(Theme.surface)
                            .overlay(
                                Capsule().stroke(isActive ? settings.accentColor : Theme.line, lineWidth: 0.9)
                            )
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - 5. Recent Tracks (Borderless OLED list)

    private var recentTracksSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeaderView(title: "Недавние")

            if player.recentTracks.isEmpty {
                Text("Здесь появятся треки, которые ты недавно слушал")
                    .font(.subheadline)
                    .foregroundStyle(Theme.foregroundFaint)
                    .padding(.vertical, 16)
            } else {
                LazyVStack(spacing: 2) {
                    ForEach(Array(player.recentTracks.prefix(12).enumerated()), id: \.element.id) { idx, track in
                        TrackRowView(
                            track: track,
                            onTap: {
                                Task {
                                    await player.play(tracks: Array(player.recentTracks.prefix(12)), startIndex: idx)
                                }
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

    // MARK: - 6. Playlists Shelf Widget

    private var playlistsShelfSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeaderView(title: "Мои плейлисты")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(appState.visiblePlaylists.prefix(12)) { playlist in
                        Button {
                            path.append(AppRoute.playlist(playlist))
                        } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                CachedAsyncImage(urlString: playlist.coverURL, cornerRadius: 14, placeholderIcon: "music.note.list")
                                    .frame(width: 132, height: 132)
                                Text(playlist.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.foreground)
                                    .lineLimit(1)
                                let c = Int(playlist.trackCount)
                                Text("\(c) \(YMTimeFormat.plural(c, one: "трек", few: "трека", many: "треков"))")
                                    .font(.caption)
                                    .foregroundStyle(Theme.foregroundDim)
                            }
                            .frame(width: 132, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }
}
