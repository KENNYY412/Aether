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

    private var isCurrent: Bool {
        player.currentTrack?.id == track.id
    }

    var body: some View {
        HStack(spacing: 12) {
            if let indexLabel {
                Text(indexLabel)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(isCurrent ? settings.accentColor : Theme.foregroundFaint)
                    .frame(width: 24, alignment: .trailing)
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
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(settings.accentColor)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(track.title)
                    .font(.subheadline.weight(isCurrent ? .semibold : .medium))
                    .foregroundStyle(isCurrent ? settings.accentColor : (track.available ? Theme.foreground : Theme.foregroundFaint))
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if let extLabel = track.externalSourceLabel {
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

            Spacer(minLength: 8)

            if !track.isExternal {
                Button {
                    Task { await appState.toggleLike(track) }
                } label: {
                    Image(systemName: appState.isLiked(track) ? "heart.fill" : "heart")
                        .font(.system(size: 15))
                        .foregroundStyle(appState.isLiked(track) ? settings.accentColor : Theme.foregroundFaint)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
            }

            Text(track.formattedDuration)
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.foregroundFaint)
                .frame(minWidth: 34, alignment: .trailing)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 4)
        .background(isCurrent ? Color.white.opacity(0.06) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            if isCurrent {
                player.togglePlayPause()
            } else {
                onTap()
            }
        }
        .contextMenu {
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

            if !track.isExternal {
                Button {
                    Task { await appState.toggleLike(track) }
                } label: {
                    Label(
                        appState.isLiked(track) ? "Убрать из любимого" : "Мне нравится",
                        systemImage: appState.isLiked(track) ? "heart.slash" : "heart"
                    )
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

            if !track.isExternal {
                Button(role: .destructive) {
                    Task { await appState.dislikeTrack(track) }
                } label: {
                    Label("Не нравится", systemImage: "hand.thumbsdown")
                }
            }
        }
    }
}
