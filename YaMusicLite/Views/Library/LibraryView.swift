import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore

    @State private var path = NavigationPath()
    @State private var filterText = ""
    @State private var offlineOnly = false
    @State private var showDownloadAllConfirm = false

    private var filteredTracks: [YMTrack] {
        let base = offlineOnly
            ? appState.likedTracks.filter { appState.isDownloaded($0) }
            : appState.likedTracks
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter {
            $0.title.lowercased().contains(q) || $0.artistNames.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { scrollProxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        Color.clear
                            .frame(height: 0)
                            .id("libraryTop")

                        // Top Header: Favorites-first + Settings icon
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Мне нравится")
                                    .font(.system(size: 30, weight: .bold))
                                    .foregroundStyle(Theme.foreground)

                                let total = max(appState.likedTrackIDs.count, appState.likedTracks.count)
                                if let bf = appState.likedBackfillProgress {
                                    Text("Подгружаем: \(bf.loaded) из \(bf.total)...")
                                        .font(.caption.weight(.medium).monospacedDigit())
                                        .foregroundStyle(settings.accentColor)
                                } else {
                                    Text("\(total) \(YMTimeFormat.plural(total, one: "трек", few: "трека", many: "треков"))")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(Theme.foregroundDim)
                                }
                            }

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

                        // Secondary collections strip (compact, 1-tap access)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                secondaryChip(
                                    title: "Скачано",
                                    count: appState.downloadedTracks.count,
                                    icon: "arrow.down.circle.fill"
                                ) {
                                    path.append(AppRoute.downloads)
                                }

                                secondaryChip(
                                    title: "Плейлисты",
                                    count: appState.playlists.count,
                                    icon: "music.note.list"
                                ) {
                                    path.append(AppRoute.playlists)
                                }

                                secondaryChip(
                                    title: "Альбомы",
                                    count: appState.likedAlbums.count,
                                    icon: "square.stack.fill"
                                ) {
                                    path.append(AppRoute.likedAlbums)
                                }

                                secondaryChip(
                                    title: "Артисты",
                                    count: appState.likedArtists.count,
                                    icon: "person.2.fill"
                                ) {
                                    path.append(AppRoute.likedArtists)
                                }

                                secondaryChip(
                                    title: "Статистика",
                                    count: nil,
                                    icon: "chart.bar.fill"
                                ) {
                                    path.append(AppRoute.stats)
                                }
                            }
                        }

                        // Primary Playback Actions for Favorites
                        HStack(spacing: 10) {
                            Button {
                                Task { await player.play(tracks: filteredTracks, startIndex: 0) }
                            } label: {
                                Label("Слушать", systemImage: "play.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(settings.accentForegroundColor)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(settings.accentColor)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(filteredTracks.isEmpty)

                            Button {
                                Task { await player.playShuffled(tracks: filteredTracks) }
                            } label: {
                                Label("Перемешать", systemImage: "shuffle")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.foreground)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Theme.surface2)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(filteredTracks.isEmpty)

                            Button {
                                if appState.batchDownloadProgress != nil {
                                    appState.cancelBatchDownload()
                                } else {
                                    showDownloadAllConfirm = true
                                }
                            } label: {
                                Image(systemName: appState.batchDownloadProgress != nil ? "stop.circle.fill" : "arrow.down.circle")
                                    .font(.system(size: 19, weight: .semibold))
                                    .foregroundStyle(appState.batchDownloadProgress != nil ? Theme.danger : settings.accentColor)
                                    .frame(width: 46, height: 44)
                                    .background(Theme.surface2)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(appState.likedTracks.isEmpty && appState.batchDownloadProgress == nil)
                            .accessibilityLabel(appState.batchDownloadProgress != nil ? "Остановить загрузку" : "Скачать всё из Мне нравится")
                        }

                        // Quick Filter inside Favorites + Offline toggle
                        HStack(spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: "magnifyingglass")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.foregroundFaint)
                                TextField("Поиск по любимым", text: $filterText)
                                    .foregroundStyle(Theme.foreground)
                                    .autocorrectionDisabled()
                                if !filterText.isEmpty {
                                    Button {
                                        filterText = ""
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(Theme.foregroundFaint)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(10)
                            .background(Theme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous)
                                    .stroke(Theme.line, lineWidth: 0.8)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))

                            Button {
                                offlineOnly.toggle()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "arrow.down.circle.fill")
                                        .font(.caption)
                                    Text("Офлайн")
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(offlineOnly ? settings.accentForegroundColor : Theme.foregroundDim)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 11)
                                .background(offlineOnly ? settings.accentColor : Theme.surface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous)
                                        .stroke(offlineOnly ? Color.clear : Theme.line, lineWidth: 0.8)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }

                        // Liked Tracks List
                        if appState.isLoadingLibrary && appState.likedTracks.isEmpty {
                            HStack(spacing: 10) {
                                ProgressView().tint(settings.accentColor)
                                Text("Загружаем любимые треки...")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.foregroundDim)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 48)
                        } else if filteredTracks.isEmpty {
                            if offlineOnly && filterText.isEmpty {
                                VStack(spacing: 12) {
                                    Image(systemName: "arrow.down.circle")
                                        .font(.system(size: 36))
                                        .foregroundStyle(Theme.foregroundFaint)
                                    Text("Нет скачанных треков")
                                        .font(.headline)
                                        .foregroundStyle(Theme.foreground)
                                    Text("В «Мне нравится» пока ничего не сохранено на iPhone. Нажми кнопку загрузки сверху или отключи фильтр.")
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.foregroundDim)
                                        .multilineTextAlignment(.center)
                                    Button {
                                        offlineOnly = false
                                    } label: {
                                        Text("Показать все треки")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(settings.accentForegroundColor)
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 9)
                                            .background(settings.accentColor)
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .padding(.top, 4)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 44)
                                .padding(.horizontal, 16)
                            } else {
                                VStack(spacing: 10) {
                                    Image(systemName: filterText.isEmpty ? "heart" : "magnifyingglass")
                                        .font(.system(size: 36))
                                        .foregroundStyle(Theme.foregroundFaint)
                                    Text(filterText.isEmpty ? "Пока нет любимых треков" : "Ничего не найдено")
                                        .font(.headline)
                                        .foregroundStyle(Theme.foreground)
                                    Text(filterText.isEmpty
                                         ? "Ставь лайки трекам в поиске или в плеере - они сразу появятся здесь"
                                         : "Попробуй другой запрос")
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.foregroundDim)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 44)
                                .padding(.horizontal, 16)
                            }
                        } else {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(filteredTracks.enumerated()), id: \.element.id) { idx, track in
                                    TrackRowView(
                                        track: track,
                                        onTap: {
                                            Task { await player.play(tracks: filteredTracks, startIndex: idx) }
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
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 28)
                }
                .scrollDismissesKeyboard(.interactively)
                .background(Theme.background.ignoresSafeArea())
                .toolbar(.hidden, for: .navigationBar)
                .refreshable {
                    await appState.refreshLibrary()
                }
                .onChange(of: appState.tabResetCounts[.library]) { _ in
                    if !path.isEmpty {
                        path = NavigationPath()
                    }
                    withAnimation(.easeOut(duration: 0.24)) {
                        scrollProxy.scrollTo("libraryTop", anchor: .top)
                    }
                }
                .onChange(of: appState.pendingRouteByTab[.library]) { route in
                    guard let route else { return }
                    path.append(route)
                    appState.pendingRouteByTab[.library] = nil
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
            .alert("Скачать «Мне нравится» на iPhone?", isPresented: $showDownloadAllConfirm) {
                let pending = appState.likedTracks.filter { ($0.available || $0.isExternal) && !appState.isDownloaded($0) }.count
                if pending > 0 {
                    Button("Отмена", role: .cancel) {}
                    Button("Скачать") {
                        appState.startBatchDownload(appState.likedTracks, label: "Мне нравится")
                    }
                } else {
                    Button("ОК", role: .cancel) {}
                }
            } message: {
                let pending = appState.likedTracks.filter { ($0.available || $0.isExternal) && !appState.isDownloaded($0) }.count
                Text(pending > 0
                     ? "Будет скачано \(pending) \(YMTimeFormat.plural(pending, one: "трек", few: "трека", many: "треков")). Можно остановить в любой момент."
                     : "Все доступные треки из «Мне нравится» уже скачаны.")
            }
        }
    }

    private func secondaryChip(title: String, count: Int?, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(settings.accentColor)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.foreground)
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Theme.foregroundDim)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Theme.surface2)
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Theme.surface)
            .overlay(
                Capsule()
                    .stroke(Theme.line, lineWidth: 0.9)
            )
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Secondary Playlists Management Screen

