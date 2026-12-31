import SwiftUI

private enum SearchMode: String, CaseIterable, Identifiable {
    case yandex = "Яндекс Музыка"
    case external = "SoundCloud + YouTube"

    var id: String { rawValue }
}

private enum SearchFilter: String, CaseIterable, Identifiable {
    case all = "Все"
    case tracks = "Треки"
    case albums = "Альбомы"
    case artists = "Артисты"
    case playlists = "Плейлисты"

    var id: String { rawValue }
}

struct SearchView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore

    @State private var path = NavigationPath()
    @State private var query = ""
    @State private var mode: SearchMode = .yandex
    @State private var filter: SearchFilter = .all
    @State private var externalFilter: ExternalAudioService.SourceFilter = .all

    @State private var result: YMSearchResult = .empty
    @State private var externalBundle = ExternalAudioService.SearchBundle(soundcloud: [], youtube: [])
    @State private var suggestions: [String] = []
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var searchTask: Task<Void, Never>?
    @State private var lastDispatchedSearchKey: String = ""
    @State private var searchHistory: [String] = UserDefaults.standard.stringArray(forKey: "aether_search_history_v1") ?? []
    @FocusState private var isSearchFocused: Bool

    private var visibleExternalTracks: [YMTrack] {
        switch externalFilter {
        case .all: return externalBundle.all
        case .soundcloud: return externalBundle.soundcloud
        case .youtube: return externalBundle.youtube
        }
    }

    private var visibleExternalPlaylists: [YMExternalPlaylist] {
        switch externalFilter {
        case .all: return externalBundle.allPlaylists
        case .soundcloud: return externalBundle.soundcloudPlaylists
        case .youtube: return externalBundle.youtubePlaylists
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                HStack(alignment: .center) {
                    Text("Поиск")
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
                            .background(Theme.surface)
                            .overlay(Circle().stroke(Theme.line, lineWidth: 0.8))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Настройки")
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 10)
                .contentShape(Rectangle())
                .simultaneousGesture(TapGesture().onEnded { dismissKeyboard() })

                searchBar
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)

                Picker("Источник поиска", selection: $mode) {
                    ForEach(SearchMode.allCases) { item in
                        Text(item.rawValue).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)

                if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if mode == .yandex {
                        filterChips
                            .padding(.bottom, 8)
                    } else {
                        externalFilterChips
                            .padding(.bottom, 8)
                    }
                }

                ScrollViewReader { scrollProxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            Color.clear
                                .frame(height: 0)
                                .id("searchTop")

                            if isSearching {
                            HStack(spacing: 10) {
                                ProgressView().tint(settings.accentColor)
                                Text(mode == .yandex ? "Ищем в Яндекс Музыке..." : "Ищем на SoundCloud и YouTube...")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.foregroundDim)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                        } else if let errorMessage {
                            VStack(spacing: 12) {
                                Text(errorMessage)
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.danger)
                                    .multilineTextAlignment(.center)
                                Button {
                                    scheduleDebouncedSearch(for: query, immediate: true)
                                } label: {
                                    Label("Повторить", systemImage: "arrow.clockwise")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(settings.accentColor)
                                }
                                .buttonStyle(.plain)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                        } else if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            emptyQueryView
                        } else if mode == .external {
                            externalResultsContent
                        } else if result.isEmpty {
                            if !suggestions.isEmpty {
                                suggestionsRow
                            }
                            VStack(spacing: 12) {
                                Image(systemName: "magnifyingglass")
                                    .font(.largeTitle)
                                    .foregroundStyle(Theme.foregroundFaint)
                                Text("В Яндекс Музыке ничего не найдено")
                                    .font(.headline)
                                    .foregroundStyle(Theme.foreground)
                                Text("Если трек удалён с Яндекса, попробуй внешний поиск")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.foregroundDim)
                                    .multilineTextAlignment(.center)

                                Button {
                                    mode = .external
                                } label: {
                                    Label("Искать на SoundCloud и YouTube", systemImage: "globe")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(settings.accentForegroundColor)
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                        .background(settings.accentColor)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .padding(.top, 4)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 48)
                        } else {
                            if !suggestions.isEmpty && filter == .all {
                                suggestionsRow
                            }
                            if isFilteredEmpty {
                                Text("В разделе «\(filter.rawValue)» ничего не найдено")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.foregroundDim)
                                    .frame(maxWidth: .infinity)
                                    .padding(.top, 48)
                            } else {
                                resultsContent
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity, minHeight: 360, alignment: .top)
                    .contentShape(Rectangle())
                    }
                    .scrollDismissesKeyboard(.immediately)
                    .simultaneousGesture(TapGesture().onEnded { dismissKeyboard() })
                    .onChange(of: appState.tabResetCounts[.search]) { _ in
                        if !path.isEmpty {
                            path = NavigationPath()
                        }
                        withAnimation(.easeOut(duration: 0.24)) {
                            scrollProxy.scrollTo("searchTop", anchor: .top)
                        }
                    }
                    .onChange(of: appState.pendingRouteByTab[.search]) { route in
                        guard let route else { return }
                        path.append(route)
                        appState.pendingRouteByTab[.search] = nil
                    }
                    .onChange(of: appState.pendingExternalSearchQuery) { pending in
                        guard let pending, !pending.isEmpty else { return }
                        if !path.isEmpty {
                            path = NavigationPath()
                        }
                        let modeWillChange = (mode != .external)
                        mode = .external
                        query = pending
                        appState.pendingExternalSearchQuery = nil
                        if !modeWillChange {
                            scheduleDebouncedSearch(for: pending, immediate: true)
                        }
                    }
                }
            }
            .aetherBackground(isActive: appState.selectedTab == .search)
            .toolbar(.hidden, for: .navigationBar)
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
        }
        .onChange(of: query) { newQuery in
            scheduleDebouncedSearch(for: newQuery)
        }
        .onChange(of: mode) { _ in
            dismissKeyboard()
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                scheduleDebouncedSearch(for: query, immediate: true)
            }
        }
        .onChange(of: filter) { _ in
            dismissKeyboard()
        }
        .onChange(of: externalFilter) { _ in
            dismissKeyboard()
        }
    }

    private func dismissKeyboard() {
        if isSearchFocused {
            isSearchFocused = false
        }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.foregroundFaint)

            TextField(
                mode == .yandex ? "Треки, артисты, альбомы, плейлисты" : "Найти удалённый трек (SC / YT)",
                text: $query
            )
            .focused($isSearchFocused)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .submitLabel(.search)
            .foregroundStyle(Theme.foreground)
            .onSubmit {
                dismissKeyboard()
                scheduleDebouncedSearch(for: query, immediate: true)
            }

            if !query.isEmpty {
                Button {
                    query = ""
                    result = .empty
                    externalBundle = ExternalAudioService.SearchBundle(soundcloud: [], youtube: [])
                    suggestions = []
                    errorMessage = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.foregroundFaint)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous)
                .stroke(Theme.line, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
    }

    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(SearchFilter.allCases) { item in
                    let isSelected = filter == item
                    Button {
                        filter = item
                    } label: {
                        Text(item.rawValue)
                            .font(.caption.weight(isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? settings.accentForegroundColor : Theme.foreground)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(isSelected ? settings.accentColor : Theme.surface)
                            .overlay(
                                Capsule().stroke(isSelected ? Color.clear : Theme.line, lineWidth: 1)
                            )
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var externalFilterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ExternalAudioService.SourceFilter.allCases) { item in
                    let isSelected = externalFilter == item
                    let count: Int = {
                        switch item {
                        case .all: return externalBundle.all.count + externalBundle.allPlaylists.count
                        case .soundcloud: return externalBundle.soundcloud.count + externalBundle.soundcloudPlaylists.count
                        case .youtube: return externalBundle.youtube.count + externalBundle.youtubePlaylists.count
                        }
                    }()
                    Button {
                        externalFilter = item
                    } label: {
                        Text(count > 0 ? "\(item.rawValue) (\(count))" : item.rawValue)
                            .font(.caption.weight(isSelected ? .bold : .medium))
                            .foregroundStyle(isSelected ? settings.accentForegroundColor : Theme.foreground)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(isSelected ? settings.accentColor : Theme.surface)
                            .overlay(
                                Capsule().stroke(isSelected ? Color.clear : Theme.line, lineWidth: 1)
                            )
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private var suggestionsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(suggestions, id: \.self) { text in
                    Button {
                        dismissKeyboard()
                        query = text
                        scheduleDebouncedSearch(for: text, immediate: true)
                    } label: {
                        Text(text)
                            .font(.caption)
                            .foregroundStyle(Theme.foregroundDim)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Theme.surface2)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var emptyQueryView: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !searchHistory.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Недавние запросы")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.foreground)
                        Spacer()
                        Button("Очистить") {
                            clearHistory()
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(settings.accentColor)
                    }

                    VStack(spacing: 4) {
                        ForEach(searchHistory, id: \.self) { item in
                            HStack(spacing: 10) {
                                Button {
                                    query = item
                                    scheduleDebouncedSearch(for: item, immediate: true)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "clock.arrow.circlepath")
                                            .font(.caption)
                                            .foregroundStyle(Theme.foregroundFaint)
                                        Text(item)
                                            .font(.subheadline)
                                            .foregroundStyle(Theme.foreground)
                                            .lineLimit(1)
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    removeHistoryItem(item)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Theme.foregroundFaint)
                                        .frame(width: 28, height: 28)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.vertical, 6)
                            .padding(.horizontal, 10)
                            .background(Theme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                        }
                    }
                }
                .padding(.top, 8)
            }

            VStack(spacing: 10) {
                Image(systemName: mode == .yandex ? "music.quarternote.3" : "globe")
                    .font(.system(size: 36))
                    .foregroundStyle(Theme.foregroundFaint)
                Text(mode == .yandex ? "Начни вводить запрос" : "Поиск удалённых треков")
                    .font(.headline)
                    .foregroundStyle(Theme.foreground)
                Text(
                    mode == .yandex
                        ? "Поиск по трекам, альбомам, артистам и плейлистам"
                        : "Параллельный поиск по SoundCloud и YouTube"
                )
                .font(.subheadline)
                .foregroundStyle(Theme.foregroundDim)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, searchHistory.isEmpty ? 52 : 16)
        }
    }

    private func recordHistory(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return }
        var updated = searchHistory.filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
        updated.insert(trimmed, at: 0)
        searchHistory = Array(updated.prefix(12))
        UserDefaults.standard.set(searchHistory, forKey: "aether_search_history_v1")
    }

    private func removeHistoryItem(_ item: String) {
        searchHistory.removeAll { $0 == item }
        UserDefaults.standard.set(searchHistory, forKey: "aether_search_history_v1")
    }

    private func clearHistory() {
        searchHistory = []
        UserDefaults.standard.removeObject(forKey: "aether_search_history_v1")
    }

    @ViewBuilder
    private var externalResultsContent: some View {
        if visibleExternalTracks.isEmpty && visibleExternalPlaylists.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "waveform.slash")
                    .font(.largeTitle)
                    .foregroundStyle(Theme.foregroundFaint)
                Text("На SoundCloud и YouTube ничего не найдено")
                    .font(.headline)
                    .foregroundStyle(Theme.foreground)
                    .multilineTextAlignment(.center)
                Text("Попробуй уточнить запрос или включить VPN, если провайдер режет доступ")
                    .font(.subheadline)
                    .foregroundStyle(Theme.foregroundDim)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 52)
        } else {
            if !visibleExternalPlaylists.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeaderView(title: "Плейлисты")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(visibleExternalPlaylists) { pl in
                                let isYT = pl.id.hasPrefix("yt_pl:")
                                let badgeColor = isYT ? Color(hex: 0xFF5A5F) : Color(hex: 0xFF7A29)
                                Button {
                                    path.append(AppRoute.externalPlaylist(pl))
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        ZStack(alignment: .topLeading) {
                                            CachedAsyncImage(urlString: pl.coverURL, cornerRadius: 12, placeholderIcon: "music.note.list")
                                                .frame(width: 132, height: 132)

                                            Text(pl.source)
                                                .font(.system(size: 9, weight: .bold))
                                                .foregroundStyle(Color.white)
                                                .padding(.horizontal, 6)
                                                .padding(.vertical, 3)
                                                .background(badgeColor.opacity(0.9))
                                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                                .padding(6)
                                        }

                                        Text(pl.title)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Theme.foreground)
                                            .lineLimit(1)
                                            .frame(width: 132, alignment: .leading)

                                        Text("\(pl.trackCount) \(YMTimeFormat.plural(pl.trackCount, one: "трек", few: "трека", many: "треков")) · \(pl.author)")
                                            .font(.caption2)
                                            .foregroundStyle(Theme.foregroundDim)
                                            .lineLimit(1)
                                            .frame(width: 132, alignment: .leading)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            if !visibleExternalTracks.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    if !visibleExternalPlaylists.isEmpty {
                        SectionHeaderView(title: "Треки")
                    }
                    LazyVStack(spacing: 2) {
                        ForEach(Array(visibleExternalTracks.enumerated()), id: \.offset) { idx, track in
                            TrackRowView(
                                track: track,
                                onTap: {
                                    Task { await player.play(tracks: visibleExternalTracks, startIndex: idx) }
                                },
                                onOpenArtist: { artist in
                                    path.append(AppRoute.artist(artist.id, artist.name))
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var resultsContent: some View {
        // Tracks
        if (filter == .all || filter == .tracks) && !result.tracks.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderView(title: "Треки")
                let visibleTracks = filter == .all ? Array(result.tracks.prefix(8)) : result.tracks
                LazyVStack(spacing: 2) {
                    ForEach(Array(visibleTracks.enumerated()), id: \.offset) { idx, track in
                        TrackRowView(
                            track: track,
                            onTap: {
                                Task { await player.play(tracks: result.tracks, startIndex: idx) }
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

        // Artists
        if (filter == .all || filter == .artists) && !result.artists.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeaderView(title: "Артисты")
                if filter == .all {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(result.artists) { artist in
                                Button {
                                    path.append(AppRoute.artist(artist.id, artist.name))
                                } label: {
                                    VStack(spacing: 8) {
                                        CachedAsyncImage(urlString: artist.coverURL, cornerRadius: 42, placeholderIcon: "person.fill")
                                            .frame(width: 84, height: 84)
                                        Text(artist.name)
                                            .font(.caption.weight(.medium))
                                            .foregroundStyle(Theme.foreground)
                                            .lineLimit(1)
                                            .frame(width: 88)
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                } else {
                    LazyVStack(spacing: 6) {
                        ForEach(result.artists) { artist in
                            Button {
                                path.append(AppRoute.artist(artist.id, artist.name))
                            } label: {
                                HStack(spacing: 12) {
                                    CachedAsyncImage(urlString: artist.coverURL, cornerRadius: 24, placeholderIcon: "person.fill")
                                        .frame(width: 48, height: 48)
                                    Text(artist.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Theme.foreground)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundStyle(Theme.foregroundFaint)
                                }
                                .padding(10)
                                .background(Theme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }

        // Albums
        if (filter == .all || filter == .albums) && !result.albums.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeaderView(title: "Альбомы")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                    ForEach(filter == .all ? Array(result.albums.prefix(6)) : result.albums) { album in
                        Button {
                            path.append(AppRoute.album(album.id, album.title))
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                CachedAsyncImage(urlString: album.coverURL, cornerRadius: 10)
                                    .aspectRatio(1, contentMode: .fit)
                                Text(album.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.foreground)
                                    .lineLimit(1)
                                Text(albumSubtitle(album))
                                    .font(.caption)
                                    .foregroundStyle(Theme.foregroundDim)
                                    .lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        // Playlists
        if (filter == .all || filter == .playlists) && !result.playlists.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeaderView(title: "Плейлисты")
                LazyVStack(spacing: 6) {
                    ForEach(filter == .all ? Array(result.playlists.prefix(6)) : result.playlists) { playlist in
                        Button {
                            path.append(AppRoute.playlist(playlist))
                        } label: {
                            HStack(spacing: 12) {
                                CachedAsyncImage(urlString: playlist.coverURL, cornerRadius: 8, placeholderIcon: "music.note.list")
                                    .frame(width: 48, height: 48)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(playlist.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(Theme.foreground)
                                        .lineLimit(1)
                                    let c = Int(playlist.trackCount)
                                    Text("\(c) \(YMTimeFormat.plural(c, one: "трек", few: "трека", many: "треков"))")
                                        .font(.caption)
                                        .foregroundStyle(Theme.foregroundDim)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(Theme.foregroundFaint)
                            }
                            .padding(10)
                            .background(Theme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var isFilteredEmpty: Bool {
        switch filter {
        case .all: return result.isEmpty
        case .tracks: return result.tracks.isEmpty
        case .albums: return result.albums.isEmpty
        case .artists: return result.artists.isEmpty
        case .playlists: return result.playlists.isEmpty
        }
    }

    private func albumSubtitle(_ album: YMAlbumBrief) -> String {
        var parts: [String] = []
        if let artist = album.artistNames, !artist.isEmpty { parts.append(artist) }
        if let year = album.year, year > 0 { parts.append(String(year)) }
        return parts.isEmpty ? "Альбом" : parts.joined(separator: " - ")
    }

    private func scheduleDebouncedSearch(for rawText: String, immediate: Bool = false) {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchTask?.cancel()
            lastDispatchedSearchKey = ""
            isSearching = false
            result = .empty
            externalBundle = ExternalAudioService.SearchBundle(soundcloud: [], youtube: [])
            suggestions = []
            errorMessage = nil
            return
        }

        let currentMode = mode
        let key = "\(currentMode.rawValue)|\(trimmed)"
        if !immediate && key == lastDispatchedSearchKey {
            return
        }

        searchTask?.cancel()
        lastDispatchedSearchKey = key
        searchTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            guard !Task.isCancelled else { return }
            isSearching = true
            errorMessage = nil

            if currentMode == .external {
                let bundle = await ExternalAudioService.shared.search(query: trimmed)
                guard !Task.isCancelled else { return }
                externalBundle = bundle
                isSearching = false
                if !bundle.isEmpty { recordHistory(trimmed) }
                return
            }

            do {
                async let searchReq = appState.api.search(query: trimmed)
                async let suggestReq = try? appState.api.searchSuggest(part: trimmed)
                let (res, sugg) = try await (searchReq, suggestReq)
                guard !Task.isCancelled else { return }
                result = res
                suggestions = sugg ?? []
                isSearching = false
                if !res.isEmpty { recordHistory(trimmed) }
            } catch {
                guard !Task.isCancelled else { return }
                isSearching = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
