import Foundation

/// Port of mashiro's FckCensorData replacement map (desktop/src/lib/censor.ts).
actor CensorBypassService {
    static let shared = CensorBypassService()

    private static let listURLs = [
        "https://raw.githubusercontent.com/Hazzz895/FckCensorData/refs/heads/main/list.json",
        "https://raw.githubusercontent.com/Hazzz895/FckCensorData/main/list.json"
    ]
    private static let cacheTTL: TimeInterval = 60 * 60 * 24

    private struct DiskPayload: Codable {
        let savedAt: TimeInterval
        let map: [String: String]
    }

    private var trackMap: [String: String] = [:]
    private var loaded = false
    private let cacheFileURL: URL
    private let preferOriginalKey = "ym_censor_prefer_original_ids"

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheFileURL = caches.appendingPathComponent("fck_censor_map.json")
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

    func ensureLoaded() async {
        if loaded { return }

        if let data = try? Data(contentsOf: cacheFileURL),
           let payload = try? JSONDecoder().decode(DiskPayload.self, from: data),
           Date().timeIntervalSince1970 - payload.savedAt < Self.cacheTTL {
            trackMap = payload.map
            loaded = true
            return
        }

        for urlString in Self.listURLs {
            guard let url = URL(string: urlString) else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 12
            req.setValue("YaMusicLite/1.0", forHTTPHeaderField: "User-Agent")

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
                let payload = DiskPayload(savedAt: Date().timeIntervalSince1970, map: parsed)
                if let encoded = try? JSONEncoder().encode(payload) {
                    try? encoded.write(to: cacheFileURL, options: .atomic)
                }
                return
            }
        }

        loaded = true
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
        try? FileManager.default.removeItem(at: cacheFileURL)
    }
}
