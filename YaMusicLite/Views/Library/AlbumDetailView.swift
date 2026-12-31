import SwiftUI

struct AlbumDetailView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore

    let albumId: String
    let initialTitle: String?
    @Binding var path: NavigationPath

    @State private var detail: YMAlbumDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showCoverViewer = false

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                if isLoading {
                    ProgressView()
                        .tint(settings.accentColor)
                        .padding(.top, 60)
                } else if let errorMessage {
                    VStack(spacing: 12) {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(Theme.danger)
                            .multilineTextAlignment(.center)
                        Button("Повторить") {
                            Task { await load() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(settings.accentColor)
                    }
                    .padding(.top, 40)
                } else if let detail {
                    VStack(spacing: 12) {
                        CachedAsyncImage(urlString: detail.coverURL, cornerRadius: 16)
                            .frame(width: 200, height: 200)
                            .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                            .onTapGesture {
                                if detail.coverURL != nil {
                                    showCoverViewer = true
                                }
                            }

                        Text(detail.title)
                            .font(.title2.bold())
                            .foregroundStyle(Theme.foreground)
                            .multilineTextAlignment(.center)

                        if detail.artists.count > 1 {
                            Menu {
                                ForEach(detail.artists) { artist in
                                    Button {
                                        path.append(AppRoute.artist(artist.id, artist.name))
                                    } label: {
                                        Label(artist.name, systemImage: "person.circle")
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(detail.artists.map { $0.name }.joined(separator: ", "))
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(settings.accentColor)
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(settings.accentColor.opacity(0.75))
                                }
                            }
                        } else if let firstArtist = detail.artists.first {
                            Button {
                                path.append(AppRoute.artist(firstArtist.id, firstArtist.name))
                            } label: {
                                Text(detail.artists.map { $0.name }.joined(separator: ", "))
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(settings.accentColor)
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
                                    .foregroundStyle(settings.accentForegroundColor)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(settings.accentColor)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(detail.tracks.isEmpty)

                            Button {
                                Task { await player.playShuffled(tracks: detail.tracks) }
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

                            let eligible = detail.tracks.filter { $0.available || $0.isExternal }
                            let allDownloaded = !eligible.isEmpty && eligible.allSatisfy { appState.isDownloaded($0) }
                            Button {
                                appState.startBatchDownload(detail.tracks, label: detail.title)
                            } label: {
                                Image(systemName: allDownloaded ? "checkmark.circle.fill" : "arrow.down.circle")
                                    .font(.system(size: 19, weight: .semibold))
                                    .foregroundStyle(allDownloaded ? Theme.success : settings.accentColor)
                                    .frame(width: 46, height: 44)
                                    .background(Theme.surface2)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(detail.tracks.isEmpty)
                            .accessibilityLabel("Скачать альбом на iPhone")

                            let liked = appState.isAlbumLiked(detail.id)
                            Button {
                                let brief = YMAlbumBrief(
                                    id: detail.id,
                                    title: detail.title,
                                    coverURL: detail.coverURL,
                                    year: detail.year,
                                    artistNames: detail.artists.map { $0.name }.joined(separator: ", ")
                                )
                                Task { await appState.toggleAlbumLike(brief) }
                            } label: {
                                Image(systemName: liked ? "heart.fill" : "heart")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(liked ? settings.accentColor : Theme.foreground)
                                    .frame(width: 46, height: 44)
                                    .background(Theme.surface2)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 8)

                    LazyVStack(spacing: 2) {
                        ForEach(Array(detail.tracks.enumerated()), id: \.offset) { idx, track in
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
        .refreshable {
            await load()
        }
        .aetherBackground()
        .navigationTitle(detail?.title ?? initialTitle ?? "Альбом")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let detail {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        if !detail.tracks.isEmpty {
                            Button {
                                Task { await appState.downloadBatch(detail.tracks, label: detail.title) }
                            } label: {
                                Label("Скачать альбом на iPhone", systemImage: "arrow.down.circle")
                            }

                            Button {
                                player.addToQueue(tracks: detail.tracks)
                                appState.showToast("Альбом добавлен в очередь")
                            } label: {
                                Label("Добавить в очередь", systemImage: "text.append")
                            }
                        }

                        if let shareURL = URL(string: "https://music.yandex.ru/album/\(detail.id)") {
                            ShareLink(item: shareURL) {
                                Label("Поделиться", systemImage: "square.and.arrow.up")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(settings.accentColor)
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showCoverViewer) {
            let cover = detail?.coverURL?.replacingOccurrences(of: "600x600", with: "1000x1000")
            FullScreenImageViewer(imageURLs: [cover].compactMap { $0 }, title: detail?.title)
        }
        .task {
            await load()
        }
    }

    private func metaLine(for album: YMAlbumDetail) -> String? {
        var parts: [String] = []
        if let year = album.year, year > 0 { parts.append(String(year)) }
        if let genre = album.genre, !genre.isEmpty { parts.append(genre) }
        parts.append("\(album.tracks.count) \(YMTimeFormat.plural(album.tracks.count, one: "трек", few: "трека", many: "треков"))")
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
