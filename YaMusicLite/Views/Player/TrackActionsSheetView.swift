import SwiftUI

enum PlayerPostActionSheet {
    case lyrics
    case similar
    case addToPlaylist
    case trackInfo
    case coverViewer
}

struct TrackActionsSheetView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    let track: YMTrack
    let shareURL: URL?
    let onSelectSheet: (PlayerPostActionSheet) -> Void

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                // Track Header
                HStack(spacing: 12) {
                    CachedAsyncImage(urlString: track.coverURL, cornerRadius: 10)
                        .frame(width: 48, height: 48)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(Theme.styledTrackTitle(track.title, primary: Theme.foreground, muted: Theme.foregroundFaint))
                            .font(.subheadline.weight(.bold))
                            .lineLimit(1)
                        Text(track.artistNames)
                            .font(.caption)
                            .foregroundStyle(Theme.foregroundDim)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)
                }
                .padding(.top, 6)

                // Quick Primary Action Tiles (1-tap, zero scroll needed)
                HStack(spacing: 8) {
                    let liked = appState.isLiked(track)
                    quickTile(
                        icon: liked ? "heart.fill" : "heart",
                        title: liked ? "Любимое" : "Нравится",
                        tint: liked ? settings.accentColor : Theme.foreground
                    ) {
                        Task { await appState.toggleLike(track) }
                        dismiss()
                    }

                    let isDL = appState.isDownloaded(track)
                    quickTile(
                        icon: isDL ? "checkmark.circle.fill" : "arrow.down.circle",
                        title: isDL ? "На iPhone" : "Скачать",
                        tint: isDL ? Theme.success : Theme.foreground
                    ) {
                        Task { await appState.toggleDownload(track) }
                        dismiss()
                    }

                    if !track.isExternal {
                        quickTile(
                            icon: "plus.rectangle.on.folder",
                            title: "Плейлист",
                            tint: Theme.foreground
                        ) {
                            onSelectSheet(.addToPlaylist)
                            dismiss()
                        }
                    }

                    if let shareURL {
                        ShareLink(item: shareURL) {
                            VStack(spacing: 6) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(Theme.foreground)
                                Text("Поделиться")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(Theme.foregroundDim)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Theme.surface)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Group 1: Wave & Discovery (Yandex tracks)
                if !track.isExternal {
                    actionGroup {
                        actionRow(icon: "waveform", title: "Моя волна по треку") {
                            dismiss()
                            Task {
                                await player.startWave(
                                    station: "track:\(track.baseId)",
                                    name: "Волна по треку"
                                )
                                appState.showToast("Запущена волна по треку")
                            }
                        }

                        if track.artists.count > 1 {
                            Divider().overlay(Theme.line)
                            Menu {
                                ForEach(track.artists) { artist in
                                    Button(artist.name) {
                                        dismiss()
                                        Task {
                                            await player.startWave(
                                                station: "artist:\(artist.id)",
                                                name: "Волна: \(artist.name)"
                                            )
                                            appState.showToast("Волна по артисту \(artist.name)")
                                        }
                                    }
                                }
                            } label: {
                                rowLabel(icon: "waveform.path", title: "Волна по артисту", showChevron: true)
                            }
                        } else if let firstArtist = track.artists.first {
                            Divider().overlay(Theme.line)
                            actionRow(icon: "waveform.path", title: "Волна по артисту (\(firstArtist.name))") {
                                dismiss()
                                Task {
                                    await player.startWave(
                                        station: "artist:\(firstArtist.id)",
                                        name: "Волна: \(firstArtist.name)"
                                    )
                                    appState.showToast("Волна по артисту \(firstArtist.name)")
                                }
                            }
                        }

                        Divider().overlay(Theme.line)
                        actionRow(icon: "sparkles", title: "Похожие треки") {
                            onSelectSheet(.similar)
                            dismiss()
                        }
                    }
                }

                // Group 2: Queue & Navigation
                actionGroup {
                    actionRow(icon: "text.line.first.and.arrowtriangle.forward", title: "Играть следующим") {
                        player.playNext(track)
                        appState.showToast("Сыграет следующим")
                        dismiss()
                    }

                    Divider().overlay(Theme.line)
                    actionRow(icon: "text.append", title: "Добавить в конец очереди") {
                        player.addToQueue(track)
                        appState.showToast("Добавлено в конец очереди")
                        dismiss()
                    }

                    if let albumId = track.albumId {
                        Divider().overlay(Theme.line)
                        actionRow(icon: "square.stack", title: "Перейти к альбому") {
                            dismiss()
                            appState.navigateFromPlayer(to: .album(albumId, track.albumTitle))
                        }
                    }

                    if track.artists.count > 1 {
                        Divider().overlay(Theme.line)
                        Menu {
                            ForEach(track.artists) { artist in
                                Button(artist.name) {
                                    dismiss()
                                    appState.navigateFromPlayer(to: .artist(artist.id, artist.name))
                                }
                            }
                        } label: {
                            rowLabel(icon: "person.circle", title: "Перейти к исполнителю", showChevron: true)
                        }
                    } else if let firstArtist = track.artists.first {
                        Divider().overlay(Theme.line)
                        actionRow(icon: "person.circle", title: "Перейти к исполнителю (\(firstArtist.name))") {
                            dismiss()
                            appState.navigateFromPlayer(to: .artist(firstArtist.id, firstArtist.name))
                        }
                    }
                }

                // Group 3: Lyrics, Speed, Cover, Censor, Track Info
                actionGroup {
                    actionRow(icon: "quote.bubble", title: "Показать текст песни") {
                        onSelectSheet(.lyrics)
                        dismiss()
                    }

                    if (track.coverURLLarge ?? track.coverURL) != nil {
                        Divider().overlay(Theme.line)
                        actionRow(icon: "photo", title: "Открыть обложку") {
                            onSelectSheet(.coverViewer)
                            dismiss()
                        }
                    }

                    Divider().overlay(Theme.line)
                    Menu {
                        ForEach(SettingsStore.speedOptions, id: \.self) { speed in
                            Button {
                                player.applyPlaybackSpeed(speed)
                                appState.showToast(String(format: "Скорость: %.2gx", speed))
                            } label: {
                                HStack {
                                    Text(String(format: "%.2gx", speed))
                                    if abs(settings.playbackSpeed - speed) < 0.01 {
                                        Image(systemName: "checkmark")
                                    }
                                }
                            }
                        }
                    } label: {
                        rowLabel(
                            icon: "speedometer",
                            title: String(format: "Скорость (%.2gx)", settings.playbackSpeed),
                            showChevron: true
                        )
                    }

                    if settings.censorBypassEnabled && player.isCensorAvailableForCurrent {
                        Divider().overlay(Theme.line)
                        actionRow(
                            icon: "arrow.triangle.2.circlepath",
                            title: player.currentStreamInfo?.isCensorReplaced == true
                                ? "Слушать оригинал Яндекса"
                                : "Подменить версией без цензуры"
                        ) {
                            dismiss()
                            Task {
                                let prefersOrig = await player.toggleCensorVersionForCurrent()
                                appState.showToast(prefersOrig ? "Переключено на оригинал Яндекса" : "Включена версия без цензуры")
                            }
                        }
                    } else if !track.isExternal && !appState.censorBypassTrackIDs.contains(track.baseId) && !appState.censorBypassTrackIDs.contains(track.id) {
                        Divider().overlay(Theme.line)
                        actionRow(icon: "exclamationmark.bubble", title: "Сообщить о цензуре") {
                            dismiss()
                            Task { await appState.reportCensoredTrack(track) }
                        }
                    }

                    Divider().overlay(Theme.line)
                    actionRow(icon: "info.circle", title: "О треке") {
                        onSelectSheet(.trackInfo)
                        dismiss()
                    }
                }

                // Group 4: Destructive
                if !track.isExternal {
                    actionGroup {
                        actionRow(icon: "hand.thumbsdown", title: "Не нравится", tint: Theme.danger) {
                            dismiss()
                            Task { await appState.dislikeTrack(track) }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 26)
        }
        .background(Theme.background.ignoresSafeArea())
        .overlay(alignment: .top) {
            ToastOverlayView(message: appState.toastMessage)
                .animation(.easeInOut(duration: 0.22), value: appState.toastMessage)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
        .tint(settings.accentColor)
    }

    private func quickTile(icon: String, title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(Theme.foregroundDim)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func actionGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 0) {
            content()
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
    }

    private func actionRow(
        icon: String,
        title: String,
        tint: Color = Theme.foreground,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            rowLabel(icon: icon, title: title, tint: tint, showChevron: false)
        }
        .buttonStyle(.plain)
    }

    private func rowLabel(
        icon: String,
        title: String,
        tint: Color = Theme.foreground,
        showChevron: Bool
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(tint == Theme.foreground ? Theme.foregroundDim : tint)
                .frame(width: 24)

            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(tint)
                .lineLimit(1)

            Spacer()

            if showChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.foregroundFaint)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}
