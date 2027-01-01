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
    private static let ioQueue = DispatchQueue(label: "com.aether.persistence", qos: .utility)

    private static var baseDirectory: URL {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Aether", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var sessionURL: URL {
        baseDirectory.appendingPathComponent("playback_session.json")
    }

    private static var recentsURL: URL {
        baseDirectory.appendingPathComponent("recent_tracks.json")
    }

    private static var profileURL: URL {
        baseDirectory.appendingPathComponent("user_profile.json")
    }

    private static var likedExternalURL: URL {
        baseDirectory.appendingPathComponent("liked_external_tracks.json")
    }

    private static var likedTracksCacheURL: URL {
        baseDirectory.appendingPathComponent("liked_tracks_cache.json")
    }

    private static var playlistsCacheURL: URL {
        baseDirectory.appendingPathComponent("playlists_cache.json")
    }

    private static var likedAlbumsCacheURL: URL {
        baseDirectory.appendingPathComponent("liked_albums_cache.json")
    }

    private static var likedArtistsCacheURL: URL {
        baseDirectory.appendingPathComponent("liked_artists_cache.json")
    }

    private static var downloadedTracksURL: URL {
        baseDirectory.appendingPathComponent("downloaded_tracks.json")
    }

    private static var waveHistoryURL: URL {
        baseDirectory.appendingPathComponent("wave_history.json")
    }

    private static var shuffleHistoryURL: URL {
        baseDirectory.appendingPathComponent("shuffle_history.json")
    }

    static func saveSession(_ session: PersistedPlaybackSession) {
        let url = sessionURL
        ioQueue.async {
            let encoder = JSONEncoder()
            if let data = try? encoder.encode(session) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    static func loadSession() -> PersistedPlaybackSession? {
        guard let data = try? Data(contentsOf: sessionURL) else { return nil }
        return try? JSONDecoder().decode(PersistedPlaybackSession.self, from: data)
    }

    static func clearSession() {
        let url = sessionURL
        ioQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func saveRecentTracks(_ tracks: [YMTrack]) {
        let trimmed = Array(tracks.prefix(40))
        let url = recentsURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(trimmed) {
                try? data.write(to: url, options: .atomic)
            }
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
        let url = recentsURL
        ioQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func saveProfile(_ profile: YMUserProfile) {
        let url = profileURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(profile) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    static func loadProfile() -> YMUserProfile? {
        guard let data = try? Data(contentsOf: profileURL) else { return nil }
        return try? JSONDecoder().decode(YMUserProfile.self, from: data)
    }

    static func clearProfile() {
        let url = profileURL
        ioQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func saveLikedExternalTracks(_ tracks: [YMTrack]) {
        let url = likedExternalURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(tracks) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    static func loadLikedExternalTracks() -> [YMTrack] {
        guard let data = try? Data(contentsOf: likedExternalURL),
              let tracks = try? JSONDecoder().decode([YMTrack].self, from: data) else {
            return []
        }
        return tracks.map { track in
            let rawArtist = track.artists.first?.name ?? ""
            let cleaned = ExternalAudioService.normalizeExternalMetadata(rawTitle: track.title, rawArtist: rawArtist)
            let prefix = track.id.hasPrefix("yt:") ? "ext_yt:" : "ext_sc:"
            return YMTrack(
                id: track.id,
                title: cleaned.title,
                artists: [YMArtist(id: "\(prefix)\(cleaned.artist.lowercased())", name: cleaned.artist, coverURL: track.artists.first?.coverURL)],
                albumId: track.albumId,
                albumTitle: track.albumTitle,
                coverURL: track.coverURL,
                coverURLLarge: track.coverURLLarge,
                durationMs: track.durationMs,
                available: track.available
            )
        }
    }

    static func clearLikedExternalTracks() {
        let url = likedExternalURL
        ioQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Offline Library Snapshots

    static func saveLikedTracksCache(_ tracks: [YMTrack]) {
        let url = likedTracksCacheURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(tracks) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    static func loadLikedTracksCache() -> [YMTrack] {
        guard let data = try? Data(contentsOf: likedTracksCacheURL),
              let tracks = try? JSONDecoder().decode([YMTrack].self, from: data) else {
            return []
        }
        return tracks
    }

    static func savePlaylistsCache(_ playlists: [YMPlaylist]) {
        let url = playlistsCacheURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(playlists) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    static func loadPlaylistsCache() -> [YMPlaylist] {
        guard let data = try? Data(contentsOf: playlistsCacheURL),
              let items = try? JSONDecoder().decode([YMPlaylist].self, from: data) else {
            return []
        }
        return items
    }

    static func saveLikedAlbumsCache(_ albums: [YMAlbumBrief]) {
        let url = likedAlbumsCacheURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(albums) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    static func loadLikedAlbumsCache() -> [YMAlbumBrief] {
        guard let data = try? Data(contentsOf: likedAlbumsCacheURL),
              let items = try? JSONDecoder().decode([YMAlbumBrief].self, from: data) else {
            return []
        }
        return items
    }

    static func saveLikedArtistsCache(_ artists: [YMArtist]) {
        let url = likedArtistsCacheURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(artists) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    static func loadLikedArtistsCache() -> [YMArtist] {
        guard let data = try? Data(contentsOf: likedArtistsCacheURL),
              let items = try? JSONDecoder().decode([YMArtist].self, from: data) else {
            return []
        }
        return items
    }

    static func clearLibraryCaches() {
        let urls = [likedTracksCacheURL, playlistsCacheURL, likedAlbumsCacheURL, likedArtistsCacheURL]
        ioQueue.async {
            for url in urls {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    // MARK: - Permanent Downloaded Tracks Metadata

    static func saveDownloadedTracks(_ tracks: [YMTrack]) {
        let url = downloadedTracksURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(tracks) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    static func loadDownloadedTracks() -> [YMTrack] {
        guard let data = try? Data(contentsOf: downloadedTracksURL),
              let items = try? JSONDecoder().decode([YMTrack].self, from: data) else {
            return []
        }
        return items
    }

    static func clearDownloadedTracks() {
        let url = downloadedTracksURL
        ioQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Persistent My Wave History (prevents repeats across restarts)

    static func saveWaveHistory(_ ids: [String]) {
        let trimmed = Array(ids.suffix(500))
        let url = waveHistoryURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(trimmed) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    static func loadWaveHistory() -> [String] {
        guard let data = try? Data(contentsOf: waveHistoryURL),
              let ids = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return ids
    }

    static func clearWaveHistory() {
        let url = waveHistoryURL
        ioQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Persistent Smart Shuffle History (Anti-Repeat)

    static func saveShuffleHistory(_ ids: [String]) {
        let trimmed = Array(ids.suffix(180))
        let url = shuffleHistoryURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(trimmed) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    static func loadShuffleHistory() -> [String] {
        guard let data = try? Data(contentsOf: shuffleHistoryURL),
              let ids = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return ids
    }

    static func clearShuffleHistory() {
        let url = shuffleHistoryURL
        ioQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
