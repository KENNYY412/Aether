import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore

    @State private var path = NavigationPath()
    @State private var showCreatePlaylistAlert = false
    @State private var newPlaylistTitle = ""

    @State private var playlistToRename: YMPlaylist?
    @State private var renameText = ""
    @State private var playlistToDelete: YMPlaylist?
    @State private var showHiddenSection = false

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { scrollProxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Color.clear
                            .frame(height: 0)
                            .id("libraryTop")

                        // Liked Tracks Card (sibling Play button so hit-testing never conflicts)
                    HStack(spacing: 14) {
                        Button {
                            path.append(AppRoute.likedTracks)
                        } label: {
                            HStack(spacing: 14) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(
                                            LinearGradient(
                                                colors: [settings.accentColor, settings.accentColor.opacity(0.72)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            )
                                        )
                                        .frame(width: 58, height: 58)
                                    Image(systemName: "heart.fill")
                                        .font(.title2)
                                        .foregroundStyle(settings.accentForegroundColor)
                                }

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Мне нравится")
                                        .font(.headline)
                                        .foregroundStyle(Theme.foreground)
                                    Text("\(max(appState.likedTrackIDs.count, appState.likedTracks.count)) треков")
                                        .font(.subheadline)
                                        .foregroundStyle(Theme.foregroundDim)
                                }

                                Spacer()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if !appState.likedTracks.isEmpty {
                            Button {
                                Task { await player.play(tracks: appState.likedTracks, startIndex: 0) }
                            } label: {
                                Image(systemName: "play.fill")
                                    .font(.subheadline)
                                    .foregroundStyle(settings.accentForegroundColor)
                                    .frame(width: 36, height: 36)
                                    .background(settings.accentColor)
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }

                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(Theme.foregroundFaint)
                    }
                    .padding(14)
                    .background(Theme.surface)
                    .overlay(
                        RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous)
                            .stroke(Theme.line, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous))

                    // Quick Library Collection Cards: Albums, Artists, Stats
                    HStack(spacing: 10) {
                        quickNavCard(
                            title: "Альбомы",
                            subtitle: "\(appState.likedAlbums.count)",
                            icon: "square.stack.fill"
                        ) {
                            path.append(AppRoute.likedAlbums)
                        }

                        quickNavCard(
                            title: "Артисты",
                            subtitle: "\(appState.likedArtists.count)",
                            icon: "person.2.fill"
                        ) {
                            path.append(AppRoute.likedArtists)
                        }

                        quickNavCard(
                            title: "Статистика",
                            subtitle: "\(ListeningStatsStore.shared.snapshot.totalPlays)",
                            icon: "chart.bar.fill"
                        ) {
                            path.append(AppRoute.stats)
                        }
                    }

                    // Playlists
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeaderView(
                            title: "Плейлисты",
                            actionTitle: "+ Создать",
                            action: {
                                newPlaylistTitle = ""
                                showCreatePlaylistAlert = true
                            }
                        )

                        if appState.isLoadingLibrary && appState.playlists.isEmpty {
                            HStack {
                                ProgressView().tint(settings.accentColor)
                                Text("Загружаем медиатеку...")
                                    .font(.subheadline)
                                    .foregroundStyle(Theme.foregroundDim)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 32)
                        } else if appState.playlists.isEmpty {
                            Text("У вас пока нет плейлистов")
                                .font(.subheadline)
                                .foregroundStyle(Theme.foregroundDim)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 28)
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
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 24)
                }
                .background(Theme.background.ignoresSafeArea())
                .onChange(of: appState.tabResetCounts[.library]) { _ in
                    if !path.isEmpty {
                        path = NavigationPath()
                    }
                    withAnimation(.easeOut(duration: 0.24)) {
                        scrollProxy.scrollTo("libraryTop", anchor: .top)
                    }
                }
            }
            .navigationTitle("Медиатека")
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
            .navigationDestination(for: AppRoute.self) { route in
                switch route {
                case .likedTracks:
                    LikedTracksView(path: $path)
                case .likedAlbums:
                    LikedAlbumsView(path: $path)
                case .likedArtists:
                    LikedArtistsView(path: $path)
                case .stats:
                    StatsView(path: $path)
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
    }

    private func quickNavCard(title: String, subtitle: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: icon)
                        .font(.subheadline)
                        .foregroundStyle(settings.accentColor)
                    Spacer()
                    Text(subtitle)
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Theme.foregroundDim)
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface)
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous)
                    .stroke(Theme.line, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
        }
        .buttonStyle(.plain)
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
