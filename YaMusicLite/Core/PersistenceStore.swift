import Foundation

struct PersistedPlaybackSession: Codable, Sendable {
    let queue: [YMTrack]
    let originalQueue: [YMTrack]
    let currentIndex: Int
    let positionSeconds: Double
    let isShuffle: Bool
    let repeatMode: YMRepeatMode
    let isWave: Bool
    let stationId: String?
    let stationName: String?
}

enum PersistenceStore {
    private static var baseDirectory: URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let dir = appSupport.appendingPathComponent("YaMusicLite", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var sessionURL: URL {
        baseDirectory.appendingPathComponent("playback_session.json")
    }

    private static var recentsURL: URL {
        baseDirectory.appendingPathComponent("recent_tracks.json")
    }

    static func saveSession(_ session: PersistedPlaybackSession) {
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(session) {
            try? data.write(to: sessionURL, options: .atomic)
        }
    }

    static func loadSession() -> PersistedPlaybackSession? {
        guard let data = try? Data(contentsOf: sessionURL) else { return nil }
        return try? JSONDecoder().decode(PersistedPlaybackSession.self, from: data)
    }

    static func clearSession() {
        try? FileManager.default.removeItem(at: sessionURL)
    }

    static func saveRecentTracks(_ tracks: [YMTrack]) {
        let trimmed = Array(tracks.prefix(40))
        if let data = try? JSONEncoder().encode(trimmed) {
            try? data.write(to: recentsURL, options: .atomic)
        }
    }

    static func loadRecentTracks() -> [YMTrack] {
        guard let data = try? Data(contentsOf: recentsURL),
              let tracks = try? JSONDecoder().decode([YMTrack].self, from: data) else {
            return []
        }
        return tracks
    }

    static func clearRecentTracks() {
        try? FileManager.default.removeItem(at: recentsURL)
    }
}
