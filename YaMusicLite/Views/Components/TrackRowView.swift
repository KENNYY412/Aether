import SwiftUI

struct TrackRowView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore

    let track: YMTrack
    var showArtwork: Bool = true
    var indexLabel: String? = nil
    let onTap: () -> Void
    var onOpenArtist: ((YMArtist) -> Void)? = nil
    var onOpenAlbum: ((String, String?) -> Void)? = nil
    var onRemoveFromPlaylist: (() -> Void)? = nil
    var onAddToPlaylist: ((YMTrack) -> Void)? = nil

    private var isCurrent: Bool {
        player.currentTrack?.id == track.id
    }

    private var shareURL: URL? {
        if track.id.hasPrefix("yt:") {
            return URL(string: "https://youtu.be/\(String(track.id.dropFirst(3)))")
        }
        if track.id.hasPrefix("sc:") {
            let q = YMURLHelper.encodeQueryComponent("\(track.artistNames) \(track.title)")
            return URL(string: "https://soundcloud.com/search?q=\(q)")
        }
        return URL(string: "https://music.yandex.ru/track/\(track.baseId)")
    }

    var body: some View {
        HStack(spacing: 11) {
            if let num = indexLabel {
                Text(num)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(isCurrent ? settings.accentColor : Theme.foregroundFaint)
                    .frame(width: 24, alignment: .center)
            }

            if showArtwork {
                ZStack {
                    CachedAsyncImage(urlString: track.coverURL, cornerRadius: 8)
                        .frame(width: 46, height: 46)

                    if isCurrent {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.black.opacity(0.45))
                            .frame(width: 46, height: 46)
                        Image(systemName: player.isPlaying ? "waveform" : "pause.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(settings.accentColor)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    let primaryTitleColor = isCurrent
                        ? settings.accentColor
                        : (track.available ? Theme.foreground : Theme.foregroundFaint)
                    let mutedTitleColor = isCurrent
                        ? settings.accentColor.opacity(0.6)
                        : Theme.foregroundFaint
                    Text(Theme.styledTrackTitle(track.title, primary: primaryTitleColor, muted: mutedTitleColor))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)

                    if appState.isDownloading(track) {
                        ProgressView()
                            .scaleEffect(0.6)
                            .frame(width: 14, height: 14)
                            .tint(settings.accentColor)
                    } else if appState.isDownloaded(track) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Theme.success)
                    }
                }

                HStack(spacing: 6) {
                    if !track.available && !track.isExternal {
                        Text("найти SC/YT")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(settings.accentColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(settings.accentColor.opacity(0.16))
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .fixedSize()
                    } else if let extLabel = track.externalSourceLabel {
                        let isYT = track.id.hasPrefix("yt:")
                        Text(extLabel)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(isYT ? Color(hex: 0xFF5A5F) : Color(hex: 0xFF7A29))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background((isYT ? Color(hex: 0xFF5A5F) : Color(hex: 0xFF7A29)).opacity(0.16))
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .fixedSize()
                    } else if appState.hasUncensoredVersion(track) {
                        Text("без цензуры")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(Theme.censorForeground)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Theme.censorBackground)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .stroke(Theme.censorForeground.opacity(0.28), lineWidth: 0.6)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .fixedSize()
                    }

                    Text(track.artistNames)
                        .font(.caption)
                        .foregroundStyle(Theme.foregroundDim)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            Menu {
                trackMenuItems
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.foregroundFaint)
                    .frame(width: 34, height: 38)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                Task { await appState.toggleLike(track) }
            } label: {
                Image(systemName: appState.isLiked(track) ? "heart.fill" : "heart")
                    .font(.system(size: 15))
                    .foregroundStyle(appState.isLiked(track) ? settings.accentColor : Theme.foregroundFaint)
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.leading, 4)
            .padding(.trailing, 2)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 4)
        .background(isCurrent ? Color.white.opacity(0.06) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            if !track.available && !track.isExternal && !appState.isDownloaded(track) {
                appState.showToast("Трек удален - ищем на SoundCloud и YouTube")
                appState.searchExternalFromUnavailable(track)
            } else if isCurrent {
                player.togglePlayPause()
            } else {
                onTap()
            }
        }
        .contextMenu {
            trackMenuItems
        }
    }

    @ViewBuilder
    private var trackMenuItems: some View {
        Button {
            player.playNext(track)
            appState.showToast("Сыграет следующим")
        } label: {
            Label("Играть следующим", systemImage: "text.line.first.and.arrowtriangle.forward")
        }

        Button {
            player.addToQueue(track)
            appState.showToast("Добавлено в очередь")
        } label: {
            Label("В конец очереди", systemImage: "text.append")
        }

        Button {
            Task { await appState.toggleLike(track) }
        } label: {
            Label(
                appState.isLiked(track) ? "Убрать из любимого" : "Мне нравится",
                systemImage: appState.isLiked(track) ? "heart.slash" : "heart"
            )
        }

        if track.available || track.isExternal || appState.isDownloaded(track) {
            Button {
                Task { await appState.toggleDownload(track) }
            } label: {
                let isDL = appState.isDownloaded(track)
                Label(
                    isDL ? "Удалить с iPhone" : "Скачать на iPhone",
                    systemImage: isDL ? "trash" : "arrow.down.circle"
                )
            }
        }

        if !track.available && !track.isExternal {
            Button {
                appState.searchExternalFromUnavailable(track)
            } label: {
                Label("Найти на SoundCloud / YouTube", systemImage: "globe")
            }
        }

        if !track.isExternal {
            Button {
                if let onAddToPlaylist {
                    onAddToPlaylist(track)
                } else {
                    appState.trackForPlaylistSheet = track
                }
            } label: {
                Label("Добавить в плейлист", systemImage: "plus.rectangle.on.folder")
            }

            Button {
                Task {
                    await player.startWave(station: "track:\(track.baseId)", name: "Волна по треку")
                    appState.showToast("Запущена волна по треку")
                }
            } label: {
                Label("Моя волна по треку", systemImage: "waveform")
            }
        }

        if let onRemoveFromPlaylist {
            Button(role: .destructive) {
                onRemoveFromPlaylist()
            } label: {
                Label("Убрать из плейлиста", systemImage: "minus.circle")
            }
        }

        if let onOpenArtist {
            if track.artists.count > 1 {
                Menu {
                    ForEach(track.artists) { artist in
                        Button {
                            onOpenArtist(artist)
                        } label: {
                            Text(artist.name)
                        }
                    }
                } label: {
                    Label("Перейти к артисту", systemImage: "person.circle")
                }
            } else if let firstArtist = track.artists.first {
                Button {
                    onOpenArtist(firstArtist)
                } label: {
                    Label("Перейти к артисту", systemImage: "person.circle")
                }
            }
        }

        if let albumId = track.albumId, let onOpenAlbum {
            Button {
                onOpenAlbum(albumId, track.albumTitle)
            } label: {
                Label("Открыть альбом", systemImage: "square.stack")
            }
        }

        if let shareURL {
            ShareLink(item: shareURL) {
                Label("Поделиться", systemImage: "square.and.arrow.up")
            }
        }

        if !track.isExternal && !appState.hasUncensoredVersion(track) {
            Button {
                Task { await appState.reportCensoredTrack(track) }
            } label: {
                Label("Сообщить о цензуре", systemImage: "exclamationmark.bubble")
            }
        }

        if !track.isExternal {
            Button(role: .destructive) {
                Task { await appState.dislikeTrack(track) }
            } label: {
                Label("Не нравится", systemImage: "hand.thumbsdown")
            }
        }
    }
}
