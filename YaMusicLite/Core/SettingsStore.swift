import Combine
import Foundation
import ImageIO
import SwiftUI
import UIKit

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
        static let backgroundMode = "aether_background_mode_v1"
        static let backgroundPreset = "aether_background_preset_v1"
        static let backgroundBlurRadius = "aether_background_blur_v1"
        static let backgroundDimOpacity = "aether_background_dim_v1"
        static let smartShuffleEnabled = "aether_smart_shuffle_v1"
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

    @Published var smartShuffleEnabled: Bool {
        didSet { defaults.set(smartShuffleEnabled, forKey: Keys.smartShuffleEnabled) }
    }

    @Published var autoDownloadLikedTracks: Bool {
        didSet { defaults.set(autoDownloadLikedTracks, forKey: Keys.autoDownloadLikedTracks) }
    }

    @Published var hasCompletedOnboarding: Bool {
        didSet { defaults.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding) }
    }

    @Published var backgroundMode: AppBackgroundMode {
        didSet { defaults.set(backgroundMode.rawValue, forKey: Keys.backgroundMode) }
    }

    @Published var backgroundPreset: AppBackgroundPreset {
        didSet { defaults.set(backgroundPreset.rawValue, forKey: Keys.backgroundPreset) }
    }

    @Published var backgroundBlurRadius: Double {
        didSet { defaults.set(backgroundBlurRadius, forKey: Keys.backgroundBlurRadius) }
    }

    @Published var backgroundDimOpacity: Double {
        didSet { defaults.set(backgroundDimOpacity, forKey: Keys.backgroundDimOpacity) }
    }

    @Published private(set) var customBackgroundImage: UIImage?
    private var cachedGeniusToken: String?

    @Published var hasGeniusToken: Bool

    var hasCustomBackground: Bool {
        switch backgroundMode {
        case .oled: return false
        case .preset: return true
        case .photo: return customBackgroundImage != nil
        }
    }

    var surfaceFill: Color {
        if hasCustomBackground {
            return Color(hex: 0x111116).opacity(0.68)
        }
        return Theme.surface
    }

    var surfaceBorder: Color {
        if accentTheme == .yinYang {
            return Color.white.opacity(hasCustomBackground ? 0.22 : 0.16)
        }
        return hasCustomBackground ? Color.white.opacity(0.13) : Theme.line
    }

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

        if defaults.object(forKey: Keys.smartShuffleEnabled) == nil {
            self.smartShuffleEnabled = true
        } else {
            self.smartShuffleEnabled = defaults.bool(forKey: Keys.smartShuffleEnabled)
        }

        self.autoDownloadLikedTracks = defaults.bool(forKey: Keys.autoDownloadLikedTracks)
        self.hasCompletedOnboarding = defaults.bool(forKey: Keys.hasCompletedOnboarding)

        let bgModeRaw = defaults.string(forKey: Keys.backgroundMode) ?? AppBackgroundMode.oled.rawValue
        var resolvedBgMode = AppBackgroundMode(rawValue: bgModeRaw) ?? .oled

        let bgPresetRaw = defaults.string(forKey: Keys.backgroundPreset) ?? AppBackgroundPreset.yinYang.rawValue
        self.backgroundPreset = AppBackgroundPreset(rawValue: bgPresetRaw) ?? .yinYang

        if defaults.object(forKey: Keys.backgroundBlurRadius) == nil {
            self.backgroundBlurRadius = 18.0
        } else {
            self.backgroundBlurRadius = max(0, min(45, defaults.double(forKey: Keys.backgroundBlurRadius)))
        }

        if defaults.object(forKey: Keys.backgroundDimOpacity) == nil {
            self.backgroundDimOpacity = 0.62
        } else {
            self.backgroundDimOpacity = max(0.20, min(0.90, defaults.double(forKey: Keys.backgroundDimOpacity)))
        }

        if let bgData = try? Data(contentsOf: Self.customBackgroundFileURL),
           let loadedImg = UIImage(data: bgData) {
            self.customBackgroundImage = loadedImg
        } else {
            self.customBackgroundImage = nil
            if resolvedBgMode == .photo {
                resolvedBgMode = .oled
            }
        }
        self.backgroundMode = resolvedBgMode

        let restored = Self.loadGeniusTokenFromAnyStore(defaults: defaults)
        if let restored, !restored.isEmpty {
            Self.persistGeniusTokenToAllStores(restored, defaults: defaults)
            self.cachedGeniusToken = restored
            self.hasGeniusToken = true
        } else {
            self.cachedGeniusToken = nil
            self.hasGeniusToken = false
        }
    }

    private static var customBackgroundFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Aether", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("custom_background.jpg")
    }

    func saveCustomBackgroundImageData(_ rawData: Data) async -> Bool {
        let targetURL = Self.customBackgroundFileURL
        let result: UIImage? = await Task.detached(priority: .userInitiated) {
            // Downsample directly from compressed bytes via ImageIO so 48MP HEIC/JPEG photos
            // never decode into a ~200MB full-resolution bitmap (prevents iOS Jetsam OOM).
            guard let source = CGImageSourceCreateWithData(rawData as CFData, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: 1200
            ]
            guard let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return nil
            }
            let resized = UIImage(cgImage: cgThumb)
            guard let jpeg = resized.jpegData(compressionQuality: 0.84) else { return nil }
            do {
                try jpeg.write(to: targetURL, options: .atomic)
                var urlForBackup = targetURL
                var resourceValues = URLResourceValues()
                resourceValues.isExcludedFromBackup = true
                try? urlForBackup.setResourceValues(resourceValues)
                return resized
            } catch {
                return nil
            }
        }.value

        if let result {
            self.customBackgroundImage = result
            self.backgroundMode = .photo
            return true
        }
        return false
    }

    func clearCustomBackgroundPhoto() {
        try? FileManager.default.removeItem(at: Self.customBackgroundFileURL)
        customBackgroundImage = nil
        if backgroundMode == .photo {
            backgroundMode = .oled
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
        var fileURL = geniusTokenFileURL
        try? token.write(to: fileURL, atomically: true, encoding: .utf8)
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? fileURL.setResourceValues(rv)
    }

    var geniusToken: String? {
        if let cachedGeniusToken, !cachedGeniusToken.isEmpty {
            return cachedGeniusToken
        }
        guard let token = Self.loadGeniusTokenFromAnyStore(defaults: defaults) else { return nil }
        cachedGeniusToken = token
        return token
    }

    var geniusTokenHint: String? {
        guard let token = cachedGeniusToken, token.count >= 4 else { return nil }
        return "••••\(token.suffix(4))"
    }

    func saveGeniusToken(_ raw: String) {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty {
            clearGeniusToken()
        } else {
            Self.persistGeniusTokenToAllStores(cleaned, defaults: defaults)
            cachedGeniusToken = cleaned
            hasGeniusToken = true
        }
    }

    func clearGeniusToken() {
        KeychainStore.delete(.geniusAccessToken)
        defaults.removeObject(forKey: Keys.geniusTokenBackup)
        try? FileManager.default.removeItem(at: Self.geniusTokenFileURL)
        cachedGeniusToken = nil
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
