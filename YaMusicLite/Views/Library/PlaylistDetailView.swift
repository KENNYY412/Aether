import SwiftUI

struct PlaylistDetailView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    let playlist: YMPlaylist
    @Binding var path: NavigationPath

    @State private var displayTitle: String
    @State private var tracks: [YMTrack] = []
    @State private var filterText = ""
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var filteredTracks: [YMTrack] {
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return tracks }
        return tracks.filter {
            $0.title.lowercased().contains(q) || $0.artistNames.lowercased().contains(q)
        }
    }

    @State private var showRenameAlert = false
    @State private var renameInput = ""
    @State private var showDeleteConfirm = false
    @State private var showCoverViewer = false
    @State private var isRemovingTrack = false

    init(playlist: YMPlaylist, path: Binding<NavigationPath>) {
        self.playlist = playlist
        self._path = path
        self._displayTitle = State(initialValue: playlist.title)
    }

    private var isOwned: Bool {
        playlist.ownerUid == appState.profile?.uid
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

                    Text(displayTitle)
                        .font(.title2.bold())
                        .foregroundStyle(Theme.foreground)
                        .multilineTextAlignment(.center)

                    let count = tracks.isEmpty ? Int(playlist.trackCount) : tracks.count
                    Text("\(count) \(YMTimeFormat.plural(count, one: "трек", few: "трека", many: "треков"))")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)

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

                        let eligible = filteredTracks.filter { $0.available || $0.isExternal }
                        let allDownloaded = !eligible.isEmpty && eligible.allSatisfy { appState.isDownloaded($0) }
                        Button {
                            appState.startBatchDownload(filteredTracks, label: displayTitle)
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
                        .accessibilityLabel("Скачать плейлист на iPhone")
                    }
                }
                .padding(.top, 8)

                if isLoading {
                    ProgressView()
                        .tint(settings.accentColor)
                        .padding(.top, 32)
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
                    .padding(.top, 24)
                } else if tracks.isEmpty {
                    Text("Плейлист пуст")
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

                    if filteredTracks.isEmpty {
                        Text("По запросу «\(filterText)» ничего не найдено")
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
                                },
                                onOpenAlbum: { albumId, title in
                                    path.append(AppRoute.album(albumId, title))
                                },
                                onRemoveFromPlaylist: isOwned ? {
                                    guard !isRemovingTrack else { return }
                                    isRemovingTrack = true
                                    Task {
                                        defer { isRemovingTrack = false }
                                        let targetIdx: Int?
                                        if filterText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                                           idx < tracks.count, tracks[idx].id == track.id {
                                            targetIdx = idx
                                        } else {
                                            targetIdx = tracks.firstIndex(where: { $0.id == track.id })
                                        }
                                        if let origIdx = targetIdx {
                                            let ok = await appState.removeTrackFromPlaylist(playlist, at: origIdx)
                                            if ok, origIdx < tracks.count, tracks[origIdx].id == track.id {
                                                tracks.remove(at: origIdx)
                                            }
                                        }
                                    }
                                } : nil
                            )
                        }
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
        .navigationTitle(displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    if !tracks.isEmpty {
                        Button {
                            Task { await appState.downloadBatch(tracks, label: displayTitle) }
                        } label: {
                            Label("Скачать плейлист на iPhone", systemImage: "arrow.down.circle")
                        }
                    }

                    let isHidden = settings.isPlaylistHidden(playlist)
                    Button {
                        settings.toggleHidePlaylist(playlist)
                        appState.showToast(isHidden ? "Плейлист показан" : "Плейлист скрыт с Главной")
                    } label: {
                        Label(isHidden ? "Показать на Главной" : "Скрыть с Главной", systemImage: isHidden ? "eye" : "eye.slash")
                    }

                    if isOwned {
                        Button {
                            renameInput = displayTitle
                            showRenameAlert = true
                        } label: {
                            Label("Переименовать", systemImage: "pencil")
                        }

                        Divider()

                        Button(role: .destructive) {
                            showDeleteConfirm = true
                        } label: {
                            Label("Удалить плейлист", systemImage: "trash")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .foregroundStyle(settings.accentColor)
                }
            }
        }
        .fullScreenCover(isPresented: $showCoverViewer) {
            let cover = playlist.coverURL?.replacingOccurrences(of: "400x400", with: "1000x1000")
            FullScreenImageViewer(imageURLs: [cover].compactMap { $0 }, title: displayTitle)
        }
        .alert("Переименовать плейлист", isPresented: $showRenameAlert) {
            TextField("Новое название", text: $renameInput)
            Button("Отмена", role: .cancel) {}
            Button("Сохранить") {
                let targetName = renameInput
                Task {
                    if let updated = await appState.renamePlaylist(playlist, to: targetName) {
                        displayTitle = updated.title
                    }
                }
            }
        }
        .alert("Удалить плейлист?", isPresented: $showDeleteConfirm) {
            Button("Отмена", role: .cancel) {}
            Button("Удалить", role: .destructive) {
                Task {
                    if await appState.deletePlaylist(playlist) {
                        dismiss()
                    }
                }
            }
        } message: {
            Text("Плейлист «\(displayTitle)» будет удалён без возможности восстановления.")
        }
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
