import SwiftUI

struct PlaylistDetailView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore

    let playlist: YMPlaylist
    @Binding var path: NavigationPath

    @State private var tracks: [YMTrack] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 12) {
                    CachedAsyncImage(urlString: playlist.coverURL, cornerRadius: 16, placeholderIcon: "music.note.list")
                        .frame(width: 180, height: 180)
                        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)

                    Text(playlist.title)
                        .font(.title2.bold())
                        .foregroundStyle(Theme.foreground)
                        .multilineTextAlignment(.center)

                    Text("\(tracks.isEmpty ? Int(playlist.trackCount) : tracks.count) треков")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)

                    HStack(spacing: 10) {
                        Button {
                            Task { await player.play(tracks: tracks, startIndex: 0) }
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
                        .disabled(tracks.isEmpty)

                        Button {
                            Task { await player.playShuffled(tracks: tracks) }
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
                        .disabled(tracks.isEmpty)
                    }
                }
                .padding(.top, 8)

                if isLoading {
                    ProgressView()
                        .tint(settings.accentColor)
                        .padding(.top, 32)
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(Theme.danger)
                        .padding(.top, 24)
                } else if tracks.isEmpty {
                    Text("Плейлист пуст")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                        .padding(.top, 24)
                } else {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(tracks.enumerated()), id: \.offset) { idx, track in
                            TrackRowView(
                                track: track,
                                onTap: {
                                    Task { await player.play(tracks: tracks, startIndex: idx) }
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
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(playlist.title)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            tracks = try await appState.api.playlistTracks(ownerUid: playlist.ownerUid, kind: playlist.kind)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
