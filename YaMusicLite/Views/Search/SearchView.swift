import SwiftUI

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
    @State private var filter: SearchFilter = .all
    @State private var result: YMSearchResult = .empty
    @State private var suggestions: [String] = []
    @State private var isSearching = false
    @State private var errorMessage: String?
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                searchBar
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 10)

                if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    filterChips
                        .padding(.bottom, 8)
                }

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if isSearching {
                            HStack(spacing: 10) {
                                ProgressView().tint(settings.accentColor)
                                Text("Ищем...")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.foregroundDim)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                        } else if let errorMessage {
                            Text(errorMessage)
                                .font(.subheadline)
                                .foregroundStyle(Theme.danger)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 40)
                        } else if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            emptyQueryView
                        } else if result.isEmpty {
                            if !suggestions.isEmpty {
                                suggestionsRow
                            }
                            VStack(spacing: 10) {
                                Image(systemName: "magnifyingglass")
                                    .font(.largeTitle)
                                    .foregroundStyle(Theme.foregroundFaint)
                                Text("Ничего не найдено")
                                    .font(.headline)
                                    .foregroundStyle(Theme.foreground)
                                Text("Попробуйте другой запрос")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.foregroundDim)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 56)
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
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Поиск")
            .navigationDestination(for: AppRoute.self) { route in
                switch route {
                case .likedTracks:
                    LikedTracksView(path: $path)
                case .playlist(let playlist):
                    PlaylistDetailView(playlist: playlist, path: $path)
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
    }

    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Theme.foregroundFaint)

            TextField("Треки, артисты, альбомы, плейлисты", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .foregroundStyle(Theme.foreground)
                .onSubmit {
                    scheduleDebouncedSearch(for: query, immediate: true)
                }

            if !query.isEmpty {
                Button {
                    query = ""
                    result = .empty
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

    private var suggestionsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(suggestions, id: \.self) { text in
                    Button {
                        query = text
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
        VStack(spacing: 12) {
            Image(systemName: "music.quarternote.3")
                .font(.system(size: 40))
                .foregroundStyle(Theme.foregroundFaint)
            Text("Начните вводить запрос")
                .font(.headline)
                .foregroundStyle(Theme.foreground)
            Text("Поиск работает по трекам, альбомам, артистам и плейлистам Яндекс Музыки")
                .font(.subheadline)
                .foregroundStyle(Theme.foregroundDim)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 64)
    }

    @ViewBuilder
    private var resultsContent: some View {
        // Tracks
        if (filter == .all || filter == .tracks) && !result.tracks.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderView(title: "Треки")
                let visibleTracks = filter == .all ? Array(result.tracks.prefix(8)) : result.tracks
                LazyVStack(spacing: 2) {
                    ForEach(Array(visibleTracks.enumerated()), id: \.element.id) { idx, track in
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
                                    Text("\(playlist.trackCount) треков")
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
        searchTask?.cancel()
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            isSearching = false
            result = .empty
            suggestions = []
            errorMessage = nil
            return
        }

        searchTask = Task {
            if !immediate {
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            guard !Task.isCancelled else { return }
            isSearching = true
            errorMessage = nil
            do {
                async let searchReq = appState.api.search(query: trimmed)
                async let suggestReq = try? appState.api.searchSuggest(part: trimmed)
                let (res, sugg) = try await (searchReq, suggestReq)
                guard !Task.isCancelled else { return }
                result = res
                suggestions = sugg ?? []
                isSearching = false
            } catch {
                guard !Task.isCancelled else { return }
                isSearching = false
                errorMessage = error.localizedDescription
            }
        }
    }
}