struct PlaylistsListView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @Binding var path: NavigationPath

    @State private var showCreatePlaylistAlert = false
    @State private var newPlaylistTitle = ""
    @State private var playlistToRename: YMPlaylist?
    @State private var renameText = ""
    @State private var playlistToDelete: YMPlaylist?
    @State private var showHiddenSection = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if appState.isLoadingLibrary && appState.playlists.isEmpty {
                    HStack {
                        ProgressView().tint(settings.accentColor)
                        Text("Загружаем плейлисты...")
                            .font(.subheadline)
                            .foregroundStyle(Theme.foregroundDim)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                } else if appState.playlists.isEmpty {
                    Text("У вас пока нет плейлистов")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .background(Theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                } else {
                    LazyVStack(spacing: 8) {
                        ForEach(appState.visiblePlaylists) { playlist in
                            playlistRow(playlist)
                        }
                    }

                    if !appState.hiddenPlaylists.isEmpty {
                        DisclosureGroup(
                            isExpanded: $showHiddenSection,
                            content: {
                                LazyVStack(spacing: 8) {
                                    ForEach(appState.hiddenPlaylists) { playlist in
                                        playlistRow(playlist)
                                    }
                                }
                                .padding(.top, 8)
                            },
                            label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "eye.slash")
                                        .font(.caption)
                                    Text("Скрытые плейлисты (\(appState.hiddenPlaylists.count))")
                                        .font(.subheadline.weight(.medium))
                                }
                                .foregroundStyle(Theme.foregroundDim)
                            }
                        )
                        .tint(settings.accentColor)
                        .padding(.top, 6)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Плейлисты")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    newPlaylistTitle = ""
                    showCreatePlaylistAlert = true
                } label: {
                    Image(systemName: "plus")
                        .foregroundStyle(settings.accentColor)
                }
            }
        }
        .refreshable {
            await appState.refreshLibrary()
        }
        .alert("Новый плейлист", isPresented: $showCreatePlaylistAlert) {
            TextField("Название плейлиста", text: $newPlaylistTitle)
            Button("Отмена", role: .cancel) {}
            Button("Создать") {
                let title = newPlaylistTitle
                Task { await appState.createPlaylist(title: title) }
            }
        }
        .alert("Переименовать плейлист", isPresented: Binding(
            get: { playlistToRename != nil },
            set: { if !$0 { playlistToRename = nil } }
        )) {
            TextField("Новое название", text: $renameText)
            Button("Отмена", role: .cancel) { playlistToRename = nil }
            Button("Сохранить") {
                if let target = playlistToRename {
                    let newTitle = renameText
                    playlistToRename = nil
                    Task { await appState.renamePlaylist(target, to: newTitle) }
                }
            }
        }
        .alert("Удалить плейлист?", isPresented: Binding(
            get: { playlistToDelete != nil },
            set: { if !$0 { playlistToDelete = nil } }
        )) {
            Button("Отмена", role: .cancel) { playlistToDelete = nil }
            Button("Удалить", role: .destructive) {
                if let target = playlistToDelete {
                    playlistToDelete = nil
                    Task { await appState.deletePlaylist(target) }
                }
            }
        } message: {
            Text("Плейлист «\(playlistToDelete?.title ?? "")» будет удалён из Яндекс Музыки.")
        }
    }

    private func playlistRow(_ playlist: YMPlaylist) -> some View {
        let isHidden = settings.isPlaylistHidden(playlist)
        let isOwned = playlist.ownerUid == appState.profile?.uid

        return Button {
            path.append(AppRoute.playlist(playlist))
        } label: {
            HStack(spacing: 12) {
                CachedAsyncImage(urlString: playlist.coverURL, cornerRadius: 10, placeholderIcon: "music.note.list")
                    .frame(width: 54, height: 54)

                VStack(alignment: .leading, spacing: 4) {
                    Text(playlist.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(1)
                    Text("\(playlist.trackCount) \(YMTimeFormat.plural(Int(playlist.trackCount), one: "трек", few: "трека", many: "треков"))")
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
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous)
                    .stroke(Theme.line, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                settings.toggleHidePlaylist(playlist)
                appState.showToast(isHidden ? "Плейлист снова виден" : "Плейлист скрыт с Главной")
            } label: {
                Label(isHidden ? "Показать на Главной" : "Скрыть с Главной", systemImage: isHidden ? "eye" : "eye.slash")
            }

            if isOwned {
                Button {
                    renameText = playlist.title
                    playlistToRename = playlist
                } label: {
                    Label("Переименовать", systemImage: "pencil")
                }

                Button(role: .destructive) {
                    playlistToDelete = playlist
                } label: {
                    Label("Удалить плейлист", systemImage: "trash")
                }
            }
        }
    }
}

// MARK: - Permanent Offline Downloads View

struct DownloadsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Binding var path: NavigationPath

    @State private var filterText = ""
    @State private var totalBytes: UInt64 = 0
    @State private var showClearConfirm = false

    private var filtered: [YMTrack] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return appState.downloadedTracks }
        return appState.downloadedTracks.filter {
            $0.title.lowercased().contains(q) || $0.artistNames.lowercased().contains(q)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 10) {
                    Button {
                        Task { await player.play(tracks: filtered, startIndex: 0) }
                    } label: {
                        Label("Слушать", systemImage: "play.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(settings.accentForegroundColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(settings.accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(filtered.isEmpty)

                    Button {
                        Task { await player.playShuffled(tracks: filtered) }
                    } label: {
                        Label("Перемешать", systemImage: "shuffle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.foreground)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Theme.surface2)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(filtered.isEmpty)
                }

                if !appState.downloadedTracks.isEmpty {
                    HStack {
                        let count = appState.downloadedTracks.count
                        Text("\(count) \(YMTimeFormat.plural(count, one: "трек", few: "трека", many: "треков")) на iPhone")
                            .font(.caption)
                            .foregroundStyle(Theme.foregroundDim)
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: Int64(totalBytes), countStyle: .file))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.foregroundFaint)
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundStyle(Theme.foregroundFaint)
                        TextField("Поиск по скачанным", text: $filterText)
                            .foregroundStyle(Theme.foreground)
                            .autocorrectionDisabled()
                        if !filterText.isEmpty {
                            Button { filterText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(Theme.foregroundFaint)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(10)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                }

                if filtered.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "arrow.down.circle")
                            .font(.system(size: 40))
                            .foregroundStyle(Theme.foregroundFaint)
                        Text(filterText.isEmpty ? "Нет скачанных треков" : "Ничего не найдено")
                            .font(.headline)
                            .foregroundStyle(Theme.foreground)
                        Text("Нажми «...» на любом треке, плейлисте или альбоме и выбери «Скачать на iPhone» - они будут играть без интернета.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.foregroundDim)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .padding(.horizontal, 16)
                } else {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, track in
                            HStack(spacing: 4) {
                                TrackRowView(
                                    track: track,
                                    onTap: {
                                        Task { await player.play(tracks: filtered, startIndex: idx) }
                                    },
                                    onOpenArtist: { artist in
                                        path.append(AppRoute.artist(artist.id, artist.name))
                                    },
                                    onOpenAlbum: { albumId, title in
                                        path.append(AppRoute.album(albumId, title))
                                    }
                                )

                                Button(role: .destructive) {
                                    Task { await appState.toggleDownload(track) }
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundStyle(Theme.foregroundFaint)
                                        .frame(width: 28, height: 32)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Удалить загрузку")
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Скачано")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !appState.downloadedTracks.isEmpty {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(role: .destructive) {
                        showClearConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(Theme.danger)
                    }
                }
            }
        }
        .task {
            totalBytes = await AudioDiskCache.shared.downloadsSizeBytes()
        }
        .onChange(of: appState.downloadedTracks.count) { _ in
            Task { totalBytes = await AudioDiskCache.shared.downloadsSizeBytes() }
        }
        .alert("Удалить все загрузки?", isPresented: $showClearConfirm) {
            Button("Отмена", role: .cancel) {}
            Button("Удалить", role: .destructive) {
                Task {
                    await appState.clearAllDownloads()
                    totalBytes = 0
                    appState.showToast("Все загрузки удалены")
                }
            }
        } message: {
            Text("Все сохранённые офлайн-треки будут удалены с iPhone.")
        }
    }
}
