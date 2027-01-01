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

    var uniqueKey: String {
        id.isEmpty ? "name:\(name.lowercased())" : id
    }
}

struct MonthlyStatsBucket: Codable, Sendable {
    var totalPlays: Int = 0
    var totalSeconds: Double = 0
    var tracks: [String: TrackPlayStat] = [:]
    var artists: [String: ArtistPlayStat] = [:]
    var activeDays: Set<String> = []
}

struct ListeningRecapSummary: Sendable {
    let periodKey: String? // nil == all time, "yyyy-MM" == specific month
    let periodTitle: String
    let totalPlays: Int
    let totalSeconds: Double
    let uniqueArtistsCount: Int
    let activeDaysCount: Int
    let topArtists: [ArtistPlayStat]
    let topTracks: [TrackPlayStat]

    var isEmpty: Bool {
        totalPlays == 0 && totalSeconds < 5
    }

    var vibeBadge: String {
        let hours = totalSeconds / 3600.0
        if hours >= 40 { return "ГИПЕРЗВУК" }
        if hours >= 15 { return "МЕЛОМАН" }
        if uniqueArtistsCount >= 25 { return "ИССЛЕДОВАТЕЛЬ" }
        if totalPlays >= 30 { return "НА ОДНОЙ ВОЛНЕ" }
        return "В ПОТОКЕ AETHER"
    }
}

struct ListeningStatsSnapshot: Codable, Sendable {
    var totalPlays: Int = 0
    var totalSeconds: Double = 0
    var tracks: [String: TrackPlayStat] = [:]
    var artists: [String: ArtistPlayStat] = [:]
    var monthly: [String: MonthlyStatsBucket] = [:]

    init(
        totalPlays: Int = 0,
        totalSeconds: Double = 0,
        tracks: [String: TrackPlayStat] = [:],
        artists: [String: ArtistPlayStat] = [:],
        monthly: [String: MonthlyStatsBucket] = [:]
    ) {
        self.totalPlays = totalPlays
        self.totalSeconds = totalSeconds
        self.tracks = tracks
        self.artists = artists
        self.monthly = monthly
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.totalPlays = try c.decodeIfPresent(Int.self, forKey: .totalPlays) ?? 0
        self.totalSeconds = try c.decodeIfPresent(Double.self, forKey: .totalSeconds) ?? 0
        self.tracks = try c.decodeIfPresent([String: TrackPlayStat].self, forKey: .tracks) ?? [:]
        self.artists = try c.decodeIfPresent([String: ArtistPlayStat].self, forKey: .artists) ?? [:]
        self.monthly = try c.decodeIfPresent([String: MonthlyStatsBucket].self, forKey: .monthly) ?? [:]
    }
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

