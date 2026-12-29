import Foundation

/// Port of mashiro's AI track/artist check via slopless.art (desktop/src-tauri/src/commands/ai.rs).
actor AIFilterService {
    static let shared = AIFilterService()

    private static let apiBase = "https://slopless.art"
    private static let artistThreshold = 0.05
    private static let trackThreshold = 0.5

    private var trackCache: [String: Bool] = [:]
    private var artistCache: [String: Bool] = [:]
    private let session: URLSession

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 6
        self.session = URLSession(configuration: config)
    }

    func isAITrack(_ track: YMTrack) async -> Bool {
        let baseId = track.baseId
        if let cached = trackCache[baseId] {
            if cached { return true }
        } else {
            let trackFlag = await checkTrack(id: baseId)
            trackCache[baseId] = trackFlag
            if trackFlag { return true }
        }

        for artist in track.artists where !artist.id.isEmpty {
            if let cached = artistCache[artist.id] {
                if cached { return true }
            } else {
                let artistFlag = await checkArtist(id: artist.id)
                artistCache[artist.id] = artistFlag
                if artistFlag { return true }
            }
        }
        return false
    }

    private func checkTrack(id: String) async -> Bool {
        guard let url = URL(string: "\(Self.apiBase)/api/track/\(id)") else { return false }
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let json = try? JSONDecoder().decode(JSONValue.self, from: data),
              let score = json["score"]?.doubleValue else {
            return false
        }
        return score > Self.trackThreshold
    }

    private func checkArtist(id: String) async -> Bool {
        guard let url = URL(string: "\(Self.apiBase)/api/artist/\(id)") else { return false }
        guard let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let json = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return false
        }
        let aiTracks = json["aiTracks"]?.doubleValue ?? 0
        let total = json["totalTracks"]?.doubleValue ?? 0
        return total > 0 && (aiTracks / total) >= Self.artistThreshold
    }
}
