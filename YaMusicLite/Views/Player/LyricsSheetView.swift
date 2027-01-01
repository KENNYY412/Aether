import SwiftUI

private enum LyricsTab: String, CaseIterable, Identifiable {
    case lyrics = "Текст"
    case genius = "Genius"

    var id: String { rawValue }
}

struct LyricsSheetView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    let track: YMTrack

    @State private var activeTab: LyricsTab = .lyrics
    @State private var lyricsSource: LyricsSourcePreference = .auto
    @State private var lyrics: YMLyrics?
    @State private var lyricsError: String?
    @State private var isLoadingLyrics = false

    @State private var geniusSong: GeniusSongDetail?
    @State private var geniusError: String?
    @State private var isLoadingGenius = false

    private var activeTrack: YMTrack {
        player.currentTrack ?? track
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Источник", selection: $activeTab) {
                    ForEach(LyricsTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

                Group {
                    switch activeTab {
                    case .lyrics:
                        lyricsContent
                    case .genius:
                        geniusContent
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(activeTrack.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.title3)
                            .foregroundStyle(settings.accentColor)
                    }
                    .accessibilityLabel(player.isPlaying ? "Пауза" : "Играть")
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(settings.accentColor)
        .task(id: "\(activeTrack.id)_\(lyricsSource.rawValue)") {
            if activeTab == .genius {
                async let lyrTask: Void = loadLyrics(for: activeTrack, source: lyricsSource)
                async let genTask: Void = loadGenius(for: activeTrack)
                _ = await (lyrTask, genTask)
            } else {
                await loadLyrics(for: activeTrack, source: lyricsSource)
            }
        }
        .onChange(of: activeTrack.id) { _ in
            lyricsSource = .auto
            geniusSong = nil
            geniusError = nil
            isLoadingGenius = (activeTab == .genius)
        }
        .onChange(of: activeTab) { newTab in
            if newTab == .genius && geniusSong == nil && !isLoadingGenius {
                Task { await loadGenius(for: activeTrack) }
            }
        }
    }

    // MARK: - Synced / Plain Lyrics View

    @ViewBuilder
    private var lyricsContent: some View {
        VStack(spacing: 0) {
            // Manual lyrics provider switcher (Авто / LRCLIB / Яндекс / Genius)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LyricsSourcePreference.allCases) { src in
                        let selected = lyricsSource == src
                        Button {
                            lyricsSource = src
                        } label: {
                            Text(src.rawValue)
                                .font(.caption.weight(selected ? .bold : .medium))
                                .foregroundStyle(selected ? settings.accentForegroundColor : Theme.foregroundDim)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(selected ? settings.accentColor : Theme.surface2)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }

            if isLoadingLyrics {
                VStack(spacing: 12) {
                    ProgressView().tint(settings.accentColor)
                    Text("Загружаем текст (\(lyricsSource.rawValue))...")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let lyrics {
                SyncedLyricsScrollView(
                    lyrics: lyrics,
                    progress: player.progress,
                    accentColor: settings.accentColor,
                    accentForegroundColor: settings.accentForegroundColor,
                    onSeek: { seconds in
                        player.seek(to: seconds)
                    }
                )
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "text.alignleft")
                        .font(.largeTitle)
                        .foregroundStyle(Theme.foregroundFaint)
                    Text(lyricsError ?? "Текст недоступен")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    Button {
                        Task { await loadLyrics(for: activeTrack, source: lyricsSource) }
                    } label: {
                        Label("Повторить", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(settings.accentColor)
                            .padding(.top, 4)
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Genius View

    @ViewBuilder
    private var geniusContent: some View {
        if !settings.hasGeniusToken {
            VStack(spacing: 14) {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.system(size: 40))
                    .foregroundStyle(settings.accentColor)
                Text("Genius API не подключен")
                    .font(.headline)
                    .foregroundStyle(Theme.foreground)
                Text("Добавь Genius Client Access Token в Настройках, чтобы смотреть участников записи, описание и разборы строк.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.foregroundDim)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)

                Button {
                    appState.pendingShowSettings = true
                    dismiss()
                    appState.showFullPlayer = false
                } label: {
                    Label("Открыть Настройки", systemImage: "gearshape")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(settings.accentForegroundColor)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(settings.accentColor)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
        } else if isLoadingGenius {
            VStack(spacing: 12) {
                ProgressView().tint(settings.accentColor)
                Text("Ищем трек на Genius...")
                    .font(.subheadline)
                    .foregroundStyle(Theme.foregroundDim)
            }
        } else if let song = geniusSong {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Header info
                    HStack(spacing: 12) {
                        CachedAsyncImage(urlString: song.artURL, cornerRadius: 10)
                            .frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(song.title)
                                .font(.headline)
                                .foregroundStyle(Theme.foreground)
                            Text(song.artist)
                                .font(.subheadline)
                                .foregroundStyle(Theme.foregroundDim)
                            if let release = song.releaseDate, !release.isEmpty {
                                Text(release)
                                    .font(.caption)
                                    .foregroundStyle(Theme.foregroundFaint)
                            }
                        }
                        Spacer()
                    }

                    // Credits pills (mashiro-style)
                    if !song.credits.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Участники записи")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.foregroundDim)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(song.credits) { person in
                                        HStack(spacing: 6) {
                                            Text(person.name)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(Theme.foreground)
                                            Text(person.role)
                                                .font(.caption2)
                                                .foregroundStyle(Theme.foregroundDim)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Theme.surface2)
                                        .overlay(Capsule().stroke(Theme.line, lineWidth: 1))
                                        .clipShape(Capsule())
                                    }
                                }
                            }
                        }
                    }

                    if let desc = song.description, !desc.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("О треке")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.foregroundDim)
                            Text(desc)
                                .font(.subheadline)
                                .foregroundStyle(Theme.foreground)
                                .padding(14)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                        }
                    }

                    // Annotations
                    if settings.showGeniusAnnotations {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Разборы и аннотации (\(song.quotes.count))")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.foregroundDim)

                            if song.quotes.isEmpty {
                                Text(song.quotesNotice ?? "Аннотаций пока нет.")
                                    .font(.caption)
                                    .foregroundStyle(Theme.foregroundFaint)
                            } else {
                                ForEach(song.quotes) { quote in
                                    VStack(alignment: .leading, spacing: 8) {
                                        if !quote.fragment.isEmpty {
                                            Text("«\(quote.fragment)»")
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(settings.accentColor)
                                        }
                                        Text(quote.text)
                                            .font(.footnote)
                                            .foregroundStyle(Theme.foreground)
                                        HStack {
                                            if let author = quote.authorName {
                                                Text(author)
                                                    .font(.caption2)
                                                    .foregroundStyle(Theme.foregroundFaint)
                                            }
                                            if quote.verified {
                                                Text("Проверено")
                                                    .font(.caption2.weight(.semibold))
                                                    .foregroundStyle(Theme.success)
                                            }
                                            Spacer()
                                            Text("+\(quote.votes)")
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(Theme.foregroundFaint)
                                        }
                                    }
                                    .padding(14)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Theme.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous)
                                            .stroke(Theme.line, lineWidth: 1)
                                    )
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                                }
                            }
                        }
                    }

                    // Genius Lyrics text
                    if !song.lyricsLines.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Текст с Genius")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.foregroundDim)

                            Text(song.lyricsLines.joined(separator: "\n"))
                                .font(.body)
                                .foregroundStyle(Theme.foreground)
                                .lineSpacing(5)
                        }
                    }
                }
                .padding(16)
                .padding(.bottom, 32)
            }
        } else {
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.magnifyingglass")
                    .font(.largeTitle)
                    .foregroundStyle(Theme.foregroundFaint)
                Text(geniusError ?? "Не удалось загрузить данные Genius")
                    .font(.subheadline)
                    .foregroundStyle(Theme.foregroundDim)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
        }
    }

    // MARK: - Loaders

    private func loadLyrics(for target: YMTrack, source: LyricsSourcePreference) async {
        isLoadingLyrics = true
        lyricsError = nil
        lyrics = nil

        let token = await appState.api.currentToken()
        let geniusTok = settings.geniusToken
        do {
            let fetched = try await appState.lyricsService.fetchLyrics(
                for: target,
                token: token,
                source: source,
                geniusToken: geniusTok
            )
            guard !Task.isCancelled, activeTrack.id == target.id, lyricsSource == source else { return }
            lyrics = fetched
            isLoadingLyrics = false
        } catch {
            guard !Task.isCancelled, activeTrack.id == target.id, lyricsSource == source else { return }
            lyricsError = error.localizedDescription
            isLoadingLyrics = false
        }
    }

    private func loadGenius(for target: YMTrack) async {
        guard let token = settings.geniusToken, !token.isEmpty else { return }
        isLoadingGenius = true
        geniusError = nil
        do {
            let fetched = try await GeniusAPIService.shared.fetchSongForTrack(target, token: token)
            guard !Task.isCancelled, activeTrack.id == target.id else { return }
            geniusSong = fetched
            isLoadingGenius = false
        } catch {
            guard !Task.isCancelled, activeTrack.id == target.id else { return }
            geniusError = error.localizedDescription
            isLoadingGenius = false
        }
    }
}

