import Combine
import Foundation

struct TrackPlayStat: Codable, Identifiable, Sendable {
    let id: String
    var title: String
    var artistNames: String
    var coverURL: String?
    var plays: Int
    var totalSeconds: Double
    var lastPlayedAt: Date
}

struct ArtistPlayStat: Codable, Identifiable, Sendable {
    let id: String
    var name: String
    var coverURL: String?
    var plays: Int
    var totalSeconds: Double
    var lastPlayedAt: Date
}

struct ListeningStatsSnapshot: Codable, Sendable {
    var totalPlays: Int = 0
    var totalSeconds: Double = 0
    var tracks: [String: TrackPlayStat] = [:]
    var artists: [String: ArtistPlayStat] = [:]
}

@MainActor
final class ListeningStatsStore: ObservableObject {
    static let shared = ListeningStatsStore()

    @Published private(set) var snapshot: ListeningStatsSnapshot

    private let ioQueue = DispatchQueue(label: "com.aether.stats", qos: .utility)
    private let fileURL: URL

    private init() {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let dir = appSupport.appendingPathComponent("Aether", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = dir.appendingPathComponent("listening_stats.json")

        if let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode(ListeningStatsSnapshot.self, from: data) {
            self.snapshot = decoded
        } else {
            self.snapshot = ListeningStatsSnapshot()
        }
    }

    var topTracks: [TrackPlayStat] {
        snapshot.tracks.values
            .filter { $0.plays > 0 }
            .sorted {
                if $0.plays != $1.plays { return $0.plays > $1.plays }
                return $0.totalSeconds > $1.totalSeconds
            }
    }

    var topArtists: [ArtistPlayStat] {
        snapshot.artists.values
            .filter { $0.plays > 0 }
            .sorted {
                if $0.plays != $1.plays { return $0.plays > $1.plays }
                return $0.totalSeconds > $1.totalSeconds
            }
    }

    var playedArtistsCount: Int {
        snapshot.artists.values.filter { $0.plays > 0 }.count
    }

    func recordListen(track: YMTrack, listenedSeconds: Double, countAsPlay: Bool) {
        let validSec = max(0, listenedSeconds)
        guard countAsPlay || validSec >= 5 else { return }
        let now = Date()

        snapshot.totalSeconds += validSec
        if countAsPlay {
            snapshot.totalPlays += 1
        }

        let trackKey = track.baseId
        if var existing = snapshot.tracks[trackKey] {
            existing.title = track.title
            existing.artistNames = track.artistNames
            if let cover = track.coverURL { existing.coverURL = cover }
            if countAsPlay { existing.plays += 1 }
            existing.totalSeconds += validSec
            existing.lastPlayedAt = now
            snapshot.tracks[trackKey] = existing
        } else {
            snapshot.tracks[trackKey] = TrackPlayStat(
                id: trackKey,
                title: track.title,
                artistNames: track.artistNames,
                coverURL: track.coverURL,
                plays: countAsPlay ? 1 : 0,
                totalSeconds: validSec,
                lastPlayedAt: now
            )
        }

        for artist in track.artists where !artist.name.isEmpty {
            let key = artist.id.isEmpty ? artist.name.lowercased() : artist.id
            if var existing = snapshot.artists[key] {
                existing.name = artist.name
                if let cover = artist.coverURL ?? track.coverURL { existing.coverURL = cover }
                if countAsPlay { existing.plays += 1 }
                existing.totalSeconds += validSec
                existing.lastPlayedAt = now
                snapshot.artists[key] = existing
            } else {
                snapshot.artists[key] = ArtistPlayStat(
                    id: artist.id,
                    name: artist.name,
                    coverURL: artist.coverURL ?? track.coverURL,
                    plays: countAsPlay ? 1 : 0,
                    totalSeconds: validSec,
                    lastPlayedAt: now
                )
            }
        }

        persist()
    }

    func reset() {
        snapshot = ListeningStatsSnapshot()
        let url = fileURL
        ioQueue.async {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func persist() {
        let copy = snapshot
        let url = fileURL
        ioQueue.async {
            if let data = try? JSONEncoder().encode(copy) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}
