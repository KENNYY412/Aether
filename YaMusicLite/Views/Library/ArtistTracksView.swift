import SwiftUI

struct ArtistTracksView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore

    let artistId: String
    let artistName: String
    @Binding var path: NavigationPath

    @State private var tracks: [YMTrack] = []
    @State private var totalCount: Int = 0
    @State private var currentPage: Int = 0
    @State private var hasMore: Bool = true
    @State private var isInitialLoading: Bool = true
    @State private var isLoadingMore: Bool = false
    @State private var errorMessage: String?
    @State private var filterText: String = ""

    private let pageSize = 50

    private var filteredTracks: [YMTrack] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return tracks }
        return tracks.filter {
            $0.title.lowercased().contains(q)
                || $0.artistNames.lowercased().contains(q)
                || ($0.albumTitle?.lowercased().contains(q) ?? false)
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
                    TextField("Фильтр по названию или альбому", text: $filterText)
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
                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))

                if !tracks.isEmpty {
                    HStack {
                        let totalLabel = totalCount > tracks.count
                            ? "Загружено \(tracks.count) из \(totalCount)"
                            : "Всего треков: \(max(totalCount, tracks.count))"
                        Text(totalLabel)
                            .font(.caption)
                            .foregroundStyle(Theme.foregroundDim)
                        Spacer()
                    }
                }

                if isInitialLoading && tracks.isEmpty {
                    VStack(spacing: 12) {
                        ProgressView()
                            .tint(settings.accentColor)
                        Text("Загружаем треки артиста...")
                            .font(.subheadline)
                            .foregroundStyle(Theme.foregroundDim)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 48)
                } else if let errorMessage, tracks.isEmpty {
                    VStack(spacing: 12) {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(Theme.danger)
                            .multilineTextAlignment(.center)
                        Button("Повторить") {
                            Task { await loadInitial() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(settings.accentColor)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                } else if filteredTracks.isEmpty {
                    Text("Треки не найдены")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                        .padding(.top, 40)
                } else {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(filteredTracks.enumerated()), id: \.offset) { idx, track in
                            TrackRowView(
                                track: track,
                                onTap: {
                                    Task { await player.play(tracks: filteredTracks, startIndex: idx) }
                                },
                                onOpenAlbum: { albumId, title in
                                    path.append(AppRoute.album(albumId, title))
                                }
                            )
                            .onAppear {
                                if filterText.isEmpty && idx >= tracks.count - 8 && hasMore && !isLoadingMore {
                                    Task { await loadNextPage() }
                                }
                            }
                        }
                    }

                    if hasMore {
                        if isLoadingMore {
                            ProgressView()
                                .tint(settings.accentColor)
                                .padding(.vertical, 16)
                        } else {
                            Button {
                                Task { await loadNextPage() }
                            } label: {
                                Text("Загрузить ещё")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(settings.accentColor)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Theme.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous)
                                            .stroke(Theme.line, lineWidth: 1)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 8)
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
        .navigationTitle("Все треки · \(artistName)")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await loadInitial()
        }
        .task {
            if tracks.isEmpty {
                await loadInitial()
            }
        }
    }

    private func loadInitial() async {
        isInitialLoading = true
        errorMessage = nil
        currentPage = 0
        hasMore = true
        do {
            let page = try await appState.api.artistTracks(artistId: artistId, page: 0, pageSize: pageSize)
            tracks = page.tracks
            totalCount = max(page.total, page.tracks.count)
            currentPage = 0
            hasMore = page.hasMore && !page.tracks.isEmpty
        } catch {
            errorMessage = error.localizedDescription
        }
        isInitialLoading = false
    }

    private func loadNextPage() async {
        guard hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        let nextPage = currentPage + 1
        do {
            let page = try await appState.api.artistTracks(artistId: artistId, page: nextPage, pageSize: pageSize)
            let existing = Set(tracks.map { $0.id })
            let unique = page.tracks.filter { !existing.contains($0.id) }
            tracks.append(contentsOf: unique)
            if page.total > 0 {
                totalCount = page.total
            } else {
                totalCount = max(totalCount, tracks.count)
            }
            currentPage = nextPage
            hasMore = page.hasMore && !page.tracks.isEmpty
        } catch {
            appState.showToast("Не удалось подгрузить треки")
        }
        isLoadingMore = false
    }
}
