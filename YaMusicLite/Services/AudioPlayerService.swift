import AVFoundation
import Combine
import Foundation
import MediaPlayer
import SwiftUI
import UIKit

enum SleepTimerOption: Equatable {
    case off
    case endOfTrack
    case minutes(Int)
}

/// Isolated high-frequency playback clock so 4Hz progress ticks only re-render tiny leaf views
/// (scrubber, mini-player progress fill, synced lyrics) instead of the entire view hierarchy.
@MainActor
final class PlaybackProgress: ObservableObject {
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
}

@MainActor
final class AudioPlayerService: ObservableObject {
    @Published private(set) var queue: [YMTrack] = []
    @Published private(set) var currentIndex: Int = 0
    @Published private(set) var isPlaying: Bool = false
    @Published private(set) var isLoadingTrack: Bool = false
    @Published private(set) var isShuffle: Bool = false
    @Published private(set) var repeatMode: YMRepeatMode = .off
    @Published private(set) var isWave: Bool = false
    @Published private(set) var isStartingWave: Bool = false
    @Published private(set) var stationId: String = YandexAPIClient.defaultStation
    @Published private(set) var stationName: String = "Моя волна"
    @Published private(set) var currentStreamInfo: YMStreamInfo?
    @Published private(set) var dominantColor: Color = Color(hex: 0x3D3D45)
    @Published private(set) var isCensorAvailableForCurrent: Bool = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var recentTracks: [YMTrack] = []

    // Sleep timer state
    @Published private(set) var sleepTimerOption: SleepTimerOption = .off
    @Published private(set) var sleepTimerEndDate: Date?

    // High-frequency playback progress (intentionally NOT @Published on AudioPlayerService)
    let progress = PlaybackProgress()

    var currentTime: Double {
        get { progress.currentTime }
        set { progress.currentTime = newValue }
    }

    var duration: Double {
        get { progress.duration }
        set { progress.duration = newValue }
    }

    var currentTrack: YMTrack? {
        guard currentIndex >= 0, currentIndex < queue.count else { return nil }
        return queue[currentIndex]
    }

    var onDislikeAITrack: ((YMTrack) async -> Void)?
    var onToggleLikeCurrentTrack: ((YMTrack) async -> Void)?
    var isTrackLikedProvider: ((YMTrack) -> Bool)?
    var onWidgetStateChanged: ((UIImage?) -> Void)?

    private let api: YandexAPIClient
    private let streamService = YandexStreamService()
    private let settings: SettingsStore

    private var avPlayer = AVPlayer()
    private var originalQueue: [YMTrack] = []
    private var timeObserverToken: Any?
    private var timeObserverPlayer: AVPlayer?
    private var itemEndObserver: NSObjectProtocol?
    private var itemFailObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeChangeObserver: NSObjectProtocol?
    private var itemStatusCancellable: AnyCancellable?
    private var loadGeneration: UInt64 = 0
    private var seekGeneration: UInt64 = 0
    private var startingWaveStationId: String? = nil
    private var pendingCrossfadeRevertIndex: Int? = nil
    private var wasPlayingBeforeInterruption = false
    private var isSeeking = false
    private var pendingSeekTime: Double = 0

    private var waveSessionId: String?
    private var waveBatchId: String?
    var currentWaveSessionId: String? { waveSessionId }
    var currentWaveBatchId: String? { waveBatchId }
    private var isExtendingWave = false
    private var waveGeneration: UInt64 = 0
    private var externalFallbackAttemptedTrackId: String? = nil
    private var activeExternalTempFileURL: URL? = nil
    private var outgoingExternalTempFileURL: URL? = nil
    private var waveHistoryOrder: [String] = []
    private var waveHistorySet: Set<String> = []
    private var shuffleHistoryOrder: [String] = []
    private var shuffleHistorySet: Set<String> = []
    private var waveNeedsRefreshOnResume = false

    private var sleepTimerTask: Task<Void, Never>?
    private var preloadTask: Task<Void, Never>?
    private var outgoingPlayer: AVPlayer?
    private var crossfadeTask: Task<Void, Never>?
    private var isCrossfading = false
    private var currentArtworkImage: UIImage?
    private var currentArtworkTrackId: String?

    // Listening stats tracking for the currently playing track
    private var statsTrack: YMTrack?
    private var statsAccumulatedSeconds: Double = 0
    private var statsPlayRecorded: Bool = false

    init(api: YandexAPIClient, settings: SettingsStore) {
        self.api = api
        self.settings = settings
        self.recentTracks = PersistenceStore.loadRecentTracks()
        let savedWaveHistory = PersistenceStore.loadWaveHistory()
        self.waveHistoryOrder = savedWaveHistory
        self.waveHistorySet = Set(savedWaveHistory)
        let savedShuffleHistory = PersistenceStore.loadShuffleHistory()
        self.shuffleHistoryOrder = savedShuffleHistory
        self.shuffleHistorySet = Set(savedShuffleHistory)

        avPlayer.automaticallyWaitsToMinimizeStalling = true
        configureAudioSession()
        configureRemoteCommands()
        observePlayerAndSession()
        restorePersistedSession()
    }

