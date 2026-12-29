import SwiftUI

struct LikedTracksView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Binding var path: NavigationPath

    @State private var filterText = ""

    private var filteredTracks: [YMTrack] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return appState.likedTracks }
        return appState.likedTracks.filter {
            $0.title.lowercased().contains(q) || $0.artistNames.lowercased().contains(q)
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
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
                }

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Theme.foregroundFaint)
                    TextField("Фильтр по названию или артисту", text: $filterText)
                        .foregroundStyle(Theme.foreground)
                        .autocorrectionDisabled()
                }
                .padding(10)
                .background(Theme.surface)
                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))

                if appState.isLoadingLibrary && appState.likedTracks.isEmpty {
                    ProgressView()
                        .tint(settings.accentColor)
                        .padding(.top, 40)
                } else if filteredTracks.isEmpty {
                    Text("Треки не найдены")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                        .padding(.top, 40)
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
            .padding(.top, 10)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Мне нравится")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await appState.refreshLibrary()
        }
    }
}
