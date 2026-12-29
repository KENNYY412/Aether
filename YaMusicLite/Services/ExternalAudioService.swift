import Foundation

/// Multi-source external search & streaming for tracks removed from Yandex Music.
/// Queries SoundCloud (api-v2 + HLS/MP3) and YouTube (InnerTube WEB search + IOS player M4A) in parallel.
actor ExternalAudioService {
    static let shared = ExternalAudioService()

    enum SourceFilter: String, CaseIterable, Identifiable, Sendable {
        case all = "Все"
        case soundcloud = "SoundCloud"
        case youtube = "YouTube"

        var id: String { rawValue }
    }

    struct SearchBundle: Sendable {
        let soundcloud: [YMTrack]
        let youtube: [YMTrack]

        var all: [YMTrack] {
            // Interleave SoundCloud and YouTube so both appear immediately
            var merged: [YMTrack] = []
            let count = max(soundcloud.count, youtube.count)
            for i in 0..<count {
                if i < soundcloud.count { merged.append(soundcloud[i]) }
                if i < youtube.count { merged.append(youtube[i]) }
            }
            return merged
        }

        var isEmpty: Bool {
            soundcloud.isEmpty && youtube.isEmpty
        }
    }

    private struct SCTranscoding: Sendable {
        let url: String
        let protocolName: String
        let mimeType: String
    }

    private let session: URLSession
    private var cachedSCClientId: String?
    private let scClientIdKey = "ym_sc_public_client_id"
    private var scTranscodingsByTrackId: [String: [SCTranscoding]] = [:]

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        self.session = URLSession(configuration: config)
        self.cachedSCClientId = UserDefaults.standard.string(forKey: scClientIdKey)
    }

    // MARK: - Parallel Search

    func search(query: String) async -> SearchBundle {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return SearchBundle(soundcloud: [], youtube: []) }

        async let scTask = searchSoundCloud(query: trimmed)
        async let ytTask = searchYouTube(query: trimmed)
        let (sc, yt) = await (scTask, ytTask)
        return SearchBundle(soundcloud: sc, youtube: yt)
    }

    // MARK: - Stream Resolution

    func resolveStream(for track: YMTrack) async throws -> YMStreamInfo {
        if track.id.hasPrefix("sc:") {
            let rawId = String(track.id.dropFirst(3))
            return try await resolveSoundCloudStream(trackId: track.id, numericId: rawId)
        }
        if track.id.hasPrefix("yt:") {
            let videoId = String(track.id.dropFirst(3))
            return try await resolveYouTubeStream(trackId: track.id, videoId: videoId)
        }
        throw YMAPIError.invalidURL
    }

    // MARK: - SoundCloud Public API v2

    private func soundCloudClientId(forceRefresh: Bool = false) async -> String? {
        if !forceRefresh, let cid = cachedSCClientId, !cid.isEmpty {
            return cid
        }

        guard let homeURL = URL(string: "https://soundcloud.com") else { return nil }
        var req = URLRequest(url: homeURL)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        guard let (htmlData, _) = try? await session.data(for: req),
              let html = String(data: htmlData, encoding: .utf8) else {
            return cachedSCClientId
        }

        let scriptPattern = #"https://a-v2\.sndcdn\.com/assets/[0-9]+-[a-zA-Z0-9]+\.js"#
        guard let regex = try? NSRegularExpression(pattern: scriptPattern) else { return cachedSCClientId }
        let nsHTML = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
        let scriptURLs = matches.map { nsHTML.substring(with: $0.range) }.suffix(8).reversed()

        let cidPattern = #"client_id:"([a-zA-Z0-9]{20,40})""#
        guard let cidRegex = try? NSRegularExpression(pattern: cidPattern) else { return cachedSCClientId }

        for urlStr in scriptURLs {
            guard let url = URL(string: urlStr),
                  let (jsData, _) = try? await session.data(from: url),
                  let js = String(data: jsData, encoding: .utf8) else {
                continue
            }
            let nsJS = js as NSString
            if let match = cidRegex.firstMatch(in: js, range: NSRange(location: 0, length: nsJS.length)),
               match.numberOfRanges >= 2 {
                let found = nsJS.substring(with: match.range(at: 1))
                if !found.isEmpty {
                    cachedSCClientId = found
                    UserDefaults.standard.set(found, forKey: scClientIdKey)
                    return found
                }
            }
        }
        return cachedSCClientId
    }

    private func searchSoundCloud(query: String) async -> [YMTrack] {
        guard var cid = await soundCloudClientId() else { return [] }
        let encoded = YMURLHelper.encodeQueryComponent(query)

        func runSearch(clientId: String) async -> (Int, Data?) {
            guard let url = URL(string: "https://api-v2.soundcloud.com/search/tracks?q=\(encoded)&client_id=\(clientId)&limit=15") else {
                return (0, nil)
            }
            var req = URLRequest(url: url)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            guard let (data, resp) = try? await session.data(for: req),
                  let http = resp as? HTTPURLResponse else {
                return (0, nil)
            }
            return (http.statusCode, data)
        }

        var (status, data) = await runSearch(clientId: cid)
        if status == 401 || status == 403 {
            if let fresh = await soundCloudClientId(forceRefresh: true) {
                cid = fresh
                (status, data) = await runSearch(clientId: cid)
            }
        }

        guard (200..<300).contains(status), let data,
              let root = try? JSONDecoder().decode(JSONValue.self, from: data),
              let collection = root["collection"]?.arrayValue else {
            return []
        }

        var tracks: [YMTrack] = []
        for item in collection {
            guard let rawId = item["id"]?.stringValue, !rawId.isEmpty,
                  let title = item["title"]?.strictString, !title.isEmpty else {
                continue
            }
            let rawTranscodings = item["media"]?["transcodings"]?.arrayValue ?? []
            let transcodings: [SCTranscoding] = rawTranscodings.compactMap { node in
                guard let tURL = node["url"]?.strictString, !tURL.isEmpty else { return nil }
                let proto = node["format"]?["protocol"]?.strictString ?? ""
                let mime = node["format"]?["mime_type"]?.strictString ?? ""
                return SCTranscoding(url: tURL, protocolName: proto, mimeType: mime)
            }
            guard !transcodings.isEmpty else { continue }

            // Skip preview-only (30s) Snipped Go+ tracks when full duration is much longer
            let durationMs = item["duration"]?.intValue ?? 0
            let fullDurationMs = item["full_duration"]?.intValue ?? durationMs
            if fullDurationMs > 60_000 && durationMs > 0 && durationMs <= 32_000 {
                continue
            }

            let trackId = "sc:\(rawId)"
            scTranscodingsByTrackId[trackId] = transcodings

            let artistName = item["user"]?["username"]?.strictString ?? "SoundCloud"
            let rawArt = item["artwork_url"]?.strictString ?? item["user"]?["avatar_url"]?.strictString
            let artSmall = rawArt?.replacingOccurrences(of: "-large", with: "-t300x300")
            let artLarge = rawArt?.replacingOccurrences(of: "-large", with: "-t500x500")

            tracks.append(YMTrack(
                id: trackId,
                title: title,
                artists: [YMArtist(id: "", name: artistName, coverURL: nil)],
                albumId: nil,
                albumTitle: "SoundCloud",
                coverURL: artSmall,
                coverURLLarge: artLarge ?? artSmall,
                durationMs: durationMs > 0 ? durationMs : fullDurationMs,
                available: true
            ))
        }
        return tracks
    }

    private func resolveSoundCloudStream(trackId: String, numericId: String) async throws -> YMStreamInfo {
        guard var cid = await soundCloudClientId() else {
            throw YMAPIError.network("SoundCloud недоступен (не получен client_id)")
        }

        var transcodings = scTranscodingsByTrackId[trackId] ?? []
        if transcodings.isEmpty {
            // Re-fetch track info by numeric ID if session was restored across launches
            if let fetched = await fetchSoundCloudTranscodings(numericId: numericId, clientId: cid) {
                transcodings = fetched
                scTranscodingsByTrackId[trackId] = fetched
            }
        }

        guard !transcodings.isEmpty else {
            throw YMAPIError.emptyResult("Не найден аудиопоток SoundCloud для этого трека")
        }

        // Prefer AAC HLS (160k native AVPlayer HLS), then progressive MP3, then MPEG HLS
        let ordered = transcodings.sorted { a, b in
            scoreSCTranscoding(a) > scoreSCTranscoding(b)
        }

        for candidate in ordered {
            let sep = candidate.url.contains("?") ? "&" : "?"
            guard let resolveURL = URL(string: "\(candidate.url)\(sep)client_id=\(cid)") else { continue }
            var (data, resp) = (Data(), URLResponse())
            do {
                (data, resp) = try await session.data(from: resolveURL)
            } catch {
                continue
            }
            if let http = resp as? HTTPURLResponse, (http.statusCode == 401 || http.statusCode == 403),
               let fresh = await soundCloudClientId(forceRefresh: true),
               let retryURL = URL(string: "\(candidate.url)\(sep)client_id=\(fresh)") {
                cid = fresh
                if let pair = try? await session.data(from: retryURL) {
                    data = pair.0
                    resp = pair.1
                }
            }
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let json = try? JSONDecoder().decode(JSONValue.self, from: data),
                  let streamURLStr = json["url"]?.strictString,
                  let streamURL = URL(string: streamURLStr) else {
                continue
            }

            let codec = candidate.mimeType.contains("mp4") ? "aac" : "mp3"
            let bitrate: Int64 = candidate.mimeType.contains("mp4") ? 160 : 128
            return YMStreamInfo(
                trackId: trackId,
                url: streamURL,
                codec: codec,
                bitrate: bitrate,
                source: "SoundCloud",
                isCensorReplaced: false
            )
        }

        throw YMAPIError.network("Не удалось получить ссылку на поток SoundCloud")
    }

    private func fetchSoundCloudTranscodings(numericId: String, clientId: String) async -> [SCTranscoding]? {
        guard let url = URL(string: "https://api-v2.soundcloud.com/tracks/\(numericId)?client_id=\(clientId)"),
              let (data, resp) = try? await session.data(from: url),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let item = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return nil
        }
        return (item["media"]?["transcodings"]?.arrayValue ?? []).compactMap { node in
            guard let tURL = node["url"]?.strictString, !tURL.isEmpty else { return nil }
            return SCTranscoding(
                url: tURL,
                protocolName: node["format"]?["protocol"]?.strictString ?? "",
                mimeType: node["format"]?["mime_type"]?.strictString ?? ""
            )
        }
    }

    private func scoreSCTranscoding(_ t: SCTranscoding) -> Int {
        if t.protocolName == "hls" && t.mimeType.contains("mp4") { return 100 }
        if t.protocolName == "progressive" && t.mimeType.contains("mpeg") { return 90 }
        if t.protocolName == "hls" && t.mimeType.contains("mpeg") { return 80 }
        if t.protocolName == "progressive" { return 70 }
        return 10
    }

    // MARK: - YouTube InnerTube (WEB search + IOS player M4A)

    private func searchYouTube(query: String) async -> [YMTrack] {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false") else { return [] }
        let payload: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB",
                    "clientVersion": "2.20250101.00.00",
                    "hl": "ru",
                    "gl": "RU"
                ]
            ],
            "query": query
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return [] }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return []
        }

        var results: [YMTrack] = []
        var seen: Set<String> = []
        Self.collectYouTubeVideos(from: root, into: &results, seen: &seen, limit: 15)
        return results
    }

    private static func collectYouTubeVideos(
        from node: JSONValue,
        into out: inout [YMTrack],
        seen: inout Set<String>,
        limit: Int
    ) {
        guard out.count < limit else { return }
        switch node {
        case .object(let dict):
            if let video = dict["videoRenderer"] {
                if let parsed = parseYouTubeVideoRenderer(video), seen.insert(parsed.id).inserted {
                    out.append(parsed)
                }
                return
            }
            for value in dict.values {
                collectYouTubeVideos(from: value, into: &out, seen: &seen, limit: limit)
                if out.count >= limit { return }
            }
        case .array(let arr):
            for value in arr {
                collectYouTubeVideos(from: value, into: &out, seen: &seen, limit: limit)
                if out.count >= limit { return }
            }
        default:
            break
        }
    }

    private static func parseYouTubeVideoRenderer(_ node: JSONValue) -> YMTrack? {
        guard let videoId = node["videoId"]?.strictString, !videoId.isEmpty else { return nil }
        let title = node["title"]?["runs"]?.arrayValue?.compactMap { $0["text"]?.strictString }.joined()
            ?? node["title"]?["simpleText"]?.strictString
            ?? ""
        guard !title.isEmpty else { return nil }

        let channel = node["ownerText"]?["runs"]?.arrayValue?.first?["text"]?.strictString
            ?? node["shortBylineText"]?["runs"]?.arrayValue?.first?["text"]?.strictString
            ?? "YouTube"

        let lengthStr = node["lengthText"]?["simpleText"]?.strictString ?? ""
        let durationMs = parseDurationStringToMs(lengthStr)
        // Skip livestreams (no duration) and >20 min non-music videos
        guard let durationMs, durationMs > 15_000, durationMs <= 20 * 60 * 1000 else {
            return nil
        }

        let thumbSmall = "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"
        let thumbLarge = "https://i.ytimg.com/vi/\(videoId)/maxresdefault.jpg"

        return YMTrack(
            id: "yt:\(videoId)",
            title: title,
            artists: [YMArtist(id: "", name: channel, coverURL: nil)],
            albumId: nil,
            albumTitle: "YouTube",
            coverURL: thumbSmall,
            coverURLLarge: thumbLarge,
            durationMs: durationMs,
            available: true
        )
    }

    private static func parseDurationStringToMs(_ text: String) -> Int64? {
        let parts = text.split(separator: ":").compactMap { Int64($0) }
        guard !parts.isEmpty else { return nil }
        var totalSec: Int64 = 0
        for p in parts {
            totalSec = totalSec * 60 + p
        }
        return totalSec > 0 ? totalSec * 1000 : nil
    }

    private func resolveYouTubeStream(trackId: String, videoId: String) async throws -> YMStreamInfo {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else {
            throw YMAPIError.invalidURL
        }
        let payload: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "IOS",
                    "clientVersion": "20.10.4",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "osName": "iPhone",
                    "osVersion": "18.3.0.22D63",
                    "hl": "ru",
                    "gl": "RU"
                ]
            ],
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            throw YMAPIError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            throw YMAPIError.network("YouTube не ответил")
        }

        if let hlsStr = root["streamingData"]?["hlsManifestUrl"]?.strictString,
           let hlsURL = URL(string: hlsStr) {
            return YMStreamInfo(
                trackId: trackId,
                url: hlsURL,
                codec: "aac",
                bitrate: 128,
                source: "YouTube",
                isCensorReplaced: false
            )
        }

        let adaptive = root["streamingData"]?["adaptiveFormats"]?.arrayValue ?? []
        var bestAudio: (url: URL, bitrate: Int64)?
        for item in adaptive {
            let mime = item["mimeType"]?.strictString ?? ""
            guard mime.contains("audio/mp4"),
                  let rawURL = item["url"]?.strictString,
                  let parsedURL = URL(string: rawURL) else {
                continue
            }
            let br = item["bitrate"]?.intValue ?? 0
            if bestAudio == nil || br > (bestAudio?.bitrate ?? 0) {
                bestAudio = (parsedURL, br)
            }
        }

        if let bestAudio {
            return YMStreamInfo(
                trackId: trackId,
                url: bestAudio.url,
                codec: "aac",
                bitrate: bestAudio.bitrate / 1000,
                source: "YouTube",
                isCensorReplaced: false
            )
        }

        throw YMAPIError.emptyResult("Не удалось получить аудиопоток YouTube (возможно, нужен VPN)")
    }
}
