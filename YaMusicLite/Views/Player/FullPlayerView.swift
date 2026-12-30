import AVKit
import SwiftUI
import UIKit

private struct PlayerScrollOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct FullPlayerView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    @State private var showLyricsSheet = false
    @State private var showQueueSheet = false
    @State private var showSleepSheet = false
    @State private var showSimilarSheet = false
    @State private var showAddPlaylistSheet = false
    @State private var showTrackInfoSheet = false
    @State private var showCoverViewer = false
    @State private var artworkDragOffset: CGFloat = 0

    @State private var inlineLyrics: YMLyrics?
    @State private var isScrolledToTop: Bool = true
    @State private var dragStartedAtTop: Bool? = nil
    @State private var dismissDragOffset: CGFloat = 0
    @State private var hasTriggeredSwipeDismiss = false

    var body: some View {
        GeometryReader { geo in
            Group {
                if let track = player.currentTrack {
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 0) {
                            // Top anchor to measure pull-down overscroll for swipe-to-dismiss
                            GeometryReader { anchorGeo in
                                Color.clear.preference(
                                    key: PlayerScrollOffsetKey.self,
                                    value: anchorGeo.frame(in: .named("playerScroll")).minY
                                )
                            }
                            .frame(height: 0)

                            // PAGE 1 (exact screen height): Clean, distraction-free player only
                            mainPlayerPage(track: track, size: geo.size)
                                .frame(width: geo.size.width, height: geo.size.height)

                            // BELOW THE FOLD (hidden past the bottom safe area until user scrolls down):
                            // Optional live mini-lyrics card + clean bottom dock
                            belowFoldSection(track: track)
                                .padding(.horizontal, 22)
                                .padding(.top, max(26, geo.safeAreaInsets.bottom + 18))
                                .padding(.bottom, 44)
                        }
                        .frame(width: geo.size.width)
                    }
                    .coordinateSpace(name: "playerScroll")
                    .onPreferenceChange(PlayerScrollOffsetKey.self) { minY in
                        isScrolledToTop = (minY >= -8)
                    }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 12, coordinateSpace: .global)
                            .onChanged { value in
                                let dx = value.translation.width
                                let dy = value.translation.height
                                if dragStartedAtTop == nil {
                                    dragStartedAtTop = isScrolledToTop
                                }
                                guard dragStartedAtTop == true, dy > 0, dy > abs(dx) * 1.25 else {
                                    if dismissDragOffset != 0 {
                                        dismissDragOffset = 0
                                    }
                                    return
                                }
                                dismissDragOffset = dy * 0.75
                            }
                            .onEnded { value in
                                let startedAtTop = dragStartedAtTop == true
                                dragStartedAtTop = nil
                                let dx = value.translation.width
                                let dy = value.translation.height
                                let predictedY = value.predictedEndTranslation.height

                                if startedAtTop
                                    && dy > 0
                                    && dy > abs(dx) * 1.15
                                    && (dy > 75 || predictedY > 160)
                                    && !hasTriggeredSwipeDismiss {
                                    hasTriggeredSwipeDismiss = true
                                    let feedback = UIImpactFeedbackGenerator(style: .light)
                                    feedback.impactOccurred()
                                    dismiss()
                                } else if dismissDragOffset != 0 {
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                        dismissDragOffset = 0
                                    }
                                }
                            }
                    )
                    .frame(width: geo.size.width, height: geo.size.height)
                    .task(id: "\(track.id)_\(settings.showPlayerMiniLyrics)") {
                        await loadInlineLyricsIfNeeded(for: track)
                    }
                } else {
                    VStack(spacing: 12) {
                        Text("Нет активного трека")
                            .foregroundStyle(Theme.foregroundDim)
                        Button("Закрыть") { dismiss() }
                            .foregroundStyle(settings.accentColor)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                }
            }
            .background {
                PlayerAmbientBackdrop(
                    coverURL: player.currentTrack?.coverURL,
                    dominantColor: player.dominantColor,
                    width: geo.size.width,
                    height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
                )
                .ignoresSafeArea()
            }
            .offset(y: dismissDragOffset)
            .clipShape(RoundedRectangle(cornerRadius: dismissDragOffset > 4 ? 28 : 0, style: .continuous))
        }
        .sheet(isPresented: $showLyricsSheet) {
            if let track = player.currentTrack {
                LyricsSheetView(track: track)
                    .environmentObject(appState)
                    .environmentObject(player)
                    .environmentObject(settings)
            }
        }
        .sheet(isPresented: $showQueueSheet) {
            QueueSheetView()
                .environmentObject(appState)
                .environmentObject(player)
                .environmentObject(settings)
        }
        .sheet(isPresented: $showSleepSheet) {
            SleepTimerSheetView()
                .environmentObject(player)
                .environmentObject(settings)
        }
        .sheet(isPresented: $showSimilarSheet) {
            if let track = player.currentTrack {
                SimilarTracksSheetView(track: track)
                    .environmentObject(appState)
                    .environmentObject(player)
                    .environmentObject(settings)
            }
        }
        .sheet(isPresented: $showAddPlaylistSheet) {
            if let track = player.currentTrack {
                AddToPlaylistSheetView(track: track)
                    .environmentObject(appState)
                    .environmentObject(settings)
            }
        }
        .sheet(isPresented: $showTrackInfoSheet) {
            if let track = player.currentTrack {
                TrackInfoSheetView(track: track)
                    .environmentObject(appState)
                    .environmentObject(player)
                    .environmentObject(settings)
            }
        }
        .fullScreenCover(isPresented: $showCoverViewer) {
            let cover = player.currentTrack?.coverURLLarge ?? player.currentTrack?.coverURL
            FullScreenImageViewer(imageURLs: [cover].compactMap { $0 }, title: player.currentTrack?.title)
        }
        .overlay(alignment: .top) {
            ToastOverlayView(message: appState.toastMessage)
                .animation(.easeInOut(duration: 0.22), value: appState.toastMessage)
        }
    }

    // MARK: - Main Player Page (100% viewport height, clean like Screenshot #3)

    private func mainPlayerPage(track: YMTrack, size: CGSize) -> some View {
        let artworkSize = min(size.width - 48, max(200, size.height * 0.40))

        return VStack(spacing: 0) {
            // Subtle top grabber bar + header
            VStack(spacing: 6) {
                Capsule()
                    .fill(Color.white.opacity(0.28))
                    .frame(width: 36, height: 4)
                    .padding(.top, 8)

                topHeaderBar(track: track)
            }

            Spacer(minLength: 10)

            // Artwork (tap to view full-screen, swipe left/right to switch tracks)
            CachedAsyncImage(urlString: track.coverURLLarge ?? track.coverURL, cornerRadius: 20)
                .frame(width: artworkSize, height: artworkSize)
                .shadow(color: .black.opacity(0.6), radius: 28, y: 14)
                .offset(x: artworkDragOffset)
                .onTapGesture {
                    if (track.coverURLLarge ?? track.coverURL) != nil {
                        showCoverViewer = true
                    }
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 22)
                        .onChanged { value in
                            guard abs(value.translation.width) > abs(value.translation.height) * 1.25 else { return }
                            artworkDragOffset = max(-72, min(72, value.translation.width * 0.45))
                        }
                        .onEnded { value in
                            let dx = value.translation.width
                            let dy = value.translation.height
                            let predicted = value.predictedEndTranslation.width
                            if abs(dx) > abs(dy) * 1.25 && (abs(dx) > 54 || abs(predicted) > 110) {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                if dx < 0 {
                                    Task { await player.next(autoFinished: false) }
                                } else {
                                    Task { await player.previous(forceTrackSwitch: true) }
                                }
                            }
                            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                artworkDragOffset = 0
                            }
                        }
                )

            Spacer(minLength: 18)

            // Track Title + Artist + Like / Dislike
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(track.title)
                        .font(.title3.bold())
                        .foregroundStyle(Color.white)
                        .lineLimit(2)

                    if track.artists.count > 1 {
                        Menu {
                            ForEach(track.artists) { artist in
                                Button {
                                    appState.navigateFromPlayer(to: .artist(artist.id, artist.name))
                                } label: {
                                    Label(artist.name, systemImage: "person.circle")
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(track.artistNames)
                                    .font(.subheadline)
                                    .foregroundStyle(Color.white.opacity(0.68))
                                    .lineLimit(1)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(Color.white.opacity(0.45))
                            }
                        }
                    } else if let firstArtist = track.artists.first {
                        Button {
                            appState.navigateFromPlayer(to: .artist(firstArtist.id, firstArtist.name))
                        } label: {
                            Text(track.artistNames)
                                .font(.subheadline)
                                .foregroundStyle(Color.white.opacity(0.68))
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text(track.artistNames)
                            .font(.subheadline)
                            .foregroundStyle(Color.white.opacity(0.68))
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                if player.isWave && !track.isExternal {
                    Button {
                        Task { await appState.dislikeTrack(track) }
                    } label: {
                        Image(systemName: appState.isDisliked(track) ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                            .font(.system(size: 18))
                            .foregroundStyle(appState.isDisliked(track) ? Theme.danger : Color.white.opacity(0.6))
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    Task { await appState.toggleLike(track) }
                } label: {
                    Image(systemName: appState.isLiked(track) ? "heart.fill" : "heart")
                        .font(.system(size: 22))
                        .foregroundStyle(appState.isLiked(track) ? settings.accentColor : Color.white.opacity(0.78))
                        .frame(width: 42, height: 42)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)

            // Interactive Tap + Drag Scrubber (isolated to observe player.progress only)
            PlayerScrubberView(
                progress: player.progress,
                fallbackDuration: track.durationSeconds,
                accentColor: settings.accentColor,
                onSeek: { target in
                    player.seek(to: target)
                }
            )
            .padding(.horizontal, 24)
            .padding(.top, 16)

            // Transport Controls
            HStack(spacing: 0) {
                Button {
                    player.toggleShuffle()
                } label: {
                    Image(systemName: "shuffle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(player.isShuffle ? settings.accentColor : Color.white.opacity(0.62))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    Task { await player.previous() }
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 27))
                        .foregroundStyle(Color.white)
                        .frame(width: 52, height: 52)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    player.togglePlayPause()
                } label: {
                    ZStack {
                        Circle()
                            .fill(Color.white)
                            .frame(width: 68, height: 68)

                        if player.isLoadingTrack {
                            ProgressView()
                                .tint(.black)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 28, weight: .bold))
                                .foregroundStyle(Color.black)
                                .offset(x: player.isPlaying ? 0 : 2)
                        }
                    }
                    .background {
                        Circle()
                            .fill(player.dominantColor.opacity(0.32))
                            .frame(width: 84, height: 84)
                            .blur(radius: 12)
                    }
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    Task { await player.next(autoFinished: false) }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 27))
                        .foregroundStyle(Color.white)
                        .frame(width: 52, height: 52)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    player.cycleRepeatMode()
                } label: {
                    Image(systemName: player.repeatMode.iconName)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(player.repeatMode == .off ? Color.white.opacity(0.62) : settings.accentColor)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)

            Spacer(minLength: 10)

            // Native AirPlay / Audio output picker (entire pill forwards hitTest to AVRoutePickerView's button)
            VStack(spacing: 10) {
                HStack(spacing: 7) {
                    Image(systemName: "airplayaudio")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.78))
                    Text("Вывод звука")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.white.opacity(0.72))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Color.white.opacity(0.08))
                .clipShape(Capsule())
                .overlay {
                    AirPlayRoutePickerView(activeTintColor: UIColor(settings.accentColor))
                        .opacity(0.015)
                }

                Capsule()
                    .fill(Color.white.opacity(0.24))
                    .frame(width: 34, height: 4)
            }
            .padding(.bottom, 10)
        }
    }

    // MARK: - Top Header with Quality, "без цензуры" pill, and Full Mashiro "..." Menu

    private func topHeaderBar(track: YMTrack) -> some View {
        HStack(alignment: .center) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)

            Spacer()

            VStack(spacing: 5) {
                Text(player.isWave ? player.stationName.uppercased() : "СЕЙЧАС ИГРАЕТ")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.1)
                    .foregroundStyle(Color.white.opacity(0.82))
                    .lineLimit(1)

                HStack(spacing: 6) {
                    if let extLabel = track.externalSourceLabel {
                        let isYT = track.id.hasPrefix("yt:")
                        Text(extLabel.uppercased())
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(isYT ? Color(hex: 0xFF5A5F) : Color(hex: 0xFF7A29))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background((isYT ? Color(hex: 0xFF5A5F) : Color(hex: 0xFF7A29)).opacity(0.18))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    } else if let stream = player.currentStreamInfo {
                        if stream.isCensorReplaced {
                            Text("без цензуры")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Theme.censorForeground)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 3)
                                .background(Theme.censorBackground)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .stroke(Theme.censorForeground.opacity(0.28), lineWidth: 0.7)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        } else {
                            Text(stream.qualityBadge)
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color.white.opacity(0.85))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Color.white.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }

                    if abs(settings.playbackSpeed - 1.0) > 0.01 {
                        Text(String(format: "%.2gx", settings.playbackSpeed))
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundStyle(settings.accentColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(settings.accentColor.opacity(0.18))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                }
            }

            Spacer()

            // "..." track action menu (cleanly hides Yandex-only items for SC/YT tracks)
            Menu {
                Button {
                    Task { await appState.toggleLike(track) }
                } label: {
                    Label(
                        appState.isLiked(track) ? "Убрать из любимого" : "Нравится",
                        systemImage: appState.isLiked(track) ? "heart.slash" : "heart"
                    )
                }

                if !track.isExternal {
                    Button {
                        Task {
                            await player.startWave(
                                station: "track:\(track.baseId)",
                                name: "Волна по треку"
                            )
                            appState.showToast("Запущена волна по треку")
                        }
                    } label: {
                        Label("Моя волна по треку", systemImage: "waveform")
                    }

                    if track.artists.count > 1 {
                        Menu {
                            ForEach(track.artists) { artist in
                                Button {
                                    Task {
                                        await player.startWave(
                                            station: "artist:\(artist.id)",
                                            name: "Волна: \(artist.name)"
                                        )
                                        appState.showToast("Волна по артисту \(artist.name)")
                                    }
                                } label: {
                                    Text(artist.name)
                                }
                            }
                        } label: {
                            Label("Волна по артисту", systemImage: "waveform.path")
                        }
                    } else if let firstArtist = track.artists.first {
                        Button {
                            Task {
                                await player.startWave(
                                    station: "artist:\(firstArtist.id)",
                                    name: "Волна: \(firstArtist.name)"
                                )
                                appState.showToast("Волна по артисту \(firstArtist.name)")
                            }
                        } label: {
                            Label("Волна по артисту (\(firstArtist.name))", systemImage: "waveform.path")
                        }
                    }

                    Button {
                        showSimilarSheet = true
                    } label: {
                        Label("Похожие треки", systemImage: "sparkles")
                    }
                }

                Divider()

                Button {
                    player.playNext(track)
                    appState.showToast("Сыграет следующим")
                } label: {
                    Label("Играть следующим", systemImage: "text.line.first.and.arrowtriangle.forward")
                }

                Button {
                    player.addToQueue(track)
                    appState.showToast("Добавлено в конец очереди")
                } label: {
                    Label("Добавить в конец очереди", systemImage: "text.append")
                }

                if !track.isExternal {
                    Button {
                        showAddPlaylistSheet = true
                    } label: {
                        Label("Добавить в плейлист", systemImage: "plus.rectangle.on.folder")
                    }
                }

                Divider()

                Button {
                    Task { await appState.toggleDownload(track) }
                } label: {
                    let isDL = appState.isDownloaded(track)
                    Label(
                        isDL ? "Удалить с iPhone" : "Скачать на iPhone",
                        systemImage: isDL ? "trash" : "arrow.down.circle"
                    )
                }

                if let shareURL = shareURLForTrack(track) {
                    ShareLink(item: shareURL) {
                        Label("Поделиться", systemImage: "square.and.arrow.up")
                    }
                }

                Button {
                    showLyricsSheet = true
                } label: {
                    Label("Показать текст песни", systemImage: "quote.bubble")
                }

                if (track.coverURLLarge ?? track.coverURL) != nil {
                    Button {
                        showCoverViewer = true
                    } label: {
                        Label("Открыть обложку", systemImage: "photo")
                    }
                }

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
                    Label(String(format: "Скорость (%.2gx)", settings.playbackSpeed), systemImage: "speedometer")
                }

                Divider()

                if let albumId = track.albumId {
                    Button {
                        appState.navigateFromPlayer(to: .album(albumId, track.albumTitle))
                    } label: {
                        Label("Перейти к альбому", systemImage: "square.stack")
                    }
                }

                if track.artists.count > 1 {
                    Menu {
                        ForEach(track.artists) { artist in
                            Button {
                                appState.navigateFromPlayer(to: .artist(artist.id, artist.name))
                            } label: {
                                Text(artist.name)
                            }
                        }
                    } label: {
                        Label("Перейти к исполнителю", systemImage: "person.circle")
                    }
                } else if let firstArtist = track.artists.first {
                    Button {
                        appState.navigateFromPlayer(to: .artist(firstArtist.id, firstArtist.name))
                    } label: {
                        Label("Перейти к исполнителю", systemImage: "person.circle")
                    }
                }

                if settings.censorBypassEnabled && player.isCensorAvailableForCurrent {
                    Button {
                        Task {
                            let prefersOrig = await player.toggleCensorVersionForCurrent()
                            appState.showToast(prefersOrig ? "Переключено на оригинал Яндекса" : "Включена версия без цензуры")
                        }
                    } label: {
                        Label(
                            player.currentStreamInfo?.isCensorReplaced == true
                                ? "Слушать оригинал Яндекса"
                                : "Подменить версией без цензуры",
                            systemImage: "arrow.triangle.2.circlepath"
                        )
                    }
                }

                Button {
                    showTrackInfoSheet = true
                } label: {
                    Label("О треке", systemImage: "info.circle")
                }

                if !track.isExternal {
                    Divider()

                    Button(role: .destructive) {
                        Task { await appState.dislikeTrack(track) }
                    } label: {
                        Label("Не нравится", systemImage: "hand.thumbsdown")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
                    .frame(width: 40, height: 40)
            }
        }
        .padding(.horizontal, 18)
    }

    private func shareURLForTrack(_ track: YMTrack) -> URL? {
        if track.id.hasPrefix("yt:") {
            return URL(string: "https://youtu.be/\(String(track.id.dropFirst(3)))")
        }
        if track.id.hasPrefix("sc:") {
            let q = YMURLHelper.encodeQueryComponent("\(track.artistNames) \(track.title)")
            return URL(string: "https://soundcloud.com/search?q=\(q)")
        }
        return URL(string: "https://music.yandex.ru/track/\(track.baseId)")
    }

    // MARK: - Below-the-fold Tray (Hidden just below screen edge, like Screenshot #4)

    private func belowFoldSection(track: YMTrack) -> some View {
        VStack(spacing: 18) {
            if settings.showPlayerMiniLyrics {
                InlineMiniLyricsCard(
                    progress: player.progress,
                    inlineLyrics: inlineLyrics,
                    dominantColor: player.dominantColor,
                    onTap: { showLyricsSheet = true }
                )
            }

            // Sleek Glass Bottom Controls Bar (Lyrics, Queue, Sleep Timer)
            HStack(spacing: 0) {
                dockItem(icon: "quote.bubble", title: "Текст", highlighted: false) {
                    showLyricsSheet = true
                }

                dockItem(icon: "list.bullet", title: "Очередь", highlighted: false) {
                    showQueueSheet = true
                }

                Button {
                    showSleepSheet = true
                } label: {
                    VStack(spacing: 5) {
                        Image(systemName: "timer")
                            .font(.system(size: 16, weight: .medium))
                        if case .minutes = player.sleepTimerOption, let endDate = player.sleepTimerEndDate {
                            Text(endDate, style: .timer)
                                .font(.caption2.weight(.medium).monospacedDigit())
                                .lineLimit(1)
                        } else {
                            Text(player.sleepTimerOption == .endOfTrack ? "До конца" : "Таймер")
                                .font(.caption2.weight(.medium))
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(player.sleepTimerOption != .off ? settings.accentColor : Color.white.opacity(0.78))
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .background(Color.white.opacity(0.07))
            .overlay(
                Capsule().stroke(Color.white.opacity(0.11), lineWidth: 0.8)
            )
            .clipShape(Capsule())
        }
    }

    private func dockItem(icon: String, title: String, highlighted: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .medium))
                Text(title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(highlighted ? settings.accentColor : Color.white.opacity(0.78))
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func loadInlineLyricsIfNeeded(for track: YMTrack) async {
        inlineLyrics = nil
        guard settings.showPlayerMiniLyrics else { return }
        let token = await appState.api.currentToken()
        let result = try? await appState.lyricsService.fetchLyrics(for: track, token: token)
        if !Task.isCancelled && player.currentTrack?.id == track.id {
            inlineLyrics = result
        }
    }
}

// MARK: - Isolated Subviews (Prevent 4Hz full-player redraws)

private struct PlayerAmbientBackdrop: View {
    let coverURL: String?
    let dominantColor: Color
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        ZStack {
            Color.black

            if let coverURL {
                // Uses 200x200 coverURL for blur(84) -> visually identical, ~25x less GPU work
                CachedAsyncImage(urlString: coverURL, cornerRadius: 0)
                    .frame(width: width, height: height)
                    .blur(radius: 80)
                    .scaleEffect(1.25)
                    .opacity(0.45)
            }

            LinearGradient(
                colors: [
                    dominantColor.opacity(0.42),
                    Color.black.opacity(0.55),
                    Color.black.opacity(0.92)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .frame(width: width, height: height)
        .clipped()
    }
}

private struct PlayerScrubberView: View {
    @ObservedObject var progress: PlaybackProgress
    let fallbackDuration: Double
    let accentColor: Color
    let onSeek: (Double) -> Void

    @State private var isDragging = false
    @State private var dragProgress: Double = 0

    private var effectiveDuration: Double {
        max(1, progress.duration > 0 ? progress.duration : fallbackDuration)
    }

    private var currentFraction: Double {
        if isDragging {
            return dragProgress
        }
        return min(1, max(0, progress.currentTime / effectiveDuration))
    }

    private var displayedSeconds: Double {
        isDragging ? dragProgress * effectiveDuration : progress.currentTime
    }

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { geo in
                let width = max(1, geo.size.width)
                let fillWidth = width * currentFraction
                let barHeight: CGFloat = isDragging ? 7 : 4.5
                let knobSize: CGFloat = isDragging ? 15 : 11

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.22))
                        .frame(height: barHeight)

                    Capsule()
                        .fill(Color.white)
                        .frame(width: max(barHeight, fillWidth), height: barHeight)

                    Circle()
                        .fill(Color.white)
                        .frame(width: knobSize, height: knobSize)
                        .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                        .offset(x: max(0, min(width - knobSize, fillWidth - knobSize / 2)))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            if !isDragging {
                                isDragging = true
                            }
                            let fraction = max(0, min(1, value.location.x / width))
                            dragProgress = fraction
                        }
                        .onEnded { value in
                            let fraction = max(0, min(1, value.location.x / width))
                            let targetSeconds = fraction * effectiveDuration
                            isDragging = false
                            let feedback = UIImpactFeedbackGenerator(style: .light)
                            feedback.impactOccurred()
                            onSeek(targetSeconds)
                        }
                )
                .animation(.easeOut(duration: 0.14), value: isDragging)
            }
            .frame(height: 28)

            HStack {
                Text(YMTimeFormat.mmss(displayedSeconds))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.62))
                Spacer()
                Text("-\(YMTimeFormat.mmss(max(0, effectiveDuration - displayedSeconds)))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.62))
            }
        }
    }
}

