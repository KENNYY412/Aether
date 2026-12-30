import Combine
import Foundation
import SwiftUI

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard

    private enum Keys {
        static let audioQuality = "ym_audio_quality"
        static let audioCacheEnabled = "ym_audio_cache_enabled"
        static let cacheLimitMB = "ym_cache_limit_mb"
        static let censorBypassEnabled = "ym_censor_bypass_enabled"
        static let aiTrackAction = "ym_ai_track_action"
        static let showGeniusAnnotations = "ym_show_genius_annotations"
        static let waveVisualStyle = "ym_wave_visual_style"
        static let accentTheme = "ym_accent_theme"
        static let showPlayerMiniLyrics = "ym_show_player_mini_lyrics"
        static let homeWidgets = "ym_home_widgets_v1"
        static let hiddenPlaylistIDs = "ym_hidden_playlists_v1"
        static let playbackSpeed = "ym_playback_speed_v1"
        static let crossfadeSeconds = "ym_crossfade_seconds_v1"
        static let preloadNextTrack = "ym_preload_next_track_v1"
        static let autoDownloadLikedTracks = "aether_auto_download_liked_v1"
        static let hasCompletedOnboarding = "aether_onboarding_completed_v1"
        static let geniusTokenBackup = "aether_genius_token_backup_v1"
    }

    @Published var audioQuality: YMAudioQuality {
        didSet { defaults.set(audioQuality.rawValue, forKey: Keys.audioQuality) }
    }

    @Published var audioCacheEnabled: Bool {
        didSet { defaults.set(audioCacheEnabled, forKey: Keys.audioCacheEnabled) }
    }

    @Published var cacheLimitMB: Int {
        didSet {
            defaults.set(cacheLimitMB, forKey: Keys.cacheLimitMB)
            Task {
                await AudioDiskCache.shared.enforceLimit(maxBytes: UInt64(cacheLimitMB) * 1024 * 1024)
            }
        }
    }

    @Published var censorBypassEnabled: Bool {
        didSet { defaults.set(censorBypassEnabled, forKey: Keys.censorBypassEnabled) }
    }

    @Published var aiTrackAction: YMAITrackAction {
        didSet { defaults.set(aiTrackAction.rawValue, forKey: Keys.aiTrackAction) }
    }

    @Published var showGeniusAnnotations: Bool {
        didSet { defaults.set(showGeniusAnnotations, forKey: Keys.showGeniusAnnotations) }
    }

    @Published var waveVisualStyle: YMWaveVisualStyle {
        didSet { defaults.set(waveVisualStyle.rawValue, forKey: Keys.waveVisualStyle) }
    }

    @Published var accentTheme: YMAccentTheme {
        didSet { defaults.set(accentTheme.rawValue, forKey: Keys.accentTheme) }
    }

    @Published var showPlayerMiniLyrics: Bool {
        didSet { defaults.set(showPlayerMiniLyrics, forKey: Keys.showPlayerMiniLyrics) }
    }

    @Published var homeWidgets: [HomeWidgetConfig] {
        didSet { persistHomeWidgets() }
    }

    @Published var hiddenPlaylistIDs: Set<String> {
        didSet { defaults.set(Array(hiddenPlaylistIDs), forKey: Keys.hiddenPlaylistIDs) }
    }

    @Published var playbackSpeed: Float {
        didSet { defaults.set(playbackSpeed, forKey: Keys.playbackSpeed) }
    }

    @Published var crossfadeSeconds: Double {
        didSet { defaults.set(crossfadeSeconds, forKey: Keys.crossfadeSeconds) }
    }

    @Published var preloadNextTrack: Bool {
        didSet { defaults.set(preloadNextTrack, forKey: Keys.preloadNextTrack) }
    }

    @Published var autoDownloadLikedTracks: Bool {
        didSet { defaults.set(autoDownloadLikedTracks, forKey: Keys.autoDownloadLikedTracks) }
    }

    @Published var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
    }

    @Published var hasGeniusToken: Bool

    static let cacheLimitOptions: [Int] = [100, 250, 500, 1000, 2000]
    static let speedOptions: [Float] = [0.5, 0.75, 0.85, 1.0, 1.15, 1.25, 1.5, 1.75, 2.0]
    static let crossfadeOptions: [Double] = [0, 2, 4, 6, 8, 10, 12]

    var accentColor: Color {
        Color(hex: accentTheme.colorHex)
    }

    var accentForegroundColor: Color {
        accentTheme.usesDarkForeground ? Color.black : Color.white
    }

    private init() {
        let qualityRaw = defaults.string(forKey: Keys.audioQuality) ?? YMAudioQuality.high.rawValue
        self.audioQuality = YMAudioQuality(rawValue: qualityRaw) ?? .high

        if defaults.object(forKey: Keys.audioCacheEnabled) == nil {
            self.audioCacheEnabled = true
        } else {
            self.audioCacheEnabled = defaults.bool(forKey: Keys.audioCacheEnabled)
        }

        let storedLimit = defaults.integer(forKey: Keys.cacheLimitMB)
        self.cacheLimitMB = storedLimit > 0 ? storedLimit : 500

        if defaults.object(forKey: Keys.censorBypassEnabled) == nil {
            self.censorBypassEnabled = true
        } else {
            self.censorBypassEnabled = defaults.bool(forKey: Keys.censorBypassEnabled)
        }

        let aiRaw = defaults.string(forKey: Keys.aiTrackAction) ?? YMAITrackAction.none.rawValue
        self.aiTrackAction = YMAITrackAction(rawValue: aiRaw) ?? .none

        if defaults.object(forKey: Keys.showGeniusAnnotations) == nil {
            self.showGeniusAnnotations = true
        } else {
            self.showGeniusAnnotations = defaults.bool(forKey: Keys.showGeniusAnnotations)
        }

        let waveRaw = defaults.string(forKey: Keys.waveVisualStyle) ?? YMWaveVisualStyle.orb.rawValue
        self.waveVisualStyle = YMWaveVisualStyle(rawValue: waveRaw) ?? .orb

        let accentRaw = defaults.string(forKey: Keys.accentTheme) ?? YMAccentTheme.violet.rawValue
        self.accentTheme = YMAccentTheme(rawValue: accentRaw) ?? .violet

        if defaults.object(forKey: Keys.showPlayerMiniLyrics) == nil {
            self.showPlayerMiniLyrics = true
        } else {
            self.showPlayerMiniLyrics = defaults.bool(forKey: Keys.showPlayerMiniLyrics)
        }

        if let data = defaults.data(forKey: Keys.homeWidgets),
           let decoded = try? JSONDecoder().decode([HomeWidgetConfig].self, from: data),
           !decoded.isEmpty {
            var merged = decoded
            for def in HomeWidgetConfig.defaults where !merged.contains(where: { $0.kind == def.kind }) {
                merged.append(def)
            }
            self.homeWidgets = merged
        } else {
            self.homeWidgets = HomeWidgetConfig.defaults
        }

        self.hiddenPlaylistIDs = Set(defaults.stringArray(forKey: Keys.hiddenPlaylistIDs) ?? [])

        let savedSpeed = defaults.float(forKey: Keys.playbackSpeed)
        self.playbackSpeed = (savedSpeed >= 0.5 && savedSpeed <= 2.0) ? savedSpeed : 1.0

        let savedCrossfade = defaults.double(forKey: Keys.crossfadeSeconds)
        self.crossfadeSeconds = (savedCrossfade >= 0 && savedCrossfade <= 12) ? savedCrossfade : 0

        if defaults.object(forKey: Keys.preloadNextTrack) == nil {
            self.preloadNextTrack = true
        } else {
            self.preloadNextTrack = defaults.bool(forKey: Keys.preloadNextTrack)
        }

        self.autoDownloadLikedTracks = defaults.bool(forKey: Keys.autoDownloadLikedTracks)
        self.hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)

        let restored = Self.loadGeniusTokenFromAnyStore(defaults: defaults)
        if let restored, !restored.isEmpty {
            Self.persistGeniusTokenToAllStores(restored, defaults: defaults)
            self.hasGeniusToken = true
        } else {
            self.hasGeniusToken = false
        }
    }

    private static var geniusTokenFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Aether", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("genius_token.txt")
    }

    private static func loadGeniusTokenFromAnyStore(defaults: UserDefaults) -> String? {
        if let kc = KeychainStore.load(.geniusAccessToken)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !kc.isEmpty {
            return kc
        }
        if let ud = defaults.string(forKey: Keys.geniusTokenBackup)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !ud.isEmpty {
            return ud
        }
        if let fileText = try? String(contentsOf: geniusTokenFileURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !fileText.isEmpty {
            return fileText
        }
        return nil
    }

    private static func persistGeniusTokenToAllStores(_ token: String, defaults: UserDefaults) {
        KeychainStore.save(token, for: .geniusAccessToken)
        defaults.set(token, forKey: Keys.geniusTokenBackup)
        defaults.synchronize()
        try? token.write(to: geniusTokenFileURL, atomically: true, encoding: .utf8)
    }

    var geniusToken: String? {
        guard let token = Self.loadGeniusTokenFromAnyStore(defaults: defaults) else { return nil }
        return token
    }

    var geniusTokenHint: String? {
        guard let token = geniusToken, token.count >= 4 else { return nil }
        return "••••\(token.suffix(4))"
    }

    func saveGeniusToken(_ raw: String) {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty {
            clearGeniusToken()
        } else {
            Self.persistGeniusTokenToAllStores(cleaned, defaults: defaults)
            hasGeniusToken = true
        }
    }

    func clearGeniusToken() {
        KeychainStore.delete(.geniusAccessToken)
        defaults.removeObject(forKey: Keys.geniusTokenBackup)
        try? FileManager.default.removeItem(at: Self.geniusTokenFileURL)
        hasGeniusToken = false
    }

    func resetHomeWidgets() {
        homeWidgets = HomeWidgetConfig.defaults
    }

    func moveHomeWidgets(from source: IndexSet, to destination: Int) {
        homeWidgets.move(fromOffsets: source, toOffset: destination)
    }

    func isPlaylistHidden(_ playlist: YMPlaylist) -> Bool {
        hiddenPlaylistIDs.contains(playlist.id)
    }

    func toggleHidePlaylist(_ playlist: YMPlaylist) {
        if hiddenPlaylistIDs.contains(playlist.id) {
            hiddenPlaylistIDs.remove(playlist.id)
        } else {
            hiddenPlaylistIDs.insert(playlist.id)
        }
    }

    private func persistHomeWidgets() {
        if let data = try? JSONEncoder().encode(homeWidgets) {
            defaults.set(data, forKey: Keys.homeWidgets)
        }
    }
}
