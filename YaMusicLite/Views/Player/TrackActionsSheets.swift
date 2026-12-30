import SwiftUI

// MARK: - Similar Tracks Sheet (mashiro "Похожие треки")

struct SimilarTracksSheetView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @Environment(\.dismiss) private var dismiss

    let track: YMTrack

    @State private var tracks: [YMTrack] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var trackForPlaylist: YMTrack?

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    VStack(spacing: 12) {
                        ProgressView().tint(appState.settings.accentColor)
                        Text("Подбираем похожие треки...")
                            .font(.subheadline)
                            .foregroundStyle(Theme.foregroundDim)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(Theme.danger)
                        .padding(24)
                } else if tracks.isEmpty {
                    Text("Похожие треки не найдены")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(tracks.enumerated()), id: \.element.id) { idx, item in
                                TrackRowView(
                                    track: item,
                                    onTap: {
                                        Task {
                                            await player.play(tracks: tracks, startIndex: idx)
                                            dismiss()
                                        }
                                    },
                                    onAddToPlaylist: { chosen in
                                        trackForPlaylist = chosen
                                    }
                                )
                                .environmentObject(appState.settings)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                    }
                }
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Похожие на «\(track.title)»")
            .navigationBarTitleDisplayMode(.inline)
            .overlay(alignment: .top) {
                ToastOverlayView(message: appState.toastMessage)
                    .animation(.easeInOut(duration: 0.22), value: appState.toastMessage)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(appState.settings.accentColor)
        .sheet(item: $trackForPlaylist) { chosen in
            AddToPlaylistSheetView(track: chosen)
                .environmentObject(appState)
                .environmentObject(appState.settings)
        }
        .task {
            isLoading = true
            do {
                tracks = try await appState.api.similarTracks(trackId: track.baseId)
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
}

// MARK: - Add To Playlist Sheet (mashiro "Добавить в плейлист")

struct AddToPlaylistSheetView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    let track: YMTrack

    @State private var isAddingToKind: Int64?
    @State private var showCreateAlert = false
    @State private var newPlaylistTitle = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        newPlaylistTitle = ""
                        showCreateAlert = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(appState.settings.accentColor)
                            Text("Создать новый плейлист")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.foreground)
                        }
                    }
                    .listRowBackground(Theme.surface)
                }

                if appState.playlists.isEmpty {
                    Text("У тебя пока нет плейлистов")
                        .foregroundStyle(Theme.foregroundDim)
                        .listRowBackground(Theme.surface)
                } else {
                    Section("Твои плейлисты") {
                        ForEach(appState.playlists) { playlist in
                            Button {
                                Task { await addTrack(to: playlist) }
                            } label: {
                                HStack(spacing: 12) {
                                    CachedAsyncImage(urlString: playlist.coverURL, cornerRadius: 8, placeholderIcon: "music.note.list")
                                        .frame(width: 44, height: 44)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(playlist.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Theme.foreground)
                                            .lineLimit(1)
                                        let c = Int(playlist.trackCount)
                                        Text("\(c) \(YMTimeFormat.plural(c, one: "трек", few: "трека", many: "треков"))")
                                            .font(.caption)
                                            .foregroundStyle(Theme.foregroundDim)
                                    }
                                    Spacer()
                                    if isAddingToKind == playlist.kind {
                                        ProgressView().tint(appState.settings.accentColor)
                                    } else {
                                        Image(systemName: "plus.circle")
                                            .foregroundStyle(appState.settings.accentColor)
                                    }
                                }
                            }
                            .disabled(isAddingToKind != nil)
                            .listRowBackground(Theme.surface)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Добавить в плейлист")
            .navigationBarTitleDisplayMode(.inline)
            .overlay(alignment: .top) {
                ToastOverlayView(message: appState.toastMessage)
                    .animation(.easeInOut(duration: 0.22), value: appState.toastMessage)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .alert("Новый плейлист", isPresented: $showCreateAlert) {
                TextField("Название плейлиста", text: $newPlaylistTitle)
                Button("Отмена", role: .cancel) {}
                Button("Создать и добавить") {
                    let name = newPlaylistTitle
                    Task {
                        if let created = await appState.createPlaylist(title: name) {
                            await addTrack(to: created)
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
        .tint(appState.settings.accentColor)
    }

    private func addTrack(to playlist: YMPlaylist) async {
        guard let uid = appState.profile?.uid else { return }
        isAddingToKind = playlist.kind
        do {
            try await appState.api.playlistInsertTrack(
                uid: uid,
                kind: playlist.kind,
                trackId: track.baseId,
                albumId: track.albumId
            )
            appState.incrementPlaylistTrackCount(kind: playlist.kind)
            appState.showToast("Добавлено в «\(playlist.title)»")
            dismiss()
        } catch {
            appState.showToast("Не удалось добавить в плейлист")
        }
        isAddingToKind = nil
    }
}

// MARK: - Track Info Sheet (mashiro "О треке")

struct TrackInfoSheetView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @Environment(\.dismiss) private var dismiss

    let track: YMTrack

    @State private var info: YMTrackInfo?
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        CachedAsyncImage(urlString: track.coverURL, cornerRadius: 10)
                            .frame(width: 60, height: 60)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(track.title)
                                .font(.headline)
                                .foregroundStyle(Theme.foreground)
                            Text(track.artistNames)
                                .font(.subheadline)
                                .foregroundStyle(Theme.foregroundDim)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Theme.surface)
                }

                if let stream = player.currentStreamInfo,
                   stream.trackId == track.id || stream.trackId == track.baseId {
                    Section("Аудиопоток") {
                        infoRow("Качество", stream.qualityBadge)
                        infoRow("Кодек", stream.codec.uppercased())
                        if stream.bitrate > 0 {
                            infoRow("Битрейт", "\(stream.bitrate) kbps")
                        }
                        infoRow("Источник", stream.source)
                    }
                }

                Section("Метаданные") {
                    if isLoading {
                        HStack {
                            ProgressView().tint(appState.settings.accentColor)
                            Text("Загружаем данные...")
                                .font(.subheadline)
                                .foregroundStyle(Theme.foregroundDim)
                        }
                        .listRowBackground(Theme.surface)
                    } else if let info {
                        if let version = info.version { infoRow("Версия", version) }
                        if let album = info.album { infoRow("Альбом", album) }
                        if let year = info.year, year > 0 { infoRow("Год", String(year)) }
                        if let date = info.releaseDate { infoRow("Дата релиза", date) }
                        if let genre = info.genre { infoRow("Жанр", genre) }
                        if let label = info.label { infoRow("Лейбл", label) }
                        if let source = info.source { infoRow("Дистрибьютор", source) }
                        if !info.composers.isEmpty { infoRow("Композиторы", info.composers.joined(separator: ", ")) }
                        if !info.lyricists.isEmpty { infoRow("Авторы текста", info.lyricists.joined(separator: ", ")) }
                        infoRow("Длительность", track.formattedDuration)
                        infoRow("ID трека", track.id)
                    } else {
                        infoRow("ID трека", track.id)
                        infoRow("Длительность", track.formattedDuration)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("О треке")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
        .tint(appState.settings.accentColor)
        .task {
            if track.isExternal {
                isLoading = false
                return
            }
            isLoading = true
            info = try? await appState.api.trackInfo(trackId: track.baseId)
            isLoading = false
        }
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(Theme.foregroundDim)
            Spacer()
            Text(value)
                .font(.subheadline)
                .foregroundStyle(Theme.foreground)
                .multilineTextAlignment(.trailing)
        }
        .listRowBackground(Theme.surface)
    }
}