    private static let monthKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM"
        return f
    }()

    private static let dayKeyFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let monthDisplayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "LLLL yyyy"
        return f
    }()

    var currentMonthKey: String {
        Self.monthKeyFormatter.string(from: Date())
    }

    var availableMonthKeys: [String] {
        snapshot.monthly.keys
            .filter { key in
                guard let b = snapshot.monthly[key] else { return false }
                return b.totalPlays > 0 || b.totalSeconds >= 5
            }
            .sorted(by: >)
    }

    func displayTitle(forMonthKey key: String) -> String {
        guard let date = Self.monthKeyFormatter.date(from: key) else { return key }
        let raw = Self.monthDisplayFormatter.string(from: date)
        return raw.prefix(1).uppercased() + raw.dropFirst()
    }

    func recap(forMonthKey key: String?) -> ListeningRecapSummary {
        if let key, let bucket = snapshot.monthly[key] {
            let sortedTracks = bucket.tracks.values
                .filter { $0.plays > 0 }
                .sorted { $0.plays != $1.plays ? $0.plays > $1.plays : $0.totalSeconds > $1.totalSeconds }
            let sortedArtists = bucket.artists.values
                .filter { $0.plays > 0 }
                .sorted { $0.plays != $1.plays ? $0.plays > $1.plays : $0.totalSeconds > $1.totalSeconds }
            return ListeningRecapSummary(
                periodKey: key,
                periodTitle: displayTitle(forMonthKey: key),
                totalPlays: bucket.totalPlays,
                totalSeconds: bucket.totalSeconds,
                uniqueArtistsCount: sortedArtists.count,
                activeDaysCount: bucket.activeDays.count,
                topArtists: sortedArtists,
                topTracks: sortedTracks
            )
        }

        let allDays = snapshot.monthly.values.reduce(into: Set<String>()) { $0.formUnion($1.activeDays) }
        return ListeningRecapSummary(
            periodKey: nil,
            periodTitle: "За всё время",
            totalPlays: snapshot.totalPlays,
            totalSeconds: snapshot.totalSeconds,
            uniqueArtistsCount: playedArtistsCount,
            activeDaysCount: allDays.count,
            topArtists: topArtists,
            topTracks: topTracks
        )
    }

    func recordListen(track: YMTrack, listenedSeconds: Double, countAsPlay: Bool) {
        let validSec = max(0, listenedSeconds)
        guard countAsPlay || validSec >= 5 else { return }
        let now = Date()
        let monthKey = Self.monthKeyFormatter.string(from: now)
        let dayKey = Self.dayKeyFormatter.string(from: now)

        snapshot.totalSeconds += validSec
        if countAsPlay {
            snapshot.totalPlays += 1
        }

        let trackKey = track.baseId
        Self.accumulateTrack(track, key: trackKey, seconds: validSec, countAsPlay: countAsPlay, now: now, into: &snapshot.tracks)
        Self.accumulateArtists(track, seconds: validSec, countAsPlay: countAsPlay, now: now, into: &snapshot.artists)

        // Accumulate monthly bucket
        var bucket = snapshot.monthly[monthKey] ?? MonthlyStatsBucket()
        bucket.totalSeconds += validSec
        if countAsPlay {
            bucket.totalPlays += 1
        }
        bucket.activeDays.insert(dayKey)
        Self.accumulateTrack(track, key: trackKey, seconds: validSec, countAsPlay: countAsPlay, now: now, into: &bucket.tracks)
        Self.accumulateArtists(track, seconds: validSec, countAsPlay: countAsPlay, now: now, into: &bucket.artists)
        snapshot.monthly[monthKey] = bucket

        // Keep at most last 24 months to keep file compact
        if snapshot.monthly.count > 24 {
            let stale = snapshot.monthly.keys.sorted().prefix(snapshot.monthly.count - 24)
            for k in stale {
                snapshot.monthly.removeValue(forKey: k)
            }
        }

        persist()
    }

    private static func accumulateTrack(
        _ track: YMTrack,
        key: String,
        seconds: Double,
        countAsPlay: Bool,
        now: Date,
        into dict: inout [String: TrackPlayStat]
    ) {
        if var existing = dict[key] {
            existing.title = track.title
            existing.artistNames = track.artistNames
            if let cover = track.coverURL { existing.coverURL = cover }
            if countAsPlay { existing.plays += 1 }
            existing.totalSeconds += seconds
            existing.lastPlayedAt = now
            dict[key] = existing
        } else {
            dict[key] = TrackPlayStat(
                id: key,
                title: track.title,
                artistNames: track.artistNames,
                coverURL: track.coverURL,
                plays: countAsPlay ? 1 : 0,
                totalSeconds: seconds,
                lastPlayedAt: now
            )
        }
    }

    private static func accumulateArtists(
        _ track: YMTrack,
        seconds: Double,
        countAsPlay: Bool,
        now: Date,
        into dict: inout [String: ArtistPlayStat]
    ) {
        for artist in track.artists where !artist.name.isEmpty {
            let key = artist.id.isEmpty ? artist.name.lowercased() : artist.id
            if var existing = dict[key] {
                existing.name = artist.name
                if let cover = artist.coverURL ?? track.coverURL { existing.coverURL = cover }
                if countAsPlay { existing.plays += 1 }
                existing.totalSeconds += seconds
                existing.lastPlayedAt = now
                dict[key] = existing
            } else {
                dict[key] = ArtistPlayStat(
                    id: artist.id,
                    name: artist.name,
                    coverURL: artist.coverURL ?? track.coverURL,
                    plays: countAsPlay ? 1 : 0,
                    totalSeconds: seconds,
                    lastPlayedAt: now
                )
            }
        }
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
