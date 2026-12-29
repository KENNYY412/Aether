import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore

    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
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

                    // Playlists
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeaderView(title: "Плейлисты")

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
                                ForEach(appState.playlists) { playlist in
                                    Button {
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
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 24)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Медиатека")
            .refreshable {
                await appState.refreshLibrary()
            }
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
    }
}
