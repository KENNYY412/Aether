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

    @Published var hasGeniusToken: Bool

    static let cacheLimitOptions: [Int] = [100, 250, 500, 1000, 2000]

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

        let accentRaw = defaults.string(forKey: Keys.accentTheme) ?? YMAccentTheme.gold.rawValue
        self.accentTheme = YMAccentTheme(rawValue: accentRaw) ?? .gold

        if defaults.object(forKey: Keys.showPlayerMiniLyrics) == nil {
            self.showPlayerMiniLyrics = true
        } else {
            self.showPlayerMiniLyrics = defaults.bool(forKey: Keys.showPlayerMiniLyrics)
        }

        if let data = defaults.data(forKey: Keys.homeWidgets),
           let decoded = try? JSONDecoder().decode([HomeWidgetConfig].self, from: data),
           !decoded.isEmpty {
            // Ensure any newly introduced widget kinds are appended
            var merged = decoded
            for def in HomeWidgetConfig.defaults where !merged.contains(where: { $0.kind == def.kind }) {
                merged.append(def)
            }
            self.homeWidgets = merged
        } else {
            self.homeWidgets = HomeWidgetConfig.defaults
        }

        self.hasGeniusToken = (KeychainStore.load(.geniusAccessToken) != nil)
    }

    var geniusToken: String? {
        KeychainStore.load(.geniusAccessToken)
    }

    func saveGeniusToken(_ raw: String) {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty {
            KeychainStore.delete(.geniusAccessToken)
            hasGeniusToken = false
        } else {
            KeychainStore.save(cleaned, for: .geniusAccessToken)
            hasGeniusToken = true
        }
    }

    func clearGeniusToken() {
        KeychainStore.delete(.geniusAccessToken)
        hasGeniusToken = false
    }

    func resetHomeWidgets() {
        homeWidgets = HomeWidgetConfig.defaults
    }

    func moveHomeWidgets(from source: IndexSet, to destination: Int) {
        homeWidgets.move(fromOffsets: source, toOffset: destination)
    }

    private func persistHomeWidgets() {
        if let data = try? JSONEncoder().encode(homeWidgets) {
            defaults.set(data, forKey: Keys.homeWidgets)
        }
    }
}