private struct SyncedLyricsScrollView: View {
    let lyrics: YMLyrics
    @ObservedObject var progress: PlaybackProgress
    let accentColor: Color
    let accentForegroundColor: Color
    let onSeek: (Double) -> Void

    @State private var isAutoScrollPaused = false
    @State private var resumeTask: Task<Void, Never>?

    private var activeLineIndex: Int? {
        guard lyrics.synced else { return nil }
        let currentMs = Int64(progress.currentTime * 1000)
        var matched: Int?
        for (idx, line) in lyrics.lines.enumerated() {
            if line.timeMs <= currentMs + 250 {
                matched = idx
            } else {
                break
            }
        }
        return matched
    }

    private func pauseAutoScrollTemporarily() {
        isAutoScrollPaused = true
        resumeTask?.cancel()
        resumeTask = Task {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            isAutoScrollPaused = false
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        HStack {
                            Text("Источник: \(lyrics.sourceLabel)")
                                .font(.caption)
                                .foregroundStyle(Theme.foregroundFaint)
                            Spacer()
                            if lyrics.synced {
                                Text("Синхронизирован")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(accentColor)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(accentColor.opacity(0.16))
                                    .clipShape(Capsule())
                            }
                        }

                        ForEach(Array(lyrics.lines.enumerated()), id: \.element.id) { idx, line in
                            let isActive = (activeLineIndex == idx)
                            let isPast = (activeLineIndex != nil && idx < (activeLineIndex ?? 0))

                            Text(line.text.isEmpty ? " " : line.text)
                                .font(.system(size: isActive ? 22 : 19, weight: isActive ? .bold : .semibold))
                                .foregroundStyle(
                                    isActive
                                        ? accentColor
                                        : (lyrics.synced
                                            ? (isPast ? Theme.foregroundFaint : Theme.foreground.opacity(0.65))
                                            : Theme.foreground)
                                )
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if lyrics.synced && line.timeMs >= 0 {
                                        resumeTask?.cancel()
                                        isAutoScrollPaused = false
                                        onSeek(line.timeSeconds)
                                    }
                                }
                                .id(idx)
                        }

                        if !lyrics.writers.isEmpty {
                            Text("Авторы: \(lyrics.writers.joined(separator: ", "))")
                                .font(.caption)
                                .foregroundStyle(Theme.foregroundFaint)
                                .padding(.top, 16)
                        }
                    }
                    .padding(20)
                    .padding(.bottom, 60)
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { _ in
                            pauseAutoScrollTemporarily()
                        }
                )
                .onAppear {
                    if let active = activeLineIndex {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                            proxy.scrollTo(active, anchor: .center)
                        }
                    }
                }
                .onDisappear {
                    resumeTask?.cancel()
                }
                .onChange(of: activeLineIndex) { newIndex in
                    guard let newIndex, !isAutoScrollPaused else { return }
                    withAnimation(.easeInOut(duration: 0.35)) {
                        proxy.scrollTo(newIndex, anchor: .center)
                    }
                }

                if lyrics.synced, isAutoScrollPaused, let active = activeLineIndex {
                    Button {
                        resumeTask?.cancel()
                        isAutoScrollPaused = false
                        withAnimation(.easeInOut(duration: 0.3)) {
                            proxy.scrollTo(active, anchor: .center)
                        }
                    } label: {
                        Label("К текущей", systemImage: "arrow.uturn.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accentForegroundColor)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(accentColor)
                            .clipShape(Capsule())
                            .shadow(color: .black.opacity(0.45), radius: 8, y: 4)
                    }
                    .buttonStyle(.plain)
                    .padding(18)
                }
            }
        }
    }
}
