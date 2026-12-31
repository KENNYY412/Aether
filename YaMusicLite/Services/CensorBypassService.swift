import Foundation

enum CensorReportResult: Sendable {
    case sent
    case alreadyReported
    case failed
}

/// Port of mashiro's FckCensorData replacement map (desktop/src/lib/censor.ts).
actor CensorBypassService {
    static let shared = CensorBypassService()

    private static let listURLs = [
        "https://raw.githubusercontent.com/Hazzz895/FckCensorData/refs/heads/main/list.json",
        "https://raw.githubusercontent.com/Hazzz895/FckCensorData/main/list.json"
    ]
    private static let reportEndpointURL = URL(string: "https://pzomqvgckpgkshxhpite.supabase.co/rest/v1/reported_tracks")!
    private static let reportAnonKey = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InB6b21xdmdja3Bna3NoeGhwaXRlIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzUwNTgzNDEsImV4cCI6MjA5MDYzNDM0MX0.ggCxM-ver3gDWUBWyhSBfy3n7rpdW8jtlxRQVCXkhNg"
    private static let cacheTTL: TimeInterval = 60 * 60 * 24
    private static let retryCooldown: TimeInterval = 45

    private struct DiskPayload: Codable {
        let savedAt: TimeInterval
        let map: [String: String]
    }

    private var trackMap: [String: String] = [:]
    private var loaded = false
    private var lastFailedAttempt: Date?
    private var inFlightReports: Set<String> = []
    private let cacheFileURL: URL
    private let preferOriginalKey = "ym_censor_prefer_original_ids"
    private let reportedTrackIDsKey = "aether_reported_censor_ids_v1"

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheFileURL = caches.appendingPathComponent("fck_censor_map.json")
    }

    /// Sends a censorship report directly to the official FckCensor moderation queue (Hazzz895/FckCensorData).
    func reportCensoredTrack(trackId: String) async -> CensorReportResult {
        let baseId = trackId.split(separator: ":").first.map(String.init) ?? trackId
        guard let numericId = Int64(baseId), numericId > 0 else {
            return .failed
        }

        let alreadySaved = Set(UserDefaults.standard.stringArray(forKey: reportedTrackIDsKey) ?? [])
        if alreadySaved.contains(baseId) || inFlightReports.contains(baseId) {
            return .alreadyReported
        }
        inFlightReports.insert(baseId)
        defer { inFlightReports.remove(baseId) }

        let payload: [String: Any] = [
            "track_id": numericId,
            "type": "track",
            "replaced": false
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return .failed
        }

        var req = URLRequest(url: Self.reportEndpointURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.reportAnonKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(Self.reportAnonKey)", forHTTPHeaderField: "Authorization")
        req.setValue("Aether/1.0", forHTTPHeaderField: "User-Agent")

        guard let (_, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return .failed
        }

        var latestReported = Set(UserDefaults.standard.stringArray(forKey: reportedTrackIDsKey) ?? [])
        latestReported.insert(baseId)
        UserDefaults.standard.set(Array(latestReported), forKey: reportedTrackIDsKey)
        return .sent
    }

    func prefersOriginal(for trackId: String) -> Bool {
        let baseId = trackId.split(separator: ":").first.map(String.init) ?? trackId
        let list = UserDefaults.standard.stringArray(forKey: preferOriginalKey) ?? []
        return list.contains(baseId)
    }

    @discardableResult
    func togglePreferOriginal(for trackId: String) -> Bool {
        let baseId = trackId.split(separator: ":").first.map(String.init) ?? trackId
        var set = Set(UserDefaults.standard.stringArray(forKey: preferOriginalKey) ?? [])
        let nowPrefersOriginal: Bool
        if set.contains(baseId) {
            set.remove(baseId)
            nowPrefersOriginal = false
        } else {
            set.insert(baseId)
            nowPrefersOriginal = true
        }
        UserDefaults.standard.set(Array(set), forKey: preferOriginalKey)
        return nowPrefersOriginal
    }

    private var loadTask: Task<Void, Never>?

    func ensureLoaded() async {
        if loaded { return }

        if let existing = loadTask {
            await existing.value
            return
        }

        if let lastFail = lastFailedAttempt, Date().timeIntervalSince(lastFail) < Self.retryCooldown {
            return
        }

        let task = Task {
            await self.performLoad()
        }
        loadTask = task
        await task.value
        loadTask = nil
    }

    private func performLoad() async {
        if loaded { return }

        var staleDiskMap: [String: String]?
        if let data = try? Data(contentsOf: cacheFileURL),
           let payload = try? JSONDecoder().decode(DiskPayload.self, from: data),
           !payload.map.isEmpty {
            if Date().timeIntervalSince1970 - payload.savedAt < Self.cacheTTL {
                trackMap = payload.map
                loaded = true
                return
            }
            staleDiskMap = payload.map
        }

        for urlString in Self.listURLs {
            guard let url = URL(string: urlString) else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 12
            req.setValue("Aether/1.0", forHTTPHeaderField: "User-Agent")

            guard let (data, response) = try? await URLSession.shared.data(for: req),
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let json = try? JSONDecoder().decode(JSONValue.self, from: data) else {
                continue
            }

            let sourceDict = json["tracks"]?.objectValue ?? json.objectValue ?? [:]
            var parsed: [String: String] = [:]
            for (rawKey, val) in sourceDict {
                if let urlStr = val.strictString, !urlStr.isEmpty {
                    let cleanKey = rawKey.split(separator: ":").first.map(String.init) ?? rawKey
                    parsed[cleanKey] = urlStr
                }
            }

            if !parsed.isEmpty {
                trackMap = parsed
                loaded = true
                lastFailedAttempt = nil
                let payload = DiskPayload(savedAt: Date().timeIntervalSince1970, map: parsed)
                if let encoded = try? JSONEncoder().encode(payload) {
                    try? encoded.write(to: cacheFileURL, options: .atomic)
                }
                return
            }
        }

        // Offline fallback: use stale disk cache if network failed, but allow retry once back online.
        if let staleDiskMap, trackMap.isEmpty {
            trackMap = staleDiskMap
        }
        lastFailedAttempt = Date()
    }

    func replacementURL(for trackId: String) async -> URL? {
        await ensureLoaded()
        let baseId = trackId.split(separator: ":").first.map(String.init) ?? trackId
        guard let urlStr = trackMap[baseId] else { return nil }
        return URL(string: urlStr)
    }

    func isKnownCensored(_ trackId: String) async -> Bool {
        await ensureLoaded()
        let baseId = trackId.split(separator: ":").first.map(String.init) ?? trackId
        return trackMap[baseId] != nil
    }

    func allTrackIDs() async -> Set<String> {
        await ensureLoaded()
        return Set(trackMap.keys)
    }

    func clearCache() {
        trackMap.removeAll()
        loaded = false
        lastFailedAttempt = nil
        try? FileManager.default.removeItem(at: cacheFileURL)
    }

    /// Sniffs actual audio container from magic bytes because FckCensorData serves extensionless
    /// raw MP3 and MP4/M4A files with Content-Type: application/octet-stream.
    nonisolated static func detectAudioFormat(from data: Data) -> (ext: String, codec: String) {
        let bytes = [UInt8](data.prefix(16))
        if bytes.count >= 8,
           bytes[4] == 0x66, bytes[5] == 0x74, bytes[6] == 0x79, bytes[7] == 0x70 {
            // ISO BMFF / MP4 / M4A ("....ftyp")
            return ("m4a", "aac")
        }
        if bytes.count >= 4,
           bytes[0] == 0x66, bytes[1] == 0x4C, bytes[2] == 0x61, bytes[3] == 0x43 {
            // "fLaC"
            return ("flac", "flac")
        }
        if bytes.count >= 4,
           bytes[0] == 0x4F, bytes[1] == 0x67, bytes[2] == 0x67, bytes[3] == 0x53 {
            // "OggS"
            return ("ogg", "ogg")
        }
        if bytes.count >= 4,
           bytes[0] == 0x52, bytes[1] == 0x49, bytes[2] == 0x46, bytes[3] == 0x46 {
            // "RIFF" (WAV)
            return ("wav", "wav")
        }
        if bytes.count >= 10,
           bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 {
            // "ID3" tag -> inspect actual audio frame right after ID3v2 header (YouTube HLS segments wrap ADTS AAC in ID3 PRIV)
            let id3Size = (Int(bytes[6] & 0x7F) << 21)
                | (Int(bytes[7] & 0x7F) << 14)
                | (Int(bytes[8] & 0x7F) << 7)
                | Int(bytes[9] & 0x7F)
            let frameOffset = 10 + id3Size
            if data.count >= frameOffset + 2 {
                let b0 = data[data.startIndex + frameOffset]
                let b1 = data[data.startIndex + frameOffset + 1]
                if b0 == 0xFF && (b1 & 0xE0) == 0xE0 {
                    let layer = (b1 >> 1) & 0x03
                    if layer == 0 {
                        return ("aac", "aac")
                    }
                }
            }
            return ("mp3", "mp3")
        }
        if bytes.count >= 3,
           bytes[0] == 0x49, bytes[1] == 0x44, bytes[2] == 0x33 {
            return ("mp3", "mp3")
        }
        if bytes.count >= 2,
           bytes[0] == 0xFF, (bytes[1] & 0xE0) == 0xE0 {
            // Raw MPEG ADTS / MP3 frame sync (e.g. FF FB / FF F3 / FF F2)
            let layer = (bytes[1] >> 1) & 0x03
            if layer == 0 {
                return ("aac", "aac")
            }
            return ("mp3", "mp3")
        }
        return ("mp3", "mp3")
    }
}
