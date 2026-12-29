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
    @State private var isLoading = true
    @State private var errorMessage: String?

    @State private var showRenameAlert = false
    @State private var renameInput = ""
    @State private var showDeleteConfirm = false
    @State private var showCoverViewer = false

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
                                },
                                onRemoveFromPlaylist: isOwned ? {
                                    Task {
                                        let ok = await appState.removeTrackFromPlaylist(playlist, at: idx)
                                        if ok && idx < tracks.count {
                                            tracks.remove(at: idx)
                                        }
                                    }
                                } : nil
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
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
            if let cover = playlist.coverURL?.replacingOccurrences(of: "400x400", with: "1000x1000") {
                FullScreenImageViewer(imageURLs: [cover], title: displayTitle)
            }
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