private struct InlineMiniLyricsCard: View {
    @ObservedObject var progress: PlaybackProgress
    let inlineLyrics: YMLyrics?
    let dominantColor: Color
    let onTap: () -> Void

    private var activeLyricIndex: Int? {
        guard let inlineLyrics, inlineLyrics.synced else { return nil }
        let currentMs = Int64(progress.currentTime * 1000)
        var matched: Int?
        for (idx, line) in inlineLyrics.lines.enumerated() {
            if line.timeMs <= currentMs + 250 {
                matched = idx
            } else {
                break
            }
        }
        return matched
    }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 8) {
                if let lyrics = inlineLyrics, !lyrics.lines.isEmpty {
                    let focusIdx = activeLyricIndex ?? 0
                    let prevLine = focusIdx > 0 ? lyrics.lines[focusIdx - 1].text : nil
                    let curLine = lyrics.lines[min(focusIdx, lyrics.lines.count - 1)].text
                    let nextLine = (focusIdx + 1 < lyrics.lines.count) ? lyrics.lines[focusIdx + 1].text : nil

                    if let prevLine, !prevLine.isEmpty {
                        Text(prevLine)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.white.opacity(0.4))
                            .lineLimit(1)
                    }

                    Text(curLine.isEmpty ? "..." : curLine)
                        .font(.headline.bold())
                        .foregroundStyle(Color.white)
                        .shadow(color: dominantColor.opacity(0.7), radius: 10)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)

                    if let nextLine, !nextLine.isEmpty {
                        Text(nextLine)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Color.white.opacity(0.4))
                            .lineLimit(1)
                    }
                } else {
                    HStack(spacing: 8) {
                        Image(systemName: "quote.bubble")
                        Text("Открыть текст песни и Genius")
                            .font(.subheadline.weight(.medium))
                    }
                    .foregroundStyle(Color.white.opacity(0.7))
                    .padding(.vertical, 8)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .padding(.horizontal, 18)
            .background(Color.white.opacity(0.07))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.white.opacity(0.11), lineWidth: 0.8)
            )
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

private final class FullHitRoutePickerView: AVRoutePickerView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard bounds.contains(point), !isHidden, isUserInteractionEnabled else { return nil }
        if let button = subviews.first(where: { $0 is UIButton }) {
            return button
        }
        return super.hitTest(point, with: event)
    }
}

private struct AirPlayRoutePickerView: UIViewRepresentable {
    let activeTintColor: UIColor

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = FullHitRoutePickerView()
        picker.tintColor = .clear
        picker.activeTintColor = activeTintColor
        picker.prioritizesVideoDevices = false
        picker.backgroundColor = .clear
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.activeTintColor = activeTintColor
    }
}
