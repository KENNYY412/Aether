import SwiftUI

struct ExternalPlaylistDetailView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore

    let playlist: YMExternalPlaylist
    @Binding var path: NavigationPath

    @State private var tracks: [YMTrack] = []
    @State private var filterText = ""
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showCoverViewer = false

    private var isYouTube: Bool {
        playlist.id.hasPrefix("yt_pl:")
    }

    private var sourceColor: Color {
        isYouTube ? Color(hex: 0xFF5A5F) : Color(hex: 0xFF7A29)
    }

    private var filteredTracks: [YMTrack] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return tracks }
        return tracks.filter {
            $0.title.lowercased().contains(q) || $0.artistNames.lowercased().contains(q)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 12) {
                    CachedAsyncImage(urlString: playlist.coverURL, cornerRadius: 16, placeholderIcon: "music.note.list")
                        .frame(width: 180, height: 180)
                        .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                        .onTapGesture {
                            if playlist.coverURL != nil {
                                showCoverViewer = true
                            }
                        }

                    Text(playlist.source.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(sourceColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(sourceColor.opacity(0.18))
                        .clipShape(Capsule())

                    Text(playlist.title)
                        .font(.title2.bold())
                        .foregroundStyle(Theme.foreground)
                        .multilineTextAlignment(.center)

                    let count = tracks.isEmpty ? playlist.trackCount : tracks.count
                    Text("\(playlist.author) · \(count) \(YMTimeFormat.plural(count, one: "трек", few: "трека", many: "треков"))")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)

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

                        let allDownloaded = !filteredTracks.isEmpty && filteredTracks.allSatisfy { appState.isDownloaded($0) }
                        Button {
                            appState.startBatchDownload(filteredTracks, label: playlist.title)
                        } label: {
                            Image(systemName: allDownloaded ? "checkmark.circle.fill" : "arrow.down.circle")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(allDownloaded ? Theme.success : settings.accentColor)
                                .frame(width: 46, height: 44)
                                .background(Theme.surface2)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(filteredTracks.isEmpty)
                    }
                }
                .padding(.top, 8)

                if isLoading {
                    ProgressView()
                        .tint(settings.accentColor)
                        .padding(.top, 32)
                } else if let errorMessage {
                    VStack(spacing: 10) {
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
                    .padding(.top, 24)
                } else if tracks.isEmpty {
                    Text("Плейлист пуст или недоступен")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                        .padding(.top, 24)
                } else {
                    if tracks.count > 5 {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(Theme.foregroundFaint)
                            TextField("Поиск по плейлисту", text: $filterText)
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

                    if filteredTracks.isEmpty && !filterText.isEmpty {
                        Text("Ничего не найдено")
                            .font(.subheadline)
                            .foregroundStyle(Theme.foregroundDim)
                            .padding(.top, 24)
                    } else {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(filteredTracks.enumerated()), id: \.offset) { idx, track in
                                TrackRowView(
                                    track: track,
                                    onTap: {
                                        Task { await player.play(tracks: filteredTracks, startIndex: idx) }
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
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(playlist.title)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $showCoverViewer) {
            if let cover = playlist.coverURL {
                FullScreenImageViewer(imageURLs: [cover], title: playlist.title)
            }
        }
        .task {
            if tracks.isEmpty {
                await load()
            }
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            tracks = try await ExternalAudioService.shared.fetchExternalPlaylistTracks(playlist)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
