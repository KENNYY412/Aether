import SwiftUI

struct AlbumDetailView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService

    let albumId: String
    let initialTitle: String?
    @Binding var path: NavigationPath

    @State private var detail: YMAlbumDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if isLoading {
                    ProgressView()
                        .tint(Theme.accent)
                        .padding(.top, 60)
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(Theme.danger)
                        .padding(.top, 40)
                } else if let detail {
                    VStack(spacing: 12) {
                        CachedAsyncImage(urlString: detail.coverURL, cornerRadius: 16)
                            .frame(width: 200, height: 200)
                            .shadow(color: .black.opacity(0.45), radius: 14, y: 6)

                        Text(detail.title)
                            .font(.title2.bold())
                            .foregroundStyle(Theme.foreground)
                            .multilineTextAlignment(.center)

                        if let firstArtist = detail.artists.first {
                            Button {
                                path.append(AppRoute.artist(firstArtist.id, firstArtist.name))
                            } label: {
                                Text(detail.artists.map { $0.name }.joined(separator: ", "))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Theme.accent)
                            }
                            .buttonStyle(.plain)
                        }

                        if let meta = metaLine(for: detail) {
                            Text(meta)
                                .font(.caption)
                                .foregroundStyle(Theme.foregroundDim)
                        }

                        HStack(spacing: 10) {
                            Button {
                                Task { await player.play(tracks: detail.tracks, startIndex: 0) }
                            } label: {
                                Label("Слушать", systemImage: "play.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(Color.black)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Theme.accent)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(detail.tracks.isEmpty)

                            Button {
                                Task { await player.play(tracks: detail.tracks.shuffled(), startIndex: 0) }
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
                            .disabled(detail.tracks.isEmpty)
                        }
                    }
                    .padding(.top, 8)

                    LazyVStack(spacing: 2) {
                        ForEach(Array(detail.tracks.enumerated()), id: \.element.id) { idx, track in
                            TrackRowView(
                                track: track,
                                showArtwork: false,
                                indexLabel: "\(idx + 1)",
                                onTap: {
                                    Task { await player.play(tracks: detail.tracks, startIndex: idx) }
                                },
                                onOpenArtist: { artist in
                                    path.append(AppRoute.artist(artist.id, artist.name))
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
        .navigationTitle(detail?.title ?? initialTitle ?? "Альбом")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await load()
        }
    }

    private func metaLine(for album: YMAlbumDetail) -> String? {
        var parts: [String] = []
        if let year = album.year, year > 0 { parts.append(String(year)) }
        if let genre = album.genre, !genre.isEmpty { parts.append(genre) }
        parts.append("\(album.tracks.count) треков")
        return parts.joined(separator: " - ")
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            detail = try await appState.api.album(albumId: albumId)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