    deinit {
        if let tmp = activeExternalTempFileURL {
            try? FileManager.default.removeItem(at: tmp)
        }
        if let outTmp = outgoingExternalTempFileURL {
            try? FileManager.default.removeItem(at: outTmp)
        }
        itemStatusCancellable?.cancel()
        preloadTask?.cancel()
        crossfadeTask?.cancel()
        outgoingPlayer?.pause()
        outgoingPlayer?.replaceCurrentItem(with: nil)
        if let token = timeObserverToken, let observed = timeObserverPlayer {
            observed.removeTimeObserver(token)
        }
        if let obs = itemEndObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = itemFailObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = interruptionObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = routeChangeObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    // MARK: - Audio Session & System Integration

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
            // Non-fatal on simulator or restricted audio environments.
        }
    }

    private func activateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()

        center.playCommand.isEnabled = true
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.play()
            }
            return .success
        }

        center.pauseCommand.isEnabled = true
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pause()
            }
            return .success
        }

        center.togglePlayPauseCommand.isEnabled = true
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.togglePlayPause()
            }
            return .success
        }

        center.nextTrackCommand.isEnabled = true
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.next(autoFinished: false)
            }
            return .success
        }

        center.previousTrackCommand.isEnabled = true
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.previous()
            }
            return .success
        }

        center.changePlaybackPositionCommand.isEnabled = true
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else {
                return .commandFailed
            }
            Task { @MainActor [weak self] in
                self?.seek(to: posEvent.positionTime)
            }
            return .success
        }

        center.likeCommand.isEnabled = true
        center.likeCommand.localizedTitle = "Нравится"
        center.likeCommand.localizedShortTitle = "Нравится"
        center.likeCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let track = self.currentTrack else { return }
                await self.onToggleLikeCurrentTrack?(track)
                self.refreshRemoteLikeState()
            }
            return .success
        }
    }

    func refreshRemoteLikeState() {
        let center = MPRemoteCommandCenter.shared()
        guard let track = currentTrack else {
            center.likeCommand.isEnabled = false
            center.likeCommand.isActive = false
            return
        }
        center.likeCommand.isEnabled = true
        center.likeCommand.isActive = isTrackLikedProvider?(track) ?? false
    }

    private func detachTimeObserver() {
        if let token = timeObserverToken, let observed = timeObserverPlayer {
            observed.removeTimeObserver(token)
        }
        timeObserverToken = nil
        timeObserverPlayer = nil
    }

    private func attachTimeObserver(to player: AVPlayer) {
        detachTimeObserver()
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserverPlayer = player
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self, weak player] time in
            Task { @MainActor [weak self, weak player] in
                guard let self, let player, player === self.avPlayer, !self.isSeeking, !self.isLoadingTrack else { return }
                if let end = self.sleepTimerEndDate, Date() >= end {
                    self.cancelSleepTimer()
                    self.pause()
                    return
                }
                let secs = time.seconds
                if secs.isFinite && secs >= 0 {
                    self.progress.currentTime = secs
                }
                if let itemDur = self.avPlayer.currentItem?.duration.seconds, itemDur.isFinite, itemDur > 0 {
                    if abs(self.progress.duration - itemDur) > 0.5 {
                        self.progress.duration = itemDur
                        self.updateNowPlayingInfo()
                    }
                }

                // Accumulate listening stats
                if self.isPlaying, let track = self.currentTrack {
                    if self.statsTrack?.id != track.id {
                        self.flushListeningStats()
                        self.statsTrack = track
                        self.statsAccumulatedSeconds = 0
                        self.statsPlayRecorded = false
                    }
                    self.statsAccumulatedSeconds += 0.25
                    let dur = max(self.progress.duration, track.durationSeconds)
                    let playThreshold = min(30.0, max(12.0, dur * 0.4))
                    if !self.statsPlayRecorded && self.statsAccumulatedSeconds >= playThreshold {
                        self.statsPlayRecorded = true
                        ListeningStatsStore.shared.recordListen(
                            track: track,
                            listenedSeconds: self.statsAccumulatedSeconds,
                            countAsPlay: true
                        )
                        self.statsAccumulatedSeconds = 0
                    }
                }

                // Trigger smooth crossfade before track end when configured
                let xf = self.settings.crossfadeSeconds
                if xf > 0,
                   self.isPlaying,
                   !self.isCrossfading,
                   self.repeatMode != .one,
                   self.sleepTimerOption != .endOfTrack {
                    let dur = self.progress.duration
                    let remaining = dur - secs
                    let hasNext = (self.currentIndex + 1 < self.queue.count) || self.repeatMode == .all || self.isWave
                    if dur > (xf * 2 + 4), remaining > 0.3, remaining <= xf, hasNext {
                        self.isCrossfading = true
                        Task { [weak self] in
                            await self?.next(autoFinished: true, withCrossfade: true)
                        }
                    }
                }
            }
        }
    }

    private func observePlayerAndSession() {
        attachTimeObserver(to: avPlayer)

        itemEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor [weak self] in
                guard let self, !self.isCrossfading, !self.isLoadingTrack else { return }
                guard let finishedItem = notification.object as? AVPlayerItem,
                      finishedItem === self.avPlayer.currentItem else { return }
                if self.sleepTimerOption == .endOfTrack {
                    self.cancelSleepTimer()
                    self.pause()
                    return
                }
                await self.next(autoFinished: true)
            }
        }

        itemFailObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard let failedItem = notification.object as? AVPlayerItem,
                      failedItem === self.avPlayer.currentItem else { return }
                self.isPlaying = false
                self.errorMessage = "Поток прервался. Попробуйте снова."
                self.updateNowPlayingInfo()
            }
        }

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let typeVal = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsVal = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, let typeVal, let type = AVAudioSession.InterruptionType(rawValue: typeVal) else { return }
                switch type {
                case .began:
                    if self.isPlaying {
                        self.wasPlayingBeforeInterruption = true
                    }
                    self.cancelCrossfade(restoreVolume: false)
                    self.avPlayer.pause()
                    self.isPlaying = false
                    self.updateNowPlayingInfo()
                case .ended:
                    if let optionsVal {
                        let options = AVAudioSession.InterruptionOptions(rawValue: optionsVal)
                        if options.contains(.shouldResume) && self.wasPlayingBeforeInterruption {
                            self.play()
                        }
                    }
                    self.wasPlayingBeforeInterruption = false
                @unknown default:
                    break
                }
            }
        }

        routeChangeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let reasonVal = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor [weak self] in
                guard let self, let reasonVal,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: reasonVal) else { return }
                if reason == .oldDeviceUnavailable && self.isPlaying {
                    self.pause()
                }
            }
        }
    }

    private func observeCurrentItemStatus(
        _ item: AVPlayerItem,
        generation: UInt64,
        track: YMTrack,
        isCensorReplaced: Bool,
        autoplay: Bool
    ) {
        itemStatusCancellable?.cancel()
        itemStatusCancellable = item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, self.loadGeneration == generation, item === self.avPlayer.currentItem else { return }
                switch status {
                case .readyToPlay:
                    let itemDur = item.duration.seconds
                    if itemDur.isFinite && itemDur > 0 {
                        self.progress.duration = itemDur
                    }
                    if self.pendingSeekTime > 0 {
                        let target = self.pendingSeekTime
                        self.pendingSeekTime = 0
                        self.seek(to: target)
                    }
                    self.updateNowPlayingInfo()
                case .failed:
                    if isCensorReplaced {
                        // Delete broken censor cache file and gracefully fall back to original Yandex stream
                        self.errorMessage = "Версия без цензуры не открылась, включаю оригинал"
                        Task { [weak self] in
                            await AudioDiskCache.shared.removeCachedCensorAudio(trackId: track.id)
                            await self?.loadCurrentTrack(
                                autoplay: autoplay,
                                startAt: self?.progress.currentTime ?? 0,
                                forceOriginalStream: true
                            )
                        }
                    } else if self.currentStreamInfo?.source == "cache" {
                        // Corrupted cached audio file -> purge from disk and retry live stream once
                        let quality = self.settings.audioQuality
                        Task { [weak self] in
                            await AudioDiskCache.shared.removeCachedAudio(trackId: track.id, quality: quality)
                            await self?.streamService.invalidateCache(for: track.id)
                            await self?.loadCurrentTrack(
                                autoplay: autoplay,
                                startAt: self?.progress.currentTime ?? 0
                            )
                        }
                    } else if track.isExternal && self.externalFallbackAttemptedTrackId != track.id {
                        // External stream (YouTube/SC) failed to open directly -> assemble to local temp file off-main and retry once!
                        self.externalFallbackAttemptedTrackId = track.id
                        self.errorMessage = nil
                        self.isLoadingTrack = true
                        let resumeAt = self.progress.currentTime
                        Task { [weak self] in
                            guard let self else { return }
                            await ExternalAudioService.shared.invalidateCache(for: track.id)
                            do {
                                let downloaded = try await ExternalAudioService.shared.downloadExternalAudio(for: track)
                                guard self.loadGeneration == generation else { return }
                                let ext = downloaded.ext.isEmpty ? "m4a" : downloaded.ext
                                let safeId = track.id.replacingOccurrences(of: ":", with: "_")
                                let tmpFile = FileManager.default.temporaryDirectory
                                    .appendingPathComponent("aether_ext_\(safeId)_\(generation).\(ext)")
                                let bytes = downloaded.data
                                try await Task.detached(priority: .utility) {
                                    try bytes.write(to: tmpFile, options: .atomic)
                                }.value
                                guard self.loadGeneration == generation else {
                                    try? FileManager.default.removeItem(at: tmpFile)
                                    return
                                }
                                self.cleanupActiveExternalTempFile()
                                self.activeExternalTempFileURL = tmpFile
                                let fallbackInfo = YMStreamInfo(
                                    trackId: track.id,
                                    url: tmpFile,
                                    codec: downloaded.codec,
                                    bitrate: 128,
                                    source: track.id.hasPrefix("yt:") ? "YouTube" : "SoundCloud",
                                    isCensorReplaced: false
                                )
                                if resumeAt > 0 {
                                    self.pendingSeekTime = resumeAt
                                }
                                let item = AVPlayerItem(asset: AVURLAsset(url: tmpFile))
                                item.audioTimePitchAlgorithm = .timeDomain
                                self.startPreparedItem(item, info: fallbackInfo, track: track, generation: generation, autoplay: autoplay, useCrossfade: false)
                            } catch {
                                guard self.loadGeneration == generation else { return }
                                self.cancelCrossfade()
                                self.isPlaying = false
                                self.isLoadingTrack = false
                                self.errorMessage = track.id.hasPrefix("yt:")
                                    ? "Не удалось открыть трек YouTube (попробуй включить VPN или выбери версию SoundCloud)"
                                    : "Не удалось открыть трек SoundCloud"
                                self.updateNowPlayingInfo()
                            }
                        }
                    } else {
                        Task { [weak self] in
                            if track.isExternal {
                                await ExternalAudioService.shared.invalidateCache(for: track.id)
                            } else {
                                await self?.streamService.invalidateCache(for: track.id)
                            }
                        }
                        self.cancelCrossfade()
                        self.isPlaying = false
                        self.isLoadingTrack = false
                        let desc: String
                        if track.isExternal {
                            desc = track.id.hasPrefix("yt:")
                                ? "Не удалось открыть трек YouTube (попробуй включить VPN)"
                                : "Не удалось открыть трек SoundCloud"
                        } else {
                            desc = item.error?.localizedDescription ?? "Не удалось воспроизвести трек"
                        }
                        self.errorMessage = desc
                        self.updateNowPlayingInfo()
                    }
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
    }

    // MARK: - Public Playback API

    func play(tracks: [YMTrack], startIndex: Int = 0) async {
        let valid = tracks.filter { !$0.id.isEmpty }
        guard !valid.isEmpty else { return }
        let clampedIndex = max(0, min(startIndex, valid.count - 1))

        isWave = false
        isStartingWave = false
        waveGeneration &+= 1
        waveSessionId = nil
        waveBatchId = nil
        originalQueue = valid

        if isShuffle {
            let chosen = valid[clampedIndex]
            let rest = valid.enumerated().filter { $0.offset != clampedIndex }.map { $0.element }
            queue = [chosen] + buildShuffledPool(rest, firstArtistKey: chosen.artists.first?.id)
            currentIndex = 0
        } else {
            queue = valid
            currentIndex = clampedIndex
        }

        await loadCurrentTrack(autoplay: true, startAt: 0)
    }

    func playShuffled(tracks: [YMTrack]) async {
        let valid = tracks.filter { !$0.id.isEmpty }
        guard !valid.isEmpty else { return }
        isWave = false
        isStartingWave = false
        waveGeneration &+= 1
        waveSessionId = nil
        waveBatchId = nil
        originalQueue = valid
        isShuffle = true
        queue = buildShuffledPool(valid)
        currentIndex = 0
        await loadCurrentTrack(autoplay: true, startAt: 0)
    }

    private func rememberShuffleTrack(_ track: YMTrack) {
        let key = track.baseId
        if shuffleHistorySet.contains(key) {
            shuffleHistoryOrder.removeAll { $0 == key }
        } else {
            shuffleHistorySet.insert(key)
        }
        shuffleHistoryOrder.append(key)
        if shuffleHistoryOrder.count > 180 {
            let overflow = shuffleHistoryOrder.count - 180
            let dropped = shuffleHistoryOrder.prefix(overflow)
            shuffleHistoryOrder.removeFirst(overflow)
            for id in dropped {
                shuffleHistorySet.remove(id)
            }
        }
        PersistenceStore.saveShuffleHistory(shuffleHistoryOrder)
    }

    /// Smart Anti-Repeat Shuffle: prioritizes tracks NOT played in the last ~180 listens,
    /// orders recently played tracks oldest-first with mild jitter, and avoids back-to-back same-artist clumps.
    private func buildShuffledPool(_ tracks: [YMTrack], firstArtistKey: String? = nil) -> [YMTrack] {
        guard tracks.count > 1 else { return tracks }
        guard settings.smartShuffleEnabled else {
            return tracks.shuffled()
        }

        var fresh: [YMTrack] = []
        var recent: [YMTrack] = []
        fresh.reserveCapacity(tracks.count)

        for track in tracks {
            if shuffleHistorySet.contains(track.baseId) {
                recent.append(track)
            } else {
                fresh.append(track)
            }
        }

        fresh.shuffle()

        // Sort recently played tracks oldest-first, then shuffle in small windows so repeats feel organic
        if !recent.isEmpty {
            var rankMap: [String: Int] = [:]
            for (idx, id) in shuffleHistoryOrder.enumerated() {
                rankMap[id] = idx
            }
            recent.sort { (rankMap[$0.baseId] ?? 0) < (rankMap[$1.baseId] ?? 0) }
            let window = 6
            var start = 0
            while start < recent.count {
                let end = min(start + window, recent.count)
                if end - start > 1 {
                    let slice = recent[start..<end].shuffled()
                    recent.replaceSubrange(start..<end, with: slice)
                }
                start = end
            }
        }

        var combined = fresh + recent

        // Light anti-clumping pass so the same artist doesn't repeat back-to-back when avoidable
        func artistKey(for track: YMTrack) -> String? {
            guard let first = track.artists.first else { return nil }
            if !first.id.isEmpty { return first.id }
            let lower = first.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return lower.isEmpty ? nil : lower
        }

        var prevArtist = firstArtistKey
        for i in 0..<combined.count {
            let currentArtist = artistKey(for: combined[i])
            if let pa = prevArtist, let ca = currentArtist, !ca.isEmpty, pa == ca {
                let searchEnd = min(combined.count, i + 12)
                if let swapIdx = ((i + 1)..<searchEnd).first(where: { artistKey(for: combined[$0]) != pa }) {
                    combined.swapAt(i, swapIdx)
                }
            }
            prevArtist = artistKey(for: combined[i])
        }

        return combined
    }

    func wireTrackId(for track: YMTrack) -> String {
        waveTrackKey(track)
    }

    private func waveTrackKey(_ track: YMTrack) -> String {
        if let albumId = track.albumId, !albumId.isEmpty, !track.id.contains(":") {
            return "\(track.baseId):\(albumId)"
        }
        return track.id
    }

    private func rememberWaveTracks(_ tracks: [YMTrack]) {
        var changed = false
        for t in tracks {
            let key = t.baseId
            if waveHistorySet.insert(key).inserted {
                waveHistoryOrder.append(key)
                changed = true
            }
        }
        if waveHistoryOrder.count > 500 {
            let overflow = waveHistoryOrder.count - 500
            let dropped = waveHistoryOrder.prefix(overflow)
            waveHistoryOrder.removeFirst(overflow)
            for id in dropped {
                waveHistorySet.remove(id)
            }
            changed = true
        }
        if changed {
            PersistenceStore.saveWaveHistory(waveHistoryOrder)
        }
    }

    func markWaveSettingsDirty() {
        if isWave && !isPlaying {
            waveNeedsRefreshOnResume = true
        }
    }

    func startWave(station: String = YandexAPIClient.defaultStation, name: String = "Моя волна") async {
        // Avoid cancelling and restarting from scratch if user double-taps while the same station is already loading
        if isStartingWave && startingWaveStationId == station {
            return
        }

        // Only advance waveGeneration (NOT loadGeneration or isLoadingTrack!) so the currently playing
        // track keeps its observers intact if the user stays on it or if network fails.
        waveGeneration &+= 1
        let myWaveGen = waveGeneration
        let startingLoadGen = loadGeneration

        errorMessage = nil
        startingWaveStationId = station
        isStartingWave = true
        waveNeedsRefreshOnResume = false
        defer {
            if myWaveGen == waveGeneration {
                isStartingWave = false
                startingWaveStationId = nil
            }
        }

        do {
            var sessionId: String? = nil
            var batchId: String? = nil
            var delivered: [String] = []
            var fresh: [YMTrack] = []
            var fallback: [YMTrack] = []
            var recent = waveHistorySet
            if let currentBaseId = currentTrack?.baseId {
                recent.insert(currentBaseId)
            }

            // Up to 4 requests passing ALL delivered track IDs until we have at least 4 fresh tracks
            // (so playback starts almost immediately, while extendWave() tops up the queue in the background)
            for _ in 0..<4 {
                if fresh.count >= 4 { break }
                let response = try await api.waveSession(
                    station: station,
                    sessionId: sessionId,
                    queue: delivered
                )
                guard myWaveGen == waveGeneration, startingLoadGen == loadGeneration else {
                    return
                }
                if let sid = response.radioSessionId, !sid.isEmpty {
                    sessionId = sid
                }
                if let bid = response.batchId, !bid.isEmpty {
                    batchId = bid
                }
                if response.tracks.isEmpty { break }
                if fallback.isEmpty {
                    fallback = response.tracks
                }

                for track in response.tracks {
                    let wireId = waveTrackKey(track)
                    if !delivered.contains(wireId) {
                        delivered.append(wireId)
                    }
                    if recent.contains(track.baseId) { continue }
                    recent.insert(track.baseId)
                    fresh.append(track)
                }

                if sessionId == nil { break }
            }

            guard myWaveGen == waveGeneration, startingLoadGen == loadGeneration else {
                return
            }

            var chosen = dedupeTracks(fresh)
            if chosen.isEmpty {
                let playingId = currentTrack?.baseId
                let baseFallback = dedupeTracks(fallback).filter { $0.baseId != playingId }
                let pool = baseFallback.isEmpty ? dedupeTracks(fallback) : baseFallback
                if !pool.isEmpty {
                    let offset = Int(Date().timeIntervalSince1970) % pool.count
                    chosen = Array(pool[offset...]) + Array(pool[..<offset])
                }
            }

            guard !chosen.isEmpty else {
                errorMessage = "Волна не вернула треков. Попробуй еще раз."
                return
            }

            // Only commit wave state AFTER network succeeded so failures never corrupt an active playlist!
            isWave = true
            isStartingWave = false
            startingWaveStationId = nil
            stationId = station
            stationName = name
            waveSessionId = sessionId
            waveBatchId = batchId
            queue = chosen
            originalQueue = chosen
            currentIndex = 0
            isShuffle = false
            rememberWaveTracks(chosen)

            let startedSession = sessionId
            let startedBatch = batchId
            let firstTrackId = chosen.first.map { waveTrackKey($0) }
            Task {
                await api.sendWaveFeedback(
                    station: station,
                    sessionId: startedSession,
                    type: "radioStarted",
                    trackId: firstTrackId,
                    batchId: startedBatch
                )
            }
            await loadCurrentTrack(autoplay: true, startAt: 0)
        } catch {
            guard myWaveGen == waveGeneration, startingLoadGen == loadGeneration else {
                return
            }
            errorMessage = error.localizedDescription
        }
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    func play() {
        reconcileSleepTimerOnForeground()
        if isWave && waveNeedsRefreshOnResume {
            waveNeedsRefreshOnResume = false
            let st = stationId
            let nm = stationName
            Task { await startWave(station: st, name: nm) }
            return
        }
        guard currentTrack != nil else { return }
        if avPlayer.currentItem == nil {
            let resumeAt = progress.currentTime
            Task {
                await loadCurrentTrack(autoplay: true, startAt: resumeAt)
            }
            return
        }
        activateAudioSession()
        avPlayer.play()
        avPlayer.rate = settings.playbackSpeed
        isPlaying = true
        updateNowPlayingInfo()
    }

    func applyPlaybackSpeed(_ speed: Float) {
        let clamped = max(0.5, min(2.0, speed))
        settings.playbackSpeed = clamped
        if isPlaying {
            avPlayer.rate = clamped
            if isCrossfading {
                outgoingPlayer?.rate = clamped
            }
        }
        updateNowPlayingInfo()
    }

    func pause() {
        flushListeningStats()
        cancelCrossfade(restoreVolume: false)
        avPlayer.pause()
        isPlaying = false
        persistSession()
        updateNowPlayingInfo()
    }

    func stopAndClear(clearUserHistory: Bool = false) {
        flushListeningStats()
        cancelCrossfade()
        preloadTask?.cancel()
        loadGeneration &+= 1
        waveGeneration &+= 1
        itemStatusCancellable?.cancel()
        itemStatusCancellable = nil
        pendingSeekTime = 0
        isSeeking = false
        avPlayer.pause()
        avPlayer.replaceCurrentItem(with: nil)
        cleanupActiveExternalTempFile()
        queue = []
        originalQueue = []
        currentIndex = 0
        isPlaying = false
        isLoadingTrack = false
        progress.currentTime = 0
        progress.duration = 0
        currentStreamInfo = nil
        isWave = false
        isStartingWave = false
        waveSessionId = nil
        waveBatchId = nil
        waveNeedsRefreshOnResume = false
        if clearUserHistory {
            waveHistoryOrder = []
            waveHistorySet = []
            shuffleHistoryOrder = []
            shuffleHistorySet = []
            recentTracks = []
            PersistenceStore.clearRecentTracks()
            PersistenceStore.clearWaveHistory()
            PersistenceStore.clearShuffleHistory()
        }
        cancelSleepTimer()
        PersistenceStore.clearSession()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    func seek(to seconds: Double) {
        guard seconds.isFinite else { return }
        // If user scrubs Track A while Track B was pre-fetching for crossfade, abort the pre-fetch
        // and stay on Track A instead of pausing on Track B when its stream resolves.
        if let revertIdx = pendingCrossfadeRevertIndex, isCrossfading, isLoadingTrack {
            pendingCrossfadeRevertIndex = nil
            loadGeneration &+= 1
            if revertIdx >= 0, revertIdx < queue.count {
                currentIndex = revertIdx
            }
            isLoadingTrack = false
            isCrossfading = false
        }
        cancelCrossfade()
        let maxDur = max(progress.duration, currentTrack?.durationSeconds ?? 1, 1)
        let clamped = max(0, min(seconds, maxDur))
        progress.currentTime = clamped

        guard avPlayer.currentItem != nil else {
            pendingSeekTime = clamped
            return
        }

        isSeeking = true
        seekGeneration &+= 1
        let mySeekGen = seekGeneration
        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        avPlayer.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            Task { @MainActor [weak self] in
                guard let self, self.seekGeneration == mySeekGen else { return }
                if finished {
                    self.isSeeking = false
                    self.updateNowPlayingInfo()
                }
            }
        }
    }

    func next(autoFinished: Bool = false, withCrossfade: Bool = false, skipWaveFeedback: Bool = false) async {
        if autoFinished && repeatMode == .one {
            flushListeningStats()
            statsPlayRecorded = false
            statsAccumulatedSeconds = 0
            isCrossfading = false
            seek(to: 0)
            play()
            return
        }

        let startLoadGen = loadGeneration
        let startWaveGen = waveGeneration

        if isWave, !skipWaveFeedback, let current = currentTrack, !current.isExternal {
            let played = progress.currentTime
            let st = stationId
            let sid = waveSessionId
            let bid = waveBatchId
            let wireId = waveTrackKey(current)
            Task {
                await api.sendWaveFeedback(
                    station: st,
                    sessionId: sid,
                    type: autoFinished ? "trackFinished" : "skip",
                    trackId: wireId,
                    batchId: bid,
                    totalPlayedSeconds: played
                )
            }
        }

        if isWave && currentIndex >= queue.count - 2 {
            await extendWave()
            // Abort if user started another playlist/album or already skipped while extendWave() was in flight
            guard loadGeneration == startLoadGen, waveGeneration == startWaveGen else { return }
        }

        if currentIndex + 1 < queue.count {
            let prevIndex = currentIndex
            currentIndex += 1
            pendingCrossfadeRevertIndex = withCrossfade ? prevIndex : nil
            await loadCurrentTrack(autoplay: true, startAt: 0, useCrossfade: withCrossfade)
            return
        }

        if !queue.isEmpty && repeatMode == .all {
            let lastTrack = currentTrack
            var revertIndex = currentIndex
            if isShuffle && settings.smartShuffleEnabled && queue.count > 2 {
                let lastArtist = lastTrack?.artists.first.flatMap { !$0.id.isEmpty ? $0.id : $0.name.lowercased() }
                var reshuffled = buildShuffledPool(queue, firstArtistKey: lastArtist)
                // Guarantee the track that just finished doesn't immediately repeat at index 0
                if let finishedBaseId = lastTrack?.baseId,
                   reshuffled.first?.baseId == finishedBaseId,
                   let swapIdx = reshuffled.indices.dropFirst().first(where: { reshuffled[$0].baseId != finishedBaseId }) {
                    reshuffled.swapAt(0, swapIdx)
                }
                queue = reshuffled
                if let lt = lastTrack, let newPos = queue.firstIndex(where: { $0.id == lt.id }) {
                    revertIndex = newPos
                }
            }
            currentIndex = 0
            pendingCrossfadeRevertIndex = withCrossfade ? revertIndex : nil
            await loadCurrentTrack(autoplay: true, startAt: 0, useCrossfade: withCrossfade)
            return
        }

        isCrossfading = false
        pause()
        seek(to: 0)
    }

    func previous(forceTrackSwitch: Bool = false) async {
        if !forceTrackSwitch && progress.currentTime > 3.0 {
            seek(to: 0)
            return
        }
        if currentIndex > 0 {
            currentIndex -= 1
            await loadCurrentTrack(autoplay: true, startAt: 0)
        } else if !queue.isEmpty && repeatMode == .all {
            currentIndex = queue.count - 1
            await loadCurrentTrack(autoplay: true, startAt: 0)
        } else {
            seek(to: 0)
        }
    }

    func toggleShuffle() {
        isShuffle.toggle()
        guard let current = currentTrack else { return }

        if isShuffle {
            originalQueue = queue
            let rest = queue.enumerated().filter { $0.offset != currentIndex }.map { $0.element }
            queue = [current] + buildShuffledPool(rest, firstArtistKey: current.artists.first?.id)
            currentIndex = 0
        } else if !originalQueue.isEmpty {
            queue = originalQueue
            currentIndex = originalQueue.firstIndex(where: { $0.id == current.id }) ?? 0
        }
        persistSession()
    }

    func cycleRepeatMode() {
        repeatMode = repeatMode.next()
        persistSession()
    }

    // MARK: - Queue Operations

    func playNext(_ track: YMTrack) {
        if queue.isEmpty {
            Task { await play(tracks: [track], startIndex: 0) }
            return
        }
        let insertIndex = min(currentIndex + 1, queue.count)
        queue.insert(track, at: insertIndex)
        originalQueue.append(track)
        persistSession()
    }

    func addToQueue(_ track: YMTrack) {
        addToQueue(tracks: [track])
    }

    func addToQueue(tracks: [YMTrack]) {
        let valid = tracks.filter { !$0.id.isEmpty }
        guard !valid.isEmpty else { return }
        if queue.isEmpty {
            Task { await play(tracks: valid, startIndex: 0) }
            return
        }
        queue.append(contentsOf: valid)
        originalQueue.append(contentsOf: valid)
        persistSession()
    }

    func jumpToQueueIndex(_ index: Int) async {
        guard index >= 0, index < queue.count else { return }
        currentIndex = index
        await loadCurrentTrack(autoplay: true, startAt: 0)
    }

    func removeFromQueue(at offsets: IndexSet) {
        for idx in offsets.sorted(by: >) {
            guard idx >= 0, idx < queue.count, idx != currentIndex else { continue }
            let removed = queue.remove(at: idx)
            if let origIdx = originalQueue.firstIndex(where: { $0.id == removed.id }) {
                originalQueue.remove(at: origIdx)
            }
            if idx < currentIndex {
                currentIndex -= 1
            }
        }
        persistSession()
    }

    func moveQueueItems(from source: IndexSet, to destination: Int) {
        var markers = queue.indices.map { $0 == currentIndex }
        queue.move(fromOffsets: source, toOffset: destination)
        markers.move(fromOffsets: source, toOffset: destination)
        if let newIdx = markers.firstIndex(of: true) {
            currentIndex = newIdx
        }
        persistSession()
    }

    func clearUpcomingQueue() {
        guard currentIndex < queue.count else { return }
        let keep = Array(queue.prefix(currentIndex + 1))
        queue = keep
        originalQueue = keep
        persistSession()
    }

    func downloadTrackForOffline(_ track: YMTrack) async throws {
        if await AudioDiskCache.shared.downloadedFileURL(trackId: track.id) != nil {
            return
        }

        if track.isExternal {
            let downloaded = try await ExternalAudioService.shared.downloadExternalAudio(for: track)
            _ = try await AudioDiskCache.shared.saveDownloadedData(
                downloaded.data,
                trackId: track.id,
                codec: downloaded.codec,
                ext: downloaded.ext
            )
            return
        }

        let token = await api.currentToken()
        guard !token.isEmpty else {
            throw YMAPIError.missingToken
        }

        // Prefer uncensored version if enabled & available
        if settings.censorBypassEnabled {
            let knownCensored = await CensorBypassService.shared.isKnownCensored(track.id)
            let prefersOrig = await CensorBypassService.shared.prefersOriginal(for: track.id)
            if knownCensored && !prefersOrig {
                if let cachedCensor = await AudioDiskCache.shared.cachedCensorFileURL(trackId: track.id),
                   await AudioDiskCache.shared.copyToPermanentStorage(from: cachedCensor.url, trackId: track.id, codec: cachedCensor.codec, isCensor: true) != nil {
                    return
                }
                if let remoteURL = await CensorBypassService.shared.replacementURL(for: track.id) {
                    _ = try await AudioDiskCache.shared.downloadToPermanentStorage(
                        from: remoteURL,
                        trackId: track.id,
                        codec: "unknown",
                        isCensor: true
                    )
                    return
                }
            }
        }

        let quality = settings.audioQuality
        if let cached = await AudioDiskCache.shared.cachedFileURL(trackId: track.id, quality: quality),
           await AudioDiskCache.shared.copyToPermanentStorage(from: cached, trackId: track.id, codec: cached.pathExtension) != nil {
            return
        }

        let info = try await streamService.resolveStream(
            trackId: track.id,
            quality: quality,
            token: token,
            censorBypassEnabled: false
        )
        let headers = [
            "X-Yandex-Music-Client": YandexAPIClient.musicClientHeader,
            "User-Agent": "Yandex-Music-API"
        ]
        do {
            _ = try await AudioDiskCache.shared.downloadToPermanentStorage(
                from: info.url,
                trackId: track.id,
                codec: info.codec,
                headers: headers
            )
        } catch {
            await streamService.invalidateCache(for: track.id)
            throw error
        }
    }

    func clearStreamCache() async {
        await streamService.clearCache()
    }

    func toggleCensorVersionForCurrent() async -> Bool {
        guard let track = currentTrack else { return false }
        let nowPrefersOriginal = await CensorBypassService.shared.togglePreferOriginal(for: track.id)
        let resumeAt = progress.currentTime
        let wasPlaying = isPlaying
        await loadCurrentTrack(autoplay: wasPlaying, startAt: resumeAt, forceOriginalStream: nowPrefersOriginal)
        return nowPrefersOriginal
    }

    func downloadTrackToCache(_ track: YMTrack) async -> Bool {
        let token = await api.currentToken()
        guard !token.isEmpty else { return false }
        let quality = settings.audioQuality
        let limitBytes = UInt64(settings.cacheLimitMB) * 1024 * 1024
        do {
            let info = try await streamService.resolveStream(
                trackId: track.id,
                quality: quality,
                token: token,
                censorBypassEnabled: settings.censorBypassEnabled
            )
            if info.isCensorReplaced {
                _ = try await AudioDiskCache.shared.downloadAndCacheCensorAudio(
                    from: info.url,
                    trackId: track.id,
                    maxBytes: limitBytes
                )
                return true
            }
            await AudioDiskCache.shared.cacheAudioInBackground(
                from: info.url,
                trackId: track.id,
                quality: quality,
                codec: info.codec,
                maxBytes: limitBytes
            )
            return true
        } catch {
            return false
        }
    }

    // MARK: - Sleep Timer

    func setSleepTimer(_ option: SleepTimerOption) {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerOption = option

        switch option {
        case .off, .endOfTrack:
            sleepTimerEndDate = nil
        case .minutes(let mins):
            let seconds = TimeInterval(max(1, mins) * 60)
            let endDate = Date().addingTimeInterval(seconds)
            sleepTimerEndDate = endDate
            scheduleSleepTimerTask(until: endDate)
        }
    }

    private func scheduleSleepTimerTask(until endDate: Date) {
        sleepTimerTask?.cancel()
        let remaining = endDate.timeIntervalSinceNow
        guard remaining > 0 else {
            sleepTimerEndDate = nil
            sleepTimerOption = .off
            pause()
            return
        }
        sleepTimerTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.sleepTimerEndDate = nil
            self.sleepTimerOption = .off
            self.pause()
        }
    }

    /// Reconciles wall-clock sleep timer expiration after device sleep (Mach sleep timers pause while locked).
    func reconcileSleepTimerOnForeground() {
        guard case .minutes = sleepTimerOption, let endDate = sleepTimerEndDate else { return }
        if Date() >= endDate {
            cancelSleepTimer()
            if isPlaying {
                pause()
            }
        } else {
            scheduleSleepTimerTask(until: endDate)
        }
    }

    func cancelSleepTimer() {
        setSleepTimer(.off)
    }

    // MARK: - Wave Extension

    private func extendWave() async {
        guard isWave, !isExtendingWave else { return }
        isExtendingWave = true
        defer { isExtendingWave = false }

        let targetGen = waveGeneration
        let targetStation = stationId
        var currentSid = waveSessionId
        var delivered = queue.map { waveTrackKey($0) }
        var known = waveHistorySet.union(queue.map { $0.baseId })
        let inQueue = Set(queue.map { $0.baseId })
        var fallbackPool: [YMTrack] = []

        do {
            for _ in 0..<4 {
                let resp = try await api.waveSession(
                    station: targetStation,
                    sessionId: currentSid,
                    queue: delivered
                )
                guard isWave, waveGeneration == targetGen, stationId == targetStation else { return }
                if let sid = resp.radioSessionId, !sid.isEmpty {
                    currentSid = sid
                    waveSessionId = sid
                }
                if let bid = resp.batchId, !bid.isEmpty { waveBatchId = bid }
                if resp.tracks.isEmpty { break }

                var additions: [YMTrack] = []
                for track in resp.tracks {
                    let wireId = waveTrackKey(track)
                    if !delivered.contains(wireId) {
                        delivered.append(wireId)
                    }
                    if !inQueue.contains(track.baseId) && !fallbackPool.contains(where: { $0.baseId == track.baseId }) {
                        fallbackPool.append(track)
                    }
                    if known.insert(track.baseId).inserted {
                        additions.append(track)
                    }
                }
                if !additions.isEmpty {
                    queue.append(contentsOf: additions)
                    originalQueue = queue
                    rememberWaveTracks(additions)
                    return
                }
            }

            // Fallback for narrow artist/track stations when all returned tracks were in recent 500-track history
            guard isWave, waveGeneration == targetGen, stationId == targetStation else { return }
            if !fallbackPool.isEmpty {
                let batch = Array(fallbackPool.prefix(10))
                queue.append(contentsOf: batch)
                originalQueue = queue
            }
        } catch {
            // Keep existing queue intact if wave extend fails transiently.
        }
    }

    // MARK: - Core Loading Pipeline

    private func cleanupActiveExternalTempFile() {
        if let tmp = activeExternalTempFileURL {
            activeExternalTempFileURL = nil
            try? FileManager.default.removeItem(at: tmp)
        }
    }

    private func loadCurrentTrack(
        autoplay: Bool,
        startAt: Double,
        forceOriginalStream: Bool = false,
        useCrossfade: Bool = false
    ) async {
        guard let track = currentTrack else { return }

        flushListeningStats()
        preloadTask?.cancel()
        preloadTask = nil
        if !useCrossfade {
            pendingCrossfadeRevertIndex = nil
            cancelCrossfade(restoreVolume: false)
        }

        loadGeneration &+= 1
        let gen = loadGeneration
        isStartingWave = false
        externalFallbackAttemptedTrackId = nil
        itemStatusCancellable?.cancel()
        itemStatusCancellable = nil
        isSeeking = false
        pendingSeekTime = startAt
        isLoadingTrack = true
        errorMessage = nil
        progress.currentTime = startAt
        progress.duration = track.durationSeconds
        currentStreamInfo = nil

        if isWave {
            rememberWaveTracks([track])
        }

        // -1. Permanent Offline Downloads ALWAYS win immediately (ZERO network blocking, works in airplane mode!)
        if let downloaded = await AudioDiskCache.shared.downloadedFileURL(trackId: track.id) {
            let canUseDownloaded: Bool
            if downloaded.isCensorReplaced {
                let prefersOrig = await CensorBypassService.shared.prefersOriginal(for: track.id)
                canUseDownloaded = !forceOriginalStream && settings.censorBypassEnabled && !prefersOrig
            } else {
                canUseDownloaded = true
            }
            if canUseDownloaded {
                var knownCensored = false
                if !track.isExternal {
                    knownCensored = await CensorBypassService.shared.isKnownCensored(track.id)
                }
                guard gen == loadGeneration else { return }
                isCensorAvailableForCurrent = downloaded.isCensorReplaced || knownCensored
                let info = YMStreamInfo(
                    trackId: track.id,
                    url: downloaded.url,
                    codec: downloaded.codec,
                    bitrate: 0,
                    source: downloaded.isCensorReplaced ? "FckCensorData (офлайн)" : "offline",
                    isCensorReplaced: downloaded.isCensorReplaced
                )
                let item = AVPlayerItem(asset: AVURLAsset(url: downloaded.url))
                item.audioTimePitchAlgorithm = .timeDomain
                startPreparedItem(item, info: info, track: track, generation: gen, autoplay: autoplay, useCrossfade: useCrossfade)
                return
            }
        }

        // 0. External tracks (SoundCloud / YouTube) bypass Yandex auth/censor/AI filter
        if track.isExternal {
            isCensorAvailableForCurrent = false
            do {
                let extInfo = try await ExternalAudioService.shared.resolveStream(for: track)
                guard gen == loadGeneration else { return }
                let asset: AVURLAsset
                if !extInfo.httpHeaders.isEmpty {
                    asset = AVURLAsset(url: extInfo.url, options: ["AVURLAssetHTTPHeaderFieldsKey": extInfo.httpHeaders])
                } else {
                    asset = AVURLAsset(url: extInfo.url)
                }
                let item = AVPlayerItem(asset: asset)
                item.audioTimePitchAlgorithm = .timeDomain
                startPreparedItem(item, info: extInfo, track: track, generation: gen, autoplay: autoplay, useCrossfade: useCrossfade)
            } catch {
                guard gen == loadGeneration else { return }
                isCrossfading = false
                isLoadingTrack = false
                isPlaying = false
                errorMessage = error.localizedDescription
            }
            return
        }

        // Run AI filter check concurrently in the background so slopless.art latency never stalls playback start.
        if settings.aiTrackAction != .none && autoplay && !forceOriginalStream {
            let action = settings.aiTrackAction
            Task { [weak self] in
                let isAI = await AIFilterService.shared.isAITrack(track)
                guard let self, isAI, self.loadGeneration == gen, self.currentTrack?.id == track.id else { return }
                if action == .dislike {
                    await self.onDislikeAITrack?(track)
                }
                self.errorMessage = "Пропущен ИИ-трек"
                if self.currentIndex + 1 < self.queue.count || self.isWave {
                    await self.next(autoFinished: false)
                }
            }
        }

        let token = await api.currentToken()
        guard !token.isEmpty else {
            isCrossfading = false
            isLoadingTrack = false
            errorMessage = YMAPIError.missingToken.localizedDescription
            return
        }

        let quality = settings.audioQuality
        let censorEnabled = settings.censorBypassEnabled && !forceOriginalStream
        let cacheEnabled = settings.audioCacheEnabled
        let cacheLimitBytes = UInt64(settings.cacheLimitMB) * 1024 * 1024

        do {
            let knownCensored = await CensorBypassService.shared.isKnownCensored(track.id)
            let prefersOrig = await CensorBypassService.shared.prefersOriginal(for: track.id)
            guard gen == loadGeneration else { return }
            isCensorAvailableForCurrent = knownCensored

            let willUseCensorReplacement = censorEnabled && knownCensored && !prefersOrig
            var playerItem: AVPlayerItem?
            var resolvedInfo: YMStreamInfo?

            // 1. Try CensorBypass local download with magic-byte extension sniffing (fixes iOS AVPlayer -11828!)
            if willUseCensorReplacement {
                if let cached = await AudioDiskCache.shared.cachedCensorFileURL(trackId: track.id) {
                    guard gen == loadGeneration else { return }
                    playerItem = AVPlayerItem(asset: AVURLAsset(url: cached.url))
                    resolvedInfo = YMStreamInfo(
                        trackId: track.id,
                        url: cached.url,
                        codec: cached.codec,
                        bitrate: 320,
                        source: "FckCensorData",
                        isCensorReplaced: true
                    )
                } else if let remoteURL = await CensorBypassService.shared.replacementURL(for: track.id) {
                    do {
                        let local = try await AudioDiskCache.shared.downloadAndCacheCensorAudio(
                            from: remoteURL,
                            trackId: track.id,
                            maxBytes: cacheLimitBytes
                        )
                        guard gen == loadGeneration else { return }
                        playerItem = AVPlayerItem(asset: AVURLAsset(url: local.url))
                        resolvedInfo = YMStreamInfo(
                            trackId: track.id,
                            url: local.url,
                            codec: local.codec,
                            bitrate: 320,
                            source: "FckCensorData",
                            isCensorReplaced: true
                        )
                    } catch {
                        // Graceful fallback to original Yandex stream if GitHub fetch fails
                        guard gen == loadGeneration else { return }
                        errorMessage = "Не удалось загрузить без цензуры, включаю оригинал"
                    }
                }
            }

            // 2. Standard Yandex cache or live stream (also used as fallback if censor download failed)
            if playerItem == nil || resolvedInfo == nil {
                if cacheEnabled,
                   let localURL = await AudioDiskCache.shared.cachedFileURL(trackId: track.id, quality: quality) {
                    guard gen == loadGeneration else { return }
                    playerItem = AVPlayerItem(asset: AVURLAsset(url: localURL))
                    resolvedInfo = YMStreamInfo(
                        trackId: track.id,
                        url: localURL,
                        codec: localURL.pathExtension.isEmpty ? quality.shortTitle : localURL.pathExtension,
                        bitrate: 0,
                        source: "cache",
                        isCensorReplaced: false
                    )
                } else {
                    let info = try await streamService.resolveStream(
                        trackId: track.id,
                        quality: quality,
                        token: token,
                        censorBypassEnabled: false
                    )
                    guard gen == loadGeneration else { return }
                    let headers = [
                        "X-Yandex-Music-Client": YandexAPIClient.musicClientHeader,
                        "User-Agent": "Yandex-Music-API"
                    ]
                    let asset = AVURLAsset(
                        url: info.url,
                        options: ["AVURLAssetHTTPHeaderFieldsKey": headers]
                    )
                    playerItem = AVPlayerItem(asset: asset)
                    resolvedInfo = info

                    if cacheEnabled {
                        await AudioDiskCache.shared.cacheAudioInBackground(
                            from: info.url,
                            trackId: track.id,
                            quality: quality,
                            codec: info.codec,
                            maxBytes: cacheLimitBytes
                        )
                    }
                }
            }

            guard gen == loadGeneration, let finalItem = playerItem, let finalInfo = resolvedInfo else { return }
            finalItem.audioTimePitchAlgorithm = .timeDomain
            startPreparedItem(finalItem, info: finalInfo, track: track, generation: gen, autoplay: autoplay, useCrossfade: useCrossfade)
        } catch {
            guard gen == loadGeneration else { return }
            isCrossfading = false
            isLoadingTrack = false
            isPlaying = false
            errorMessage = error.localizedDescription
        }
    }

    private func startPreparedItem(
        _ finalItem: AVPlayerItem,
        info finalInfo: YMStreamInfo,
        track: YMTrack,
        generation gen: UInt64,
        autoplay: Bool,
        useCrossfade: Bool
    ) {
        let configuredFade = (useCrossfade && isCrossfading) ? settings.crossfadeSeconds : 0
        let effectiveAutoplay = (useCrossfade && !isCrossfading) ? false : autoplay
        pendingCrossfadeRevertIndex = nil

        // Compute actual remaining playback time on the outgoing player so crossfade finishes before track end
        var actualFadeDuration: Double = 0
        if configuredFade > 0, effectiveAutoplay, let existingItem = avPlayer.currentItem {
            let currentSecs = avPlayer.currentTime().seconds
            let itemDur = existingItem.duration.seconds
            let dur = (itemDur.isFinite && itemDur > 0) ? itemDur : progress.duration
            let remaining = (currentSecs.isFinite && dur.isFinite) ? (dur - currentSecs) : 0
            if remaining >= 0.35 {
                actualFadeDuration = min(configuredFade, remaining)
            }
        }

        let shouldCrossfade = actualFadeDuration > 0

        // Preserve any previous external temp file during crossfade, or delete it right after replacement
        let previousTempURL = (activeExternalTempFileURL != finalInfo.url) ? activeExternalTempFileURL : nil
        if previousTempURL != nil {
            activeExternalTempFileURL = nil
        }

        currentStreamInfo = finalInfo

        if shouldCrossfade {
            // A/B deck swap: keep the outgoing track playing uninterrupted on its OWN AVPlayer.
            // Never attach an existing AVPlayerItem to a second AVPlayer (AVFoundation throws NSInvalidArgumentException).
            cancelCrossfade()
            detachTimeObserver()

            let oldPlayer = avPlayer
            let incomingPlayer = AVPlayer()
            incomingPlayer.automaticallyWaitsToMinimizeStalling = true
            incomingPlayer.volume = 0.0

            avPlayer = incomingPlayer
            attachTimeObserver(to: incomingPlayer)
            incomingPlayer.replaceCurrentItem(with: finalItem)

            observeCurrentItemStatus(
                finalItem,
                generation: gen,
                track: track,
                isCensorReplaced: finalInfo.isCensorReplaced,
                autoplay: effectiveAutoplay
            )

            activateAudioSession()
            runCrossfade(
                outgoingPlayer: oldPlayer,
                duration: actualFadeDuration,
                outgoingTempURL: previousTempURL
            )
            isPlaying = true
        } else {
            cancelCrossfade()
            if let previousTempURL {
                try? FileManager.default.removeItem(at: previousTempURL)
            }

            avPlayer.replaceCurrentItem(with: finalItem)
            observeCurrentItemStatus(
                finalItem,
                generation: gen,
                track: track,
                isCensorReplaced: finalInfo.isCensorReplaced,
                autoplay: effectiveAutoplay
            )

            if effectiveAutoplay {
                activateAudioSession()
                avPlayer.volume = 1.0
                avPlayer.play()
                avPlayer.rate = settings.playbackSpeed
                isPlaying = true
            } else {
                avPlayer.volume = 1.0
                avPlayer.pause()
                isPlaying = false
            }
        }

        statsTrack = track
        statsAccumulatedSeconds = 0
        statsPlayRecorded = false

        isLoadingTrack = false
        recordRecentTrack(track)
        rememberShuffleTrack(track)
        persistSession()
        updateNowPlayingInfo()
        loadArtworkForNowPlaying(track: track)
        scheduleNextTrackPreload(generation: gen)

        if isWave && effectiveAutoplay && !track.isExternal {
            let st = stationId
            let sid = waveSessionId
            let bid = waveBatchId
            let wireId = waveTrackKey(track)
            Task {
                await api.sendWaveFeedback(
                    station: st,
                    sessionId: sid,
                    type: "trackStarted",
                    trackId: wireId,
                    batchId: bid
                )
            }
            if currentIndex >= queue.count - 2 {
                Task { [weak self] in
                    await self?.extendWave()
                }
            }
        }
    }

    private func runCrossfade(outgoingPlayer oldPlayer: AVPlayer, duration: Double, outgoingTempURL: URL? = nil) {
        outgoingExternalTempFileURL = outgoingTempURL
        outgoingPlayer = oldPlayer
        isCrossfading = true

        if oldPlayer.rate == 0 {
            oldPlayer.play()
            oldPlayer.rate = settings.playbackSpeed
        }

        avPlayer.volume = 0.0
        avPlayer.play()
        avPlayer.rate = settings.playbackSpeed

        let steps = 30
        let stepNs = UInt64(max(0.03, duration / Double(steps)) * 1_000_000_000)

        crossfadeTask = Task { [weak self] in
            for step in 1...steps {
                try? await Task.sleep(nanoseconds: stepNs)
                guard let self, !Task.isCancelled else { return }
                let t = Double(step) / Double(steps)
                // Equal-power fade curve avoids the -3 dB mid-transition volume dip
                let fadeIn = Float(sin(t * Double.pi * 0.5))
                let fadeOut = Float(cos(t * Double.pi * 0.5))
                self.avPlayer.volume = fadeIn
                self.outgoingPlayer?.volume = max(0, fadeOut)
            }
            guard let self, !Task.isCancelled else { return }
            self.outgoingPlayer?.pause()
            self.outgoingPlayer?.replaceCurrentItem(with: nil)
            self.outgoingPlayer = nil
            if let outTmp = self.outgoingExternalTempFileURL {
                self.outgoingExternalTempFileURL = nil
                try? FileManager.default.removeItem(at: outTmp)
            }
            self.avPlayer.volume = 1.0
            self.isCrossfading = false
        }
    }

    private func cancelCrossfade(restoreVolume: Bool = true) {
        crossfadeTask?.cancel()
        crossfadeTask = nil
        outgoingPlayer?.pause()
        outgoingPlayer?.replaceCurrentItem(with: nil)
        outgoingPlayer = nil
        if let outTmp = outgoingExternalTempFileURL {
            outgoingExternalTempFileURL = nil
            try? FileManager.default.removeItem(at: outTmp)
        }
        if restoreVolume {
            avPlayer.volume = 1.0
        }
        isCrossfading = false
    }

    private func scheduleNextTrackPreload(generation gen: UInt64) {
        preloadTask?.cancel()
        guard settings.preloadNextTrack else { return }
        let nextIdx = currentIndex + 1
        guard nextIdx < queue.count else { return }
        let nextTrack = queue[nextIdx]
        let quality = settings.audioQuality
        let censorEnabled = settings.censorBypassEnabled
        let cacheEnabled = settings.audioCacheEnabled
        let cacheLimitBytes = UInt64(settings.cacheLimitMB) * 1024 * 1024

        preloadTask = Task(priority: .utility) { [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard let self, !Task.isCancelled, self.loadGeneration == gen else { return }

            // Skip network preload completely if next track is already downloaded on iPhone disk
            if await AudioDiskCache.shared.downloadedFileURL(trackId: nextTrack.id) != nil {
                return
            }

            if nextTrack.isExternal {
                _ = try? await ExternalAudioService.shared.resolveStream(for: nextTrack)
                return
            }

            let token = await self.api.currentToken()
            guard !token.isEmpty, !Task.isCancelled else { return }

            let knownCensored = await CensorBypassService.shared.isKnownCensored(nextTrack.id)
            let prefersOrig = await CensorBypassService.shared.prefersOriginal(for: nextTrack.id)
            if censorEnabled && knownCensored && !prefersOrig {
                if await AudioDiskCache.shared.cachedCensorFileURL(trackId: nextTrack.id) == nil,
                   let remoteURL = await CensorBypassService.shared.replacementURL(for: nextTrack.id) {
                    _ = try? await AudioDiskCache.shared.downloadAndCacheCensorAudio(
                        from: remoteURL,
                        trackId: nextTrack.id,
                        maxBytes: cacheLimitBytes
                    )
                }
                return
            }

            if cacheEnabled, await AudioDiskCache.shared.cachedFileURL(trackId: nextTrack.id, quality: quality) != nil {
                return
            }

            if let info = try? await self.streamService.resolveStream(
                trackId: nextTrack.id,
                quality: quality,
                token: token,
                censorBypassEnabled: false
            ), cacheEnabled {
                await AudioDiskCache.shared.cacheAudioInBackground(
                    from: info.url,
                    trackId: nextTrack.id,
                    quality: quality,
                    codec: info.codec,
                    maxBytes: cacheLimitBytes
                )
            }
        }
    }

    private func flushListeningStats() {
        guard let track = statsTrack, statsAccumulatedSeconds >= 5 else {
            statsAccumulatedSeconds = 0
            return
        }
        ListeningStatsStore.shared.recordListen(
            track: track,
            listenedSeconds: statsAccumulatedSeconds,
            countAsPlay: false
        )
        statsAccumulatedSeconds = 0
    }

    // MARK: - Now Playing Info

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artistNames,
            MPMediaItemPropertyPlaybackDuration: progress.duration > 0 ? progress.duration : track.durationSeconds,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: progress.currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(settings.playbackSpeed) : 0.0
        ]

        if let albumTitle = track.albumTitle, !albumTitle.isEmpty {
            info[MPMediaItemPropertyAlbumTitle] = albumTitle
        }

        if currentArtworkTrackId == track.id, let image = currentArtworkImage {
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            info[MPMediaItemPropertyArtwork] = artwork
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        refreshRemoteLikeState()
        onWidgetStateChanged?(currentArtworkTrackId == track.id ? currentArtworkImage : nil)
    }

    private func loadArtworkForNowPlaying(track: YMTrack) {
        let urlStr = track.coverURLLarge ?? track.coverURL
        let trackId = track.id
        Task { [weak self] in
            async let imageReq = ImageCache.shared.image(for: urlStr)
            async let colorReq = ArtworkColorExtractor.shared.dominantColor(
                for: track.coverURL ?? urlStr,
                fallback: Color(hex: 0x3D3D45)
            )
            let (image, extracted) = await (imageReq, colorReq)
            await MainActor.run {
                guard let self, self.currentTrack?.id == trackId else { return }
                self.currentArtworkTrackId = trackId
                self.currentArtworkImage = image
                withAnimation(.easeInOut(duration: 0.45)) {
                    self.dominantColor = extracted
                }
                self.updateNowPlayingInfo()
            }
        }
    }

    // MARK: - Persistence & Recents

    func persistSession() {
        flushListeningStats()
        guard !queue.isEmpty else { return }
        let maxKeep = 150
        let windowQueue: [YMTrack]
        let windowIndex: Int
        if queue.count <= maxKeep {
            windowQueue = queue
            windowIndex = max(0, min(currentIndex, queue.count - 1))
        } else {
            let start = max(0, min(currentIndex - 30, queue.count - maxKeep))
            windowQueue = Array(queue[start..<(start + maxKeep)])
            windowIndex = max(0, min(currentIndex - start, windowQueue.count - 1))
        }
        let session = PersistedPlaybackSession(
            queue: windowQueue,
            originalQueue: isShuffle ? Array(originalQueue.prefix(maxKeep)) : windowQueue,
            currentIndex: windowIndex,
            positionSeconds: progress.currentTime,
            isShuffle: isShuffle,
            repeatMode: repeatMode,
            isWave: isWave,
            stationId: stationId,
            stationName: stationName
        )
        PersistenceStore.saveSession(session)
    }

    private func restorePersistedSession() {
        guard let saved = PersistenceStore.loadSession(), !saved.queue.isEmpty else { return }
        queue = saved.queue
        originalQueue = saved.originalQueue.isEmpty ? saved.queue : saved.originalQueue
        currentIndex = max(0, min(saved.currentIndex, saved.queue.count - 1))
        progress.currentTime = saved.positionSeconds
        progress.duration = saved.queue[currentIndex].durationSeconds
        isShuffle = saved.isShuffle
        repeatMode = saved.repeatMode
        isWave = saved.isWave
        if let sid = saved.stationId { stationId = sid }
        if let sname = saved.stationName { stationName = sname }
        isPlaying = false
        updateNowPlayingInfo()
        if let current = currentTrack {
            loadArtworkForNowPlaying(track: current)
        }
    }

    private func recordRecentTrack(_ track: YMTrack) {
        recentTracks.removeAll { $0.id == track.id }
        recentTracks.insert(track, at: 0)
        if recentTracks.count > 40 {
            recentTracks = Array(recentTracks.prefix(40))
        }
        PersistenceStore.saveRecentTracks(recentTracks)
    }

    private func dedupeTracks(_ list: [YMTrack]) -> [YMTrack] {
        var seen: Set<String> = []
        return list.filter { seen.insert($0.id).inserted }
    }
}
