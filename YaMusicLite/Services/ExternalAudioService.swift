import Foundation

/// Multi-source external search & streaming for tracks removed from Yandex Music.
/// Queries SoundCloud (api-v2 + HLS/MP3) and YouTube (YouTube Music / music-filtered YouTube + IOS M4A player) in parallel.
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
        let soundcloudPlaylists: [YMExternalPlaylist]
        let youtubePlaylists: [YMExternalPlaylist]

        init(
            soundcloud: [YMTrack],
            youtube: [YMTrack],
            soundcloudPlaylists: [YMExternalPlaylist] = [],
            youtubePlaylists: [YMExternalPlaylist] = []
        ) {
            self.soundcloud = soundcloud
            self.youtube = youtube
            self.soundcloudPlaylists = soundcloudPlaylists
            self.youtubePlaylists = youtubePlaylists
        }

        var all: [YMTrack] {
            var merged: [YMTrack] = []
            let count = max(soundcloud.count, youtube.count)
            for i in 0..<count {
                if i < soundcloud.count { merged.append(soundcloud[i]) }
                if i < youtube.count { merged.append(youtube[i]) }
            }
            return merged
        }

        var allPlaylists: [YMExternalPlaylist] {
            var merged: [YMExternalPlaylist] = []
            let count = max(soundcloudPlaylists.count, youtubePlaylists.count)
            for i in 0..<count {
                if i < soundcloudPlaylists.count { merged.append(soundcloudPlaylists[i]) }
                if i < youtubePlaylists.count { merged.append(youtubePlaylists[i]) }
            }
            return merged
        }

        var isEmpty: Bool {
            soundcloud.isEmpty && youtube.isEmpty && soundcloudPlaylists.isEmpty && youtubePlaylists.isEmpty
        }
    }

    private struct SCTranscoding: Sendable {
        let url: String
        let protocolName: String
        let mimeType: String
    }

    private static let desktopUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
    private static let fallbackSCClientId = "wWpjnJprPZHR7iMxKjkXiVEcOEGPrC6t"

    private let session: URLSession
    private var cachedSCClientId: String?
    private let scClientIdKey = "ym_sc_public_client_id"
    private var scTranscodingsByTrackId: [String: [SCTranscoding]] = [:]
    private var streamCache: [String: (info: YMStreamInfo, expiresAt: Date)] = [:]

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        self.session = URLSession(configuration: config)
        self.cachedSCClientId = UserDefaults.standard.string(forKey: scClientIdKey) ?? Self.fallbackSCClientId
    }

    // MARK: - Parallel Search

    func search(query: String) async -> SearchBundle {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return SearchBundle(soundcloud: [], youtube: []) }

        async let scTask = searchSoundCloud(query: trimmed, limit: 25)
        async let ytTask = searchYouTube(query: trimmed)
        async let scPlaylistsTask = searchSoundCloudPlaylists(query: trimmed)
        async let ytPlaylistsTask = searchYouTubePlaylists(query: trimmed)

        let (sc, yt, scPl, ytPl) = await (scTask, ytTask, scPlaylistsTask, ytPlaylistsTask)
        return SearchBundle(
            soundcloud: sc,
            youtube: yt,
            soundcloudPlaylists: scPl,
            youtubePlaylists: ytPl
        )
    }

    // MARK: - External Playlists (SoundCloud & YouTube)

    private func searchSoundCloudPlaylists(query: String) async -> [YMExternalPlaylist] {
        guard var cid = await soundCloudClientId() else { return [] }
        let encoded = YMURLHelper.encodeQueryComponent(query)

        func runSearch(clientId: String) async -> (Int, Data?) {
            guard let url = URL(string: "https://api-v2.soundcloud.com/search/playlists?q=\(encoded)&client_id=\(clientId)&limit=10") else {
                return (0, nil)
            }
            var req = URLRequest(url: url)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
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

        var playlists: [YMExternalPlaylist] = []
        for item in collection {
            guard let rawId = item["id"]?.stringValue, !rawId.isEmpty,
                  let title = item["title"]?.strictString, !title.isEmpty else {
                continue
            }
            let count = Int(item["track_count"]?.intValue ?? 0)
            guard count >= 2 else { continue }
            let author = item["user"]?["username"]?.strictString ?? "SoundCloud"
            let rawArt = item["artwork_url"]?.strictString
                ?? item["tracks"]?.arrayValue?.first?["artwork_url"]?.strictString
                ?? item["user"]?["avatar_url"]?.strictString
            let art = rawArt?.replacingOccurrences(of: "-large", with: "-t300x300")
            playlists.append(YMExternalPlaylist(
                id: "sc_pl:\(rawId)",
                title: title,
                author: author,
                trackCount: count,
                coverURL: art,
                source: "SoundCloud"
            ))
        }
        return playlists
    }

    private func searchYouTubePlaylists(query: String) async -> [YMExternalPlaylist] {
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
            "query": query,
            "params": "EgIQAw%3D%3D"
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return [] }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return []
        }

        var playlists: [YMExternalPlaylist] = []
        var seen: Set<String> = []
        Self.collectYouTubePlaylists(from: root, into: &playlists, seen: &seen, limit: 8)
        return playlists
    }

    private static func collectYouTubePlaylists(
        from node: JSONValue,
        into out: inout [YMExternalPlaylist],
        seen: inout Set<String>,
        limit: Int
    ) {
        guard out.count < limit else { return }
        switch node {
        case .object(let dict):
            if let pl = dict["playlistRenderer"] {
                if let parsed = parseYouTubePlaylistRenderer(pl), seen.insert(parsed.id).inserted {
                    out.append(parsed)
                }
                return
            }
            if let lockup = dict["lockupViewModel"] {
                if let parsed = parseYouTubeLockupPlaylist(lockup), seen.insert(parsed.id).inserted {
                    out.append(parsed)
                }
                return
            }
            for value in dict.values {
                collectYouTubePlaylists(from: value, into: &out, seen: &seen, limit: limit)
                if out.count >= limit { return }
            }
        case .array(let arr):
            for value in arr {
                collectYouTubePlaylists(from: value, into: &out, seen: &seen, limit: limit)
                if out.count >= limit { return }
            }
        default:
            break
        }
    }

    private static func parseYouTubePlaylistRenderer(_ node: JSONValue) -> YMExternalPlaylist? {
        guard let plId = node["playlistId"]?.strictString, !plId.isEmpty else { return nil }
        let title = node["title"]?["simpleText"]?.strictString
            ?? node["title"]?["runs"]?.arrayValue?.compactMap { $0["text"]?.strictString }.joined()
            ?? ""
        guard !title.isEmpty else { return nil }
        let countStr = node["videoCount"]?.strictString ?? ""
        let count = Int(countStr.filter(\.isNumber)) ?? 0
        guard count >= 2 else { return nil }
        let author = node["shortBylineText"]?["runs"]?.arrayValue?.first?["text"]?.strictString
            ?? node["longBylineText"]?["runs"]?.arrayValue?.first?["text"]?.strictString
            ?? "YouTube"
        let cover = node["thumbnails"]?.arrayValue?.first?["thumbnails"]?.arrayValue?.last?["url"]?.strictString
            ?? node["thumbnail"]?["thumbnails"]?.arrayValue?.last?["url"]?.strictString
        return YMExternalPlaylist(
            id: "yt_pl:\(plId)",
            title: title,
            author: author,
            trackCount: count,
            coverURL: cover,
            source: "YouTube"
        )
    }

    private static func parseYouTubeLockupPlaylist(_ node: JSONValue) -> YMExternalPlaylist? {
        guard node["contentType"]?.strictString == "LOCKUP_CONTENT_TYPE_PLAYLIST",
              let plId = node["contentId"]?.strictString, !plId.isEmpty else {
            return nil
        }
        let title = node["metadata"]?["lockupMetadataViewModel"]?["title"]?["content"]?.strictString ?? ""
        guard !title.isEmpty else { return nil }
        let metaRows = node["metadata"]?["lockupMetadataViewModel"]?["metadata"]?["contentMetadataViewModel"]?["metadataRows"]?.arrayValue ?? []
        let author = metaRows.first?["metadataParts"]?.arrayValue?.first?["text"]?["content"]?.strictString ?? "YouTube"
        let cover = node["contentImage"]?["collectionThumbnailViewModel"]?["primaryThumbnail"]?["thumbnailViewModel"]?["image"]?["sources"]?.arrayValue?.last?["url"]?.strictString
        var count = 0
        if let overlays = node["contentImage"]?["collectionThumbnailViewModel"]?["primaryThumbnail"]?["thumbnailViewModel"]?["overlays"]?.arrayValue {
            for ov in overlays {
                if let badgeText = ov["thumbnailOverlayBadgeViewModel"]?["thumbnailBadges"]?.arrayValue?.first?["thumbnailBadgeViewModel"]?["text"]?.strictString {
                    let digits = badgeText.filter(\.isNumber)
                    if let parsed = Int(digits), parsed > 0 {
                        count = parsed
                        break
                    }
                }
            }
        }
        return YMExternalPlaylist(
            id: "yt_pl:\(plId)",
            title: title,
            author: author,
            trackCount: max(count, 2),
            coverURL: cover,
            source: "YouTube"
        )
    }

    func fetchExternalPlaylistTracks(_ playlist: YMExternalPlaylist) async throws -> [YMTrack] {
        if playlist.id.hasPrefix("sc_pl:") {
            let rawId = String(playlist.id.dropFirst(6))
            return try await fetchSoundCloudPlaylistTracks(playlistId: rawId)
        }
        if playlist.id.hasPrefix("yt_pl:") {
            let rawId = String(playlist.id.dropFirst(6))
            return try await fetchYouTubePlaylistTracks(playlistId: rawId)
        }
        throw YMAPIError.invalidURL
    }

    private func fetchSoundCloudPlaylistTracks(playlistId: String) async throws -> [YMTrack] {
        guard var cid = await soundCloudClientId() else {
            throw YMAPIError.network("SoundCloud недоступен")
        }

        func fetchPlaylist(clientId: String) async -> (Int, Data?) {
            guard let url = URL(string: "https://api-v2.soundcloud.com/playlists/\(playlistId)?client_id=\(clientId)") else {
                return (0, nil)
            }
            var req = URLRequest(url: url)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await session.data(for: req),
                  let http = resp as? HTTPURLResponse else {
                return (0, nil)
            }
            return (http.statusCode, data)
        }

        var (status, data) = await fetchPlaylist(clientId: cid)
        if status == 401 || status == 403 {
            if let fresh = await soundCloudClientId(forceRefresh: true) {
                cid = fresh
                (status, data) = await fetchPlaylist(clientId: cid)
            }
        }
        guard (200..<300).contains(status), let data,
              let root = try? JSONDecoder().decode(JSONValue.self, from: data),
              let rawTracks = root["tracks"]?.arrayValue else {
            throw YMAPIError.network("Не удалось загрузить плейлист SoundCloud")
        }

        var fullById: [String: YMTrack] = [:]
        var orderedIds: [String] = []
        var missingStubIds: [String] = []

        for item in rawTracks {
            guard let rawId = item["id"]?.stringValue, !rawId.isEmpty else { continue }
            orderedIds.append(rawId)
            if let parsed = parseSoundCloudTrackNode(item) {
                fullById[rawId] = parsed
            } else {
                missingStubIds.append(rawId)
            }
        }

        // Hydrate stub track IDs in batches of 40 via /tracks?ids=...
        var offset = 0
        while offset < missingStubIds.count {
            let slice = Array(missingStubIds[offset..<min(offset + 40, missingStubIds.count)])
            offset += 40
            let idsParam = slice.joined(separator: ",")
            guard let batchURL = URL(string: "https://api-v2.soundcloud.com/tracks?ids=\(idsParam)&client_id=\(cid)") else {
                continue
            }
            var bReq = URLRequest(url: batchURL)
            bReq.setValue("application/json", forHTTPHeaderField: "Accept")
            bReq.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
            if let (bData, bResp) = try? await session.data(for: bReq),
               let bHttp = bResp as? HTTPURLResponse, (200..<300).contains(bHttp.statusCode),
               let arr = try? JSONDecoder().decode(JSONValue.self, from: bData).arrayValue {
                for item in arr {
                    if let rawId = item["id"]?.stringValue, let parsed = parseSoundCloudTrackNode(item) {
                        fullById[rawId] = parsed
                    }
                }
            }
        }

        return orderedIds.compactMap { fullById[$0] }
    }

    private func parseSoundCloudTrackNode(_ item: JSONValue) -> YMTrack? {
        guard let rawId = item["id"]?.stringValue, !rawId.isEmpty,
              let title = item["title"]?.strictString, !title.isEmpty else {
            return nil
        }
        let rawTranscodings = item["media"]?["transcodings"]?.arrayValue ?? []
        let transcodings: [SCTranscoding] = rawTranscodings.compactMap { node in
            guard let tURL = node["url"]?.strictString, !tURL.isEmpty else { return nil }
            return SCTranscoding(
                url: tURL,
                protocolName: node["format"]?["protocol"]?.strictString ?? "",
                mimeType: node["format"]?["mime_type"]?.strictString ?? ""
            )
        }
        guard !transcodings.isEmpty else { return nil }

        let durationMs = item["duration"]?.intValue ?? 0
        let fullDurationMs = item["full_duration"]?.intValue ?? durationMs
        if fullDurationMs > 60_000 && durationMs > 0 && durationMs <= 32_000 {
            return nil
        }
        let effectiveDur = durationMs > 0 ? durationMs : fullDurationMs
        guard effectiveDur >= 20_000 else { return nil }

        let trackId = "sc:\(rawId)"
        scTranscodingsByTrackId[trackId] = transcodings

        let rawArtist = item["user"]?["username"]?.strictString ?? "SoundCloud"
        let cleaned = Self.normalizeExternalMetadata(rawTitle: title, rawArtist: rawArtist)
        let rawArt = item["artwork_url"]?.strictString ?? item["user"]?["avatar_url"]?.strictString
        let artSmall = rawArt?.replacingOccurrences(of: "-large", with: "-t300x300")
        let artLarge = rawArt?.replacingOccurrences(of: "-large", with: "-t500x500")

        return YMTrack(
            id: trackId,
            title: cleaned.title,
            artists: [YMArtist(id: "ext_sc:\(cleaned.artist.lowercased())", name: cleaned.artist, coverURL: nil)],
            albumId: nil,
            albumTitle: "SoundCloud",
            coverURL: artSmall,
            coverURLLarge: artLarge ?? artSmall,
            durationMs: effectiveDur,
            available: true
        )
    }

    private func fetchYouTubePlaylistTracks(playlistId: String) async throws -> [YMTrack] {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/browse?prettyPrint=false") else {
            throw YMAPIError.invalidURL
        }
        let browseId = playlistId.hasPrefix("VL") ? playlistId : "VL\(playlistId)"
        let payload: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB",
                    "clientVersion": "2.20250101.00.00",
                    "hl": "ru",
                    "gl": "RU"
                ]
            ],
            "browseId": browseId
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            throw YMAPIError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            throw YMAPIError.network("Не удалось загрузить плейлист YouTube")
        }

        var tracks: [YMTrack] = []
        var seen: Set<String> = []
        Self.collectYouTubePlaylistVideos(from: root, into: &tracks, seen: &seen, limit: 100)
        return tracks
    }

    private static func collectYouTubePlaylistVideos(
        from node: JSONValue,
        into out: inout [YMTrack],
        seen: inout Set<String>,
        limit: Int
    ) {
        guard out.count < limit else { return }
        switch node {
        case .object(let dict):
            if let item = dict["playlistVideoRenderer"] {
                if let parsed = parseYouTubePlaylistVideo(item), seen.insert(parsed.id).inserted {
                    out.append(parsed)
                }
                return
            }
            for value in dict.values {
                collectYouTubePlaylistVideos(from: value, into: &out, seen: &seen, limit: limit)
                if out.count >= limit { return }
            }
        case .array(let arr):
            for value in arr {
                collectYouTubePlaylistVideos(from: value, into: &out, seen: &seen, limit: limit)
                if out.count >= limit { return }
            }
        default:
            break
        }
    }

    private static func parseYouTubePlaylistVideo(_ node: JSONValue) -> YMTrack? {
        guard let videoId = node["videoId"]?.strictString, !videoId.isEmpty else { return nil }
        let rawTitle = node["title"]?["runs"]?.arrayValue?.compactMap { $0["text"]?.strictString }.joined()
            ?? node["title"]?["simpleText"]?.strictString
            ?? ""
        guard !rawTitle.isEmpty,
              !rawTitle.lowercased().contains("[deleted video]"),
              !rawTitle.lowercased().contains("[private video]") else {
            return nil
        }
        let rawChannel = node["shortBylineText"]?["runs"]?.arrayValue?.first?["text"]?.strictString ?? "YouTube"
        let lengthSecStr = node["lengthSeconds"]?.strictString
        let durationMs: Int64? = {
            if let s = lengthSecStr, let sec = Int64(s), sec > 0 { return sec * 1000 }
            let text = node["lengthText"]?["simpleText"]?.strictString ?? ""
            return parseDurationStringToMs(text)
        }()

        let cleaned = normalizeExternalMetadata(rawTitle: rawTitle, rawArtist: rawChannel)
        let thumbSmall = "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"
        let thumbLarge = "https://i.ytimg.com/vi/\(videoId)/maxresdefault.jpg"

        return YMTrack(
            id: "yt:\(videoId)",
            title: cleaned.title,
            artists: [YMArtist(id: "ext_yt:\(cleaned.artist.lowercased())", name: cleaned.artist, coverURL: nil)],
            albumId: nil,
            albumTitle: "YouTube",
            coverURL: thumbSmall,
            coverURLLarge: thumbLarge,
            durationMs: durationMs,
            available: true
        )
    }

    /// Strict artist-scoped search across SoundCloud (profile + track search) and YouTube.
    /// Filters out unrelated tracks that only contain the artist's name inside the song title
    /// (e.g. "Can't Feel My Face" by The Weeknd when opening artist "FACE").
    func searchArtistTracks(artistName: String) async -> [YMTrack] {
        let trimmed = artistName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        async let scProfileTask = fetchSoundCloudArtistProfileTracks(artistName: trimmed)
        async let scSearchTask = searchSoundCloud(query: trimmed, limit: 35)
        async let ytSearchTask = searchYouTube(query: trimmed)

        let (scProfile, scSearch, ytSearch) = await (scProfileTask, scSearchTask, ytSearchTask)

        let filteredSCProfile = scProfile.filter { Self.matchesExternalArtist(track: $0, targetArtist: trimmed) }
        let filteredSCSearch = scSearch.filter { Self.matchesExternalArtist(track: $0, targetArtist: trimmed) }
        let filteredYT = ytSearch.filter { Self.matchesExternalArtist(track: $0, targetArtist: trimmed) }

        // Prefer SoundCloud profile tracks first, then matched SoundCloud uploads, then matched YouTube tracks.
        let combined = filteredSCProfile + filteredSCSearch + filteredYT
        return Self.dedupeArtistTracks(combined)
    }

    // MARK: - Stream Resolution

    func invalidateCache(for trackId: String) {
        streamCache.removeValue(forKey: trackId)
    }

    func resolveStream(for track: YMTrack) async throws -> YMStreamInfo {
        if let cached = streamCache[track.id], cached.expiresAt > Date() {
            return cached.info
        }
        let resolved: YMStreamInfo
        if track.id.hasPrefix("sc:") {
            let rawId = String(track.id.dropFirst(3))
            resolved = try await resolveSoundCloudStream(trackId: track.id, numericId: rawId, preferProgressive: false)
        } else if track.id.hasPrefix("yt:") {
            let videoId = String(track.id.dropFirst(3))
            resolved = try await resolveYouTubeStream(trackId: track.id, videoId: videoId, preferDirectAudio: false)
        } else {
            throw YMAPIError.invalidURL
        }
        streamCache[track.id] = (resolved, Date().addingTimeInterval(240))
        return resolved
    }

    /// Downloads an external SoundCloud or YouTube track completely to raw audio bytes (MP3 or M4A),
    /// supporting direct progressive streams as well as SoundCloud/YouTube HLS (.m3u8) segment assembly.
    func downloadExternalAudio(for track: YMTrack) async throws -> (data: Data, codec: String, ext: String) {
        if track.id.hasPrefix("sc:") {
            let rawId = String(track.id.dropFirst(3))
            return try await downloadSoundCloudAudio(trackId: track.id, numericId: rawId)
        }
        if track.id.hasPrefix("yt:") {
            let videoId = String(track.id.dropFirst(3))
            return try await downloadYouTubeAudio(videoId: videoId)
        }
        throw YMAPIError.invalidURL
    }

    private func downloadSoundCloudAudio(trackId: String, numericId: String) async throws -> (data: Data, codec: String, ext: String) {
        guard var cid = await soundCloudClientId() else {
            throw YMAPIError.network("SoundCloud недоступен")
        }

        var transcodings = scTranscodingsByTrackId[trackId] ?? []
        if transcodings.isEmpty {
            if let fetched = await fetchSoundCloudTranscodings(numericId: numericId, clientId: cid) {
                transcodings = fetched
                scTranscodingsByTrackId[trackId] = fetched
            }
        }
        guard !transcodings.isEmpty else {
            throw YMAPIError.emptyResult("Не найден аудиопоток SoundCloud для скачивания")
        }

        // Download priority:
        // 1. Progressive MP3/M4A (single direct file)
        // 2. HLS audio/mpeg (raw MP3 segments concatenate byte-for-byte into a 100% valid .mp3!)
        // 3. HLS audio/mp4 (fMP4 init + .m4s segments concatenate into a playable .m4a!)
        let ordered = transcodings.sorted { a, b in
            func rank(_ t: SCTranscoding) -> Int {
                if t.protocolName == "progressive" && t.mimeType.contains("mpeg") { return 100 }
                if t.protocolName == "progressive" { return 95 }
                if t.protocolName == "hls" && t.mimeType.contains("mpeg") { return 85 }
                if t.protocolName == "hls" && t.mimeType.contains("mp4") { return 75 }
                return 10
            }
            return rank(a) > rank(b)
        }

        var lastError: Error = YMAPIError.network("Не удалось скачать трек SoundCloud")
        for candidate in ordered {
            let sep = candidate.url.contains("?") ? "&" : "?"
            guard let resolveURL = URL(string: "\(candidate.url)\(sep)client_id=\(cid)") else { continue }
            var req = URLRequest(url: resolveURL)
            req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")

            guard var (data, resp) = try? await session.data(for: req) else { continue }
            if let http = resp as? HTTPURLResponse, (http.statusCode == 401 || http.statusCode == 403),
               let fresh = await soundCloudClientId(forceRefresh: true),
               let retryURL = URL(string: "\(candidate.url)\(sep)client_id=\(fresh)") {
                cid = fresh
                var retryReq = URLRequest(url: retryURL)
                retryReq.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
                if let pair = try? await session.data(for: retryReq) {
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

            let isMP4 = candidate.mimeType.contains("mp4")
            let codec = isMP4 ? "aac" : "mp3"
            let ext = isMP4 ? "m4a" : "mp3"

            do {
                if candidate.protocolName == "progressive" && !streamURLStr.contains(".m3u8") {
                    let bytes = try await fetchBinary(url: streamURL, userAgent: Self.desktopUA)
                    return (bytes, codec, ext)
                } else {
                    let assembled = try await downloadHLSPlaylistAudio(playlistURL: streamURL, userAgent: Self.desktopUA)
                    return (assembled.data, assembled.codec ?? codec, assembled.ext ?? ext)
                }
            } catch {
                lastError = error
                continue
            }
        }
        throw lastError
    }

    private func downloadYouTubeAudio(videoId: String) async throws -> (data: Data, codec: String, ext: String) {
        let iosUA = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_0 like Mac OS X)"
        let vrUA = "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"

        // 1. IOS client first (YouTube blocks ANDROID adaptive URLs with 403, while IOS HLS produces pure ADTS .aac!)
        var iosDirectAudioFallback: URL?
        var iosMuxedFallback: URL?
        for gl in ["RU", "US"] {
            if let ios = await fetchYouTubePlayerFormats(
                videoId: videoId,
                clientName: "IOS",
                clientVersion: "20.10.4",
                gl: gl,
                extraClientFields: [
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "osName": "iPhone",
                    "osVersion": "18.3.0.22D63"
                ],
                userAgent: iosUA
            ) {
                if let hlsURL = ios.hlsURL,
                   let assembled = try? await downloadHLSPlaylistAudio(playlistURL: hlsURL, userAgent: iosUA) {
                    return (assembled.data, assembled.codec ?? "aac", assembled.ext ?? "aac")
                }
                if iosMuxedFallback == nil { iosMuxedFallback = ios.muxedMP4URL }
                if iosDirectAudioFallback == nil { iosDirectAudioFallback = ios.directAudioURL }
            }
        }

        // 2. IOS standard muxed MP4 (ftypmp42) -> guaranteed playable offline on iOS AVPlayer
        if let muxedURL = iosMuxedFallback,
           let bytes = try? await fetchBinary(url: muxedURL, userAgent: iosUA) {
            return (bytes, "aac", "m4a")
        }

        // 3. ANDROID_VR client (no poToken required; often provides standard muxed MP4 or clean audio)
        if let vr = await fetchYouTubePlayerFormats(
            videoId: videoId,
            clientName: "ANDROID_VR",
            clientVersion: "1.60.19",
            gl: "US",
            extraClientFields: [
                "deviceMake": "Oculus",
                "deviceModel": "Quest 3",
                "osName": "Android",
                "osVersion": "12L",
                "androidSdkVersion": 32
            ],
            userAgent: vrUA
        ) {
            if let muxedURL = vr.muxedMP4URL,
               let bytes = try? await fetchBinary(url: muxedURL, userAgent: vrUA) {
                return (bytes, "aac", "m4a")
            }
            if let audioURL = vr.directAudioURL,
               let bytes = try? await fetchBinary(url: audioURL, userAgent: vrUA) {
                return (bytes, "aac", "m4a")
            }
        }

        // 4. Last resort: IOS adaptive audio/mp4
        if let audioURL = iosDirectAudioFallback,
           let bytes = try? await fetchBinary(url: audioURL, userAgent: iosUA) {
            return (bytes, "aac", "m4a")
        }

        throw YMAPIError.network("Не удалось скачать аудиопоток YouTube (попробуй включить VPN)")
    }

    private func fetchYouTubePlayerFormats(
        videoId: String,
        clientName: String,
        clientVersion: String,
        gl: String = "RU",
        extraClientFields: [String: Any],
        userAgent: String
    ) async -> (directAudioURL: URL?, muxedMP4URL: URL?, hlsURL: URL?)? {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else { return nil }
        var clientDict: [String: Any] = [
            "clientName": clientName,
            "clientVersion": clientVersion,
            "hl": "ru",
            "gl": gl
        ]
        for (k, v) in extraClientFields {
            clientDict[k] = v
        }
        let payload: [String: Any] = [
            "context": ["client": clientDict],
            "videoId": videoId,
            "contentCheckOk": true,
            "racyCheckOk": true
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return nil }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return nil
        }

        let adaptive = root["streamingData"]?["adaptiveFormats"]?.arrayValue ?? []
        var bestDefaultAudio: (url: URL, bitrate: Int64)?
        var bestAnyAudio: (url: URL, bitrate: Int64)?
        for item in adaptive {
            let mime = item["mimeType"]?.strictString ?? ""
            guard mime.contains("audio/mp4"),
                  let rawURL = item["url"]?.strictString,
                  !rawURL.contains(".m3u8"),
                  let parsedURL = URL(string: rawURL) else {
                continue
            }
            let br = item["bitrate"]?.intValue ?? 0
            let isDefault = item["audioTrack"]?["audioIsDefault"]?.boolValue ?? true
            if isDefault {
                if bestDefaultAudio == nil || br > (bestDefaultAudio?.bitrate ?? 0) {
                    bestDefaultAudio = (parsedURL, br)
                }
            }
            if bestAnyAudio == nil || br > (bestAnyAudio?.bitrate ?? 0) {
                bestAnyAudio = (parsedURL, br)
            }
        }
        let bestAudio = bestDefaultAudio ?? bestAnyAudio

        // Standard progressive muxed MP4 (e.g. itag=18, ftypmp42) - natively supported by iOS AVPlayer
        let muxedFormats = root["streamingData"]?["formats"]?.arrayValue ?? []
        var muxedURL: URL?
        for item in muxedFormats {
            let mime = item["mimeType"]?.strictString ?? ""
            guard mime.contains("mp4"),
                  let rawURL = item["url"]?.strictString,
                  !rawURL.contains(".m3u8"),
                  let parsedURL = URL(string: rawURL) else {
                continue
            }
            muxedURL = parsedURL
            break
        }

        let hlsURL = (root["streamingData"]?["hlsManifestUrl"]?.strictString).flatMap(URL.init(string:))
        return (bestAudio?.url, muxedURL, hlsURL)
    }

    /// Extracts the highest-quality audio-only media playlist (.m3u8) from a YouTube master HLS manifest
    /// so iOS AVPlayer streams pure ADTS AAC audio without downloading any video tracks.
    private func extractBestAudioHLSURL(from masterURL: URL, userAgent: String) async -> URL? {
        var req = URLRequest(url: masterURL)
        req.timeoutInterval = 12
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard lines.contains(where: { $0.hasPrefix("#EXTM3U") }) else { return nil }

        let audioRenditions = lines.filter { $0.hasPrefix("#EXT-X-MEDIA:") && $0.contains("TYPE=AUDIO") }
        guard !audioRenditions.isEmpty else { return masterURL }

        // YouTube lists lower bitrate (48kbps) first and higher bitrate (128kbps AAC-LC) last
        let defaultRenditions = audioRenditions.filter { $0.contains("DEFAULT=YES") }
        let nonDefaultRenditions = audioRenditions.filter { !$0.contains("DEFAULT=YES") }
        let ordered = Array(defaultRenditions.reversed()) + Array(nonDefaultRenditions.reversed())
        for line in ordered {
            if let uri = Self.extractQuotedAttribute(named: "URI", from: line),
               let childURL = URL(string: uri, relativeTo: masterURL)?.absoluteURL {
                return childURL
            }
        }
        return masterURL
    }

    private func fetchBinary(url: URL, userAgent: String) async throws -> Data {
        var req = URLRequest(url: url)
        req.timeoutInterval = 45
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode), data.count > 4096 else {
            throw YMAPIError.network("Не удалось загрузить аудиофайл")
        }
        return data
    }

    /// Parses an HLS (.m3u8) audio playlist (master or media), fetches init map + all media segments concurrently in batches,
    /// and concatenates them into a single offline-playable MP3 or fMP4 M4A file.
    private func downloadHLSPlaylistAudio(
        playlistURL: URL,
        userAgent: String,
        depth: Int = 0
    ) async throws -> (data: Data, codec: String?, ext: String?) {
        guard depth <= 3 else {
            throw YMAPIError.network("Слишком глубокая вложенность HLS-плейлиста")
        }

        var req = URLRequest(url: playlistURL)
        req.timeoutInterval = 20
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (m3uData, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let text = String(data: m3uData, encoding: .utf8) else {
            throw YMAPIError.network("Не удалось прочитать HLS-плейлист")
        }

        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }

        guard lines.contains(where: { $0.hasPrefix("#EXTM3U") }) else {
            throw YMAPIError.network("Некорректный HLS-плейлист")
        }

        // Reject encrypted HLS streams (SoundCloud public tracks are unencrypted)
        if lines.contains(where: { $0.hasPrefix("#EXT-X-KEY:") && !$0.contains("METHOD=NONE") }) {
            throw YMAPIError.network("Зашифрованный поток не поддерживается для офлайн-загрузки")
        }

        // If this is a master playlist, prefer highest-bitrate DEFAULT=YES AUDIO rendition (listed last by YouTube)
        let audioRenditions = lines.filter { $0.hasPrefix("#EXT-X-MEDIA:") && $0.contains("TYPE=AUDIO") }
        if !audioRenditions.isEmpty {
            let defaultRenditions = audioRenditions.filter { $0.contains("DEFAULT=YES") }
            let nonDefaultRenditions = audioRenditions.filter { !$0.contains("DEFAULT=YES") }
            let orderedRenditions = Array(defaultRenditions.reversed()) + Array(nonDefaultRenditions.reversed())
            var lastRenditionError: Error?
            for line in orderedRenditions {
                if let uri = Self.extractQuotedAttribute(named: "URI", from: line),
                   let childURL = URL(string: uri, relativeTo: playlistURL)?.absoluteURL {
                    do {
                        return try await downloadHLSPlaylistAudio(playlistURL: childURL, userAgent: userAgent, depth: depth + 1)
                    } catch {
                        lastRenditionError = error
                        continue
                    }
                }
            }
            if let lastRenditionError {
                throw lastRenditionError
            }
        }

        if lines.contains(where: { $0.hasPrefix("#EXT-X-STREAM-INF:") }) {
            for i in 0..<lines.count where lines[i].hasPrefix("#EXT-X-STREAM-INF:") {
                if i + 1 < lines.count {
                    let next = lines[i + 1]
                    if !next.isEmpty && !next.hasPrefix("#"),
                       let childURL = URL(string: next, relativeTo: playlistURL)?.absoluteURL {
                        return try await downloadHLSPlaylistAudio(playlistURL: childURL, userAgent: userAgent, depth: depth + 1)
                    }
                }
            }
        }

        // Extract optional fMP4 init segment (#EXT-X-MAP:URI="...")
        var initURL: URL?
        for line in lines where line.hasPrefix("#EXT-X-MAP:") {
            if let uri = Self.extractQuotedAttribute(named: "URI", from: line) {
                initURL = URL(string: uri, relativeTo: playlistURL)?.absoluteURL
                break
            }
        }

        // Extract ordered segment URLs
        var segmentURLs: [URL] = []
        for line in lines {
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            if let segURL = URL(string: line, relativeTo: playlistURL)?.absoluteURL {
                segmentURLs.append(segURL)
            }
        }
        guard !segmentURLs.isEmpty else {
            throw YMAPIError.network("HLS-плейлист не содержит аудиосегментов")
        }

        var orderedURLs: [URL] = []
        if let initURL {
            orderedURLs.append(initURL)
        }
        orderedURLs.append(contentsOf: segmentURLs)

        // Download segments in parallel batches of 6 while preserving exact sequence order
        let urlSession = self.session
        var chunks = Array<Data?>(repeating: nil, count: orderedURLs.count)
        let batchSize = 6
        var offset = 0
        while offset < orderedURLs.count {
            let end = min(offset + batchSize, orderedURLs.count)
            let range = offset..<end
            let urlsSlice = Array(orderedURLs[range])

            try await withThrowingTaskGroup(of: (Int, Data).self) { group in
                for (localIdx, segURL) in urlsSlice.enumerated() {
                    let globalIdx = offset + localIdx
                    group.addTask {
                        var segReq = URLRequest(url: segURL)
                        segReq.timeoutInterval = 25
                        segReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")
                        let (segData, segResp) = try await urlSession.data(for: segReq)
                        guard let segHttp = segResp as? HTTPURLResponse,
                              (200..<300).contains(segHttp.statusCode),
                              !segData.isEmpty else {
                            throw YMAPIError.network("Ошибка загрузки аудиосегмента")
                        }
                        return (globalIdx, segData)
                    }
                }
                for try await (idx, segData) in group {
                    chunks[idx] = segData
                }
            }
            offset = end
        }

        var combined = Data()
        for chunk in chunks {
            guard let chunk else {
                throw YMAPIError.network("Не все аудиосегменты загрузились")
            }
            if initURL == nil {
                combined.append(Self.stripLeadingID3IfADTS(chunk))
            } else {
                combined.append(chunk)
            }
        }

        guard combined.count > 4096 else {
            throw YMAPIError.network("Загруженный поток оказался пустым")
        }

        // Reject raw MPEG-TS container (0x47 sync byte every 188 bytes) so it never gets saved as broken .mp3
        if initURL == nil, combined.count > 188,
           combined[combined.startIndex] == 0x47,
           combined[combined.startIndex + 188] == 0x47 {
            throw YMAPIError.network("MPEG-TS поток не поддерживается для офлайн-загрузки")
        }

        // Detect resulting format from magic bytes or init map
        let detected = CensorBypassService.detectAudioFormat(from: combined)
        if initURL != nil || detected.ext == "m4a" {
            return (combined, "aac", "m4a")
        }
        return (combined, detected.codec, detected.ext)
    }

    /// Strips per-segment ID3v2 PRIV timestamp headers that YouTube HLS prepends before ADTS AAC frames,
    /// leaving clean contiguous ADTS AAC bytes for seamless offline AVPlayer playback.
    private nonisolated static func stripLeadingID3IfADTS(_ segment: Data) -> Data {
        guard segment.count > 12 else { return segment }
        let s = segment.startIndex
        guard segment[s] == 0x49, segment[s + 1] == 0x44, segment[s + 2] == 0x33 else {
            return segment
        }
        let id3Size = (Int(segment[s + 6] & 0x7F) << 21)
            | (Int(segment[s + 7] & 0x7F) << 14)
            | (Int(segment[s + 8] & 0x7F) << 7)
            | Int(segment[s + 9] & 0x7F)
        let offset = 10 + id3Size
        guard segment.count > offset + 2 else { return segment }
        let b0 = segment[s + offset]
        let b1 = segment[s + offset + 1]
        if b0 == 0xFF && (b1 & 0xE0) == 0xE0 && ((b1 >> 1) & 0x03) == 0 {
            return segment.subdata(in: (s + offset)..<segment.endIndex)
        }
        return segment
    }

    private nonisolated static func extractQuotedAttribute(named name: String, from line: String) -> String? {
        let token = "\(name)=\""
        guard let startRange = line.range(of: token) else { return nil }
        let rest = line[startRange.upperBound...]
        guard let endQuote = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<endQuote])
    }

    /// Resolves a direct downloadable audio file URL (legacy helper kept for compatibility).
    func resolveDownloadStream(for track: YMTrack) async throws -> YMStreamInfo {
        if track.id.hasPrefix("sc:") {
            let rawId = String(track.id.dropFirst(3))
            let info = try await resolveSoundCloudStream(trackId: track.id, numericId: rawId, preferProgressive: true)
            if info.url.pathExtension.lowercased() == "m3u8" || info.url.absoluteString.contains(".m3u8") {
                throw YMAPIError.network("Этот трек SoundCloud доступен только в HLS-потоке и не поддерживается для офлайн-загрузки")
            }
            return info
        }
        if track.id.hasPrefix("yt:") {
            let videoId = String(track.id.dropFirst(3))
            return try await resolveYouTubeStream(trackId: track.id, videoId: videoId, preferDirectAudio: true)
        }
        throw YMAPIError.invalidURL
    }

    // MARK: - SoundCloud Public API v2

    private func soundCloudClientId(forceRefresh: Bool = false) async -> String? {
        if !forceRefresh, let cid = cachedSCClientId, !cid.isEmpty {
            return cid
        }

        // Must use a DESKTOP User-Agent so soundcloud.com serves desktop bundle URLs (not m.soundcloud.com)
        guard let homeURL = URL(string: "https://soundcloud.com") else { return cachedSCClientId }
        var req = URLRequest(url: homeURL)
        req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")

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
            guard let url = URL(string: urlStr) else { continue }
            var jsReq = URLRequest(url: url)
            jsReq.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
            guard let (jsData, _) = try? await session.data(for: jsReq),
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

    private func searchSoundCloud(query: String, limit: Int = 25) async -> [YMTrack] {
        guard var cid = await soundCloudClientId() else { return [] }
        let encoded = YMURLHelper.encodeQueryComponent(query)

        func runSearch(clientId: String) async -> (Int, Data?) {
            guard let url = URL(string: "https://api-v2.soundcloud.com/search/tracks?q=\(encoded)&client_id=\(clientId)&limit=\(limit)") else {
                return (0, nil)
            }
            var req = URLRequest(url: url)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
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

        let queryTokens = Self.tokenize(query)
        let lowerQuery = query.lowercased()
        var scored: [(score: Double, track: YMTrack)] = []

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

            // Filter out 30s Go+ previews and tiny sound clips
            let durationMs = item["duration"]?.intValue ?? 0
            let fullDurationMs = item["full_duration"]?.intValue ?? durationMs
            if fullDurationMs > 60_000 && durationMs > 0 && durationMs <= 32_000 {
                continue
            }
            let effectiveDur = durationMs > 0 ? durationMs : fullDurationMs
            if effectiveDur < 35_000 || effectiveDur > 12 * 60 * 1000 {
                continue
            }

            let trackId = "sc:\(rawId)"
            scTranscodingsByTrackId[trackId] = transcodings

            let rawArtist = item["user"]?["username"]?.strictString ?? "SoundCloud"
            let cleaned = Self.normalizeExternalMetadata(rawTitle: title, rawArtist: rawArtist)
            let cleanTitle = cleaned.title
            let cleanArtist = cleaned.artist
            let rawArt = item["artwork_url"]?.strictString ?? item["user"]?["avatar_url"]?.strictString
            let artSmall = rawArt?.replacingOccurrences(of: "-large", with: "-t300x300")
            let artLarge = rawArt?.replacingOccurrences(of: "-large", with: "-t500x500")

            let plays = Double(max(0, item["playback_count"]?.intValue ?? 0))
            let likes = Double(max(0, item["likes_count"]?.intValue ?? 0))
            let verified = item["user"]?["verified"]?.boolValue ?? false

            var score = log10(plays + 1.0) * 6.0 + log10(likes + 1.0) * 4.0
            if verified { score += 12.0 }
            score += Self.textMatchScore(title: cleanTitle, artist: cleanArtist, queryTokens: queryTokens, lowerQuery: lowerQuery)
            score -= Self.junkPenalty(title: title, lowerQuery: lowerQuery)

            let track = YMTrack(
                id: trackId,
                title: cleanTitle,
                artists: [YMArtist(id: "ext_sc:\(cleanArtist.lowercased())", name: cleanArtist, coverURL: nil)],
                albumId: nil,
                albumTitle: "SoundCloud",
                coverURL: artSmall,
                coverURLLarge: artLarge ?? artSmall,
                durationMs: effectiveDur,
                available: true
            )
            scored.append((score, track))
        }

        return scored
            .sorted { $0.score > $1.score }
            .prefix(max(15, limit))
            .map { $0.track }
    }

    /// Finds the best matching SoundCloud user profile for an artist name and fetches their uploaded tracks.
    private func fetchSoundCloudArtistProfileTracks(artistName: String) async -> [YMTrack] {
        guard var cid = await soundCloudClientId() else { return [] }
        let encoded = YMURLHelper.encodeQueryComponent(artistName)

        func runUserSearch(clientId: String) async -> (Int, Data?) {
            guard let url = URL(string: "https://api-v2.soundcloud.com/search/users?q=\(encoded)&client_id=\(clientId)&limit=10") else {
                return (0, nil)
            }
            var req = URLRequest(url: url)
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await session.data(for: req),
                  let http = resp as? HTTPURLResponse else {
                return (0, nil)
            }
            return (http.statusCode, data)
        }

        var (status, data) = await runUserSearch(clientId: cid)
        if status == 401 || status == 403 {
            if let fresh = await soundCloudClientId(forceRefresh: true) {
                cid = fresh
                (status, data) = await runUserSearch(clientId: cid)
            }
        }
        guard (200..<300).contains(status), let data,
              let root = try? JSONDecoder().decode(JSONValue.self, from: data),
              let users = root["collection"]?.arrayValue else {
            return []
        }

        // Pick the highest-reputation profile whose username or permalink matches the artist name
        var bestUser: (id: String, score: Double)?
        let normTarget = Self.normalizeArtistToken(artistName)
        for user in users {
            guard let uid = user["id"]?.stringValue, !uid.isEmpty else { continue }
            let username = user["username"]?.strictString ?? ""
            let permalink = user["permalink"]?.strictString ?? ""
            let trackCount = user["track_count"]?.intValue ?? 0
            guard trackCount > 0 else { continue }

            let nameMatch = Self.matchesArtistName(candidate: username, target: artistName)
                || Self.normalizeArtistToken(permalink) == normTarget
            guard nameMatch else { continue }

            let followers = Double(max(0, user["followers_count"]?.intValue ?? 0))
            let verified = user["verified"]?.boolValue ?? false
            var score = log10(followers + 1.0) * 10.0 + log10(Double(trackCount) + 1.0) * 5.0
            if verified { score += 25.0 }
            if Self.normalizeArtistToken(username) == normTarget { score += 15.0 }

            if bestUser == nil || score > (bestUser?.score ?? -1) {
                bestUser = (uid, score)
            }
        }

        guard let userId = bestUser?.id,
              let tracksURL = URL(string: "https://api-v2.soundcloud.com/users/\(userId)/tracks?client_id=\(cid)&limit=40") else {
            return []
        }

        var tReq = URLRequest(url: tracksURL)
        tReq.setValue("application/json", forHTTPHeaderField: "Accept")
        tReq.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
        guard let (tData, tResp) = try? await session.data(for: tReq),
              let tHttp = tResp as? HTTPURLResponse, (200..<300).contains(tHttp.statusCode),
              let tRoot = try? JSONDecoder().decode(JSONValue.self, from: tData),
              let collection = tRoot["collection"]?.arrayValue else {
            return []
        }

        var results: [(plays: Double, track: YMTrack)] = []
        for item in collection {
            guard let rawId = item["id"]?.stringValue, !rawId.isEmpty,
                  let title = item["title"]?.strictString, !title.isEmpty else {
                continue
            }
            let rawTranscodings = item["media"]?["transcodings"]?.arrayValue ?? []
            let transcodings: [SCTranscoding] = rawTranscodings.compactMap { node in
                guard let tURL = node["url"]?.strictString, !tURL.isEmpty else { return nil }
                return SCTranscoding(
                    url: tURL,
                    protocolName: node["format"]?["protocol"]?.strictString ?? "",
                    mimeType: node["format"]?["mime_type"]?.strictString ?? ""
                )
            }
            guard !transcodings.isEmpty else { continue }

            let durationMs = item["duration"]?.intValue ?? 0
            let fullDurationMs = item["full_duration"]?.intValue ?? durationMs
            if fullDurationMs > 60_000 && durationMs > 0 && durationMs <= 32_000 {
                continue
            }
            let effectiveDur = durationMs > 0 ? durationMs : fullDurationMs
            if effectiveDur < 35_000 || effectiveDur > 12 * 60 * 1000 {
                continue
            }

            let trackId = "sc:\(rawId)"
            scTranscodingsByTrackId[trackId] = transcodings

            let rawArtist = item["user"]?["username"]?.strictString ?? artistName
            let cleaned = Self.normalizeExternalMetadata(rawTitle: title, rawArtist: rawArtist)
            let rawArt = item["artwork_url"]?.strictString ?? item["user"]?["avatar_url"]?.strictString
            let artSmall = rawArt?.replacingOccurrences(of: "-large", with: "-t300x300")
            let artLarge = rawArt?.replacingOccurrences(of: "-large", with: "-t500x500")
            let plays = Double(max(0, item["playback_count"]?.intValue ?? 0))

            let track = YMTrack(
                id: trackId,
                title: cleaned.title,
                artists: [YMArtist(id: "ext_sc:\(cleaned.artist.lowercased())", name: cleaned.artist, coverURL: nil)],
                albumId: nil,
                albumTitle: "SoundCloud",
                coverURL: artSmall,
                coverURLLarge: artLarge ?? artSmall,
                durationMs: effectiveDur,
                available: true
            )
            results.append((plays, track))
        }

        return results.sorted { $0.plays > $1.plays }.map { $0.track }
    }

    private func resolveSoundCloudStream(trackId: String, numericId: String, preferProgressive: Bool = false) async throws -> YMStreamInfo {
        guard var cid = await soundCloudClientId() else {
            throw YMAPIError.network("SoundCloud недоступен")
        }

        var transcodings = scTranscodingsByTrackId[trackId] ?? []
        if transcodings.isEmpty {
            if let fetched = await fetchSoundCloudTranscodings(numericId: numericId, clientId: cid) {
                transcodings = fetched
                scTranscodingsByTrackId[trackId] = fetched
            }
        }

        guard !transcodings.isEmpty else {
            throw YMAPIError.emptyResult("Не найден аудиопоток SoundCloud для этого трека")
        }

        let ordered: [SCTranscoding]
        if preferProgressive {
            let prog = transcodings.filter { $0.protocolName == "progressive" }
            let rest = transcodings.filter { $0.protocolName != "progressive" }
            ordered = prog + rest.sorted { scoreSCTranscoding($0) > scoreSCTranscoding($1) }
        } else {
            ordered = transcodings.sorted { scoreSCTranscoding($0) > scoreSCTranscoding($1) }
        }

        for candidate in ordered {
            let sep = candidate.url.contains("?") ? "&" : "?"
            guard let resolveURL = URL(string: "\(candidate.url)\(sep)client_id=\(cid)") else { continue }
            var req = URLRequest(url: resolveURL)
            req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")

            var data = Data()
            var resp = URLResponse()
            do {
                (data, resp) = try await session.data(for: req)
            } catch {
                continue
            }
            if let http = resp as? HTTPURLResponse, (http.statusCode == 401 || http.statusCode == 403),
               let fresh = await soundCloudClientId(forceRefresh: true),
               let retryURL = URL(string: "\(candidate.url)\(sep)client_id=\(fresh)") {
                cid = fresh
                var retryReq = URLRequest(url: retryURL)
                retryReq.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
                if let pair = try? await session.data(for: retryReq) {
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
        var cid = clientId
        var data = Data()
        var resp = URLResponse()

        guard let url = URL(string: "https://api-v2.soundcloud.com/tracks/\(numericId)?client_id=\(cid)") else { return nil }
        var req = URLRequest(url: url)
        req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
        guard let pair = try? await session.data(for: req) else { return nil }
        data = pair.0
        resp = pair.1

        if let http = resp as? HTTPURLResponse, (http.statusCode == 401 || http.statusCode == 403),
           let fresh = await soundCloudClientId(forceRefresh: true),
           let retryURL = URL(string: "https://api-v2.soundcloud.com/tracks/\(numericId)?client_id=\(fresh)") {
            cid = fresh
            var retryReq = URLRequest(url: retryURL)
            retryReq.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
            if let retryPair = try? await session.data(for: retryReq) {
                data = retryPair.0
                resp = retryPair.1
            }
        }

        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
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

    // MARK: - YouTube Music + Smart Music-Filtered YouTube Search

    private func searchYouTube(query: String) async -> [YMTrack] {
        // 1. Try official YouTube Music Songs search first (works when on VPN / non-RU IP)
        let ytmSongs = await searchYouTubeMusicSongs(query: query)
        if !ytmSongs.isEmpty {
            return ytmSongs
        }

        // 2. Smart music-biased YouTube search (works directly without VPN; filters out cooking/vlogs)
        let musicQuery = Self.buildMusicQuery(from: query)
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
            "query": musicQuery
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return [] }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let root = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return []
        }

        var rawCandidates: [(score: Double, track: YMTrack)] = []
        var seen: Set<String> = []
        let queryTokens = Self.tokenize(query)
        let lowerQuery = query.lowercased()
        Self.collectYouTubeVideos(
            from: root,
            queryTokens: queryTokens,
            lowerQuery: lowerQuery,
            into: &rawCandidates,
            seen: &seen,
            limit: 24
        )

        return rawCandidates
            .sorted { $0.score > $1.score }
            .prefix(15)
            .map { $0.track }
    }

    private func searchYouTubeMusicSongs(query: String) async -> [YMTrack] {
        guard let url = URL(string: "https://music.youtube.com/youtubei/v1/search?prettyPrint=false") else { return [] }
        let payload: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB_REMIX",
                    "clientVersion": "1.20250101.01.00",
                    "hl": "ru",
                    "gl": "US"
                ]
            ],
            "query": query,
            "params": "EgWKAQIIAWoMEAMQBBAJEAoQBRAV"
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else { return [] }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = body
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("https://music.youtube.com", forHTTPHeaderField: "Origin")
        req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              data.count > 4000,
              let root = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return []
        }

        var tracks: [YMTrack] = []
        var seen: Set<String> = []
        Self.collectYTMSongs(from: root, into: &tracks, seen: &seen, limit: 15)
        return tracks
    }

    private static func collectYTMSongs(
        from node: JSONValue,
        into out: inout [YMTrack],
        seen: inout Set<String>,
        limit: Int
    ) {
        guard out.count < limit else { return }
        switch node {
        case .object(let dict):
            if let item = dict["musicResponsiveListItemRenderer"] {
                if let parsed = parseYTMItem(item), seen.insert(parsed.id).inserted {
                    out.append(parsed)
                }
                return
            }
            for value in dict.values {
                collectYTMSongs(from: value, into: &out, seen: &seen, limit: limit)
                if out.count >= limit { return }
            }
        case .array(let arr):
            for value in arr {
                collectYTMSongs(from: value, into: &out, seen: &seen, limit: limit)
                if out.count >= limit { return }
            }
        default:
            break
        }
    }

    private static func parseYTMItem(_ item: JSONValue) -> YMTrack? {
        guard let videoId = item["playlistItemData"]?["videoId"]?.strictString, !videoId.isEmpty else {
            return nil
        }
        let cols = item["flexColumns"]?.arrayValue ?? []
        guard !cols.isEmpty else { return nil }
        let title = cols[0]["musicResponsiveListItemFlexColumnRenderer"]?["text"]?["runs"]?.arrayValue?
            .compactMap { $0["text"]?.strictString }.joined() ?? ""
        guard !title.isEmpty else { return nil }

        var artist = "YouTube Music"
        var durationMs: Int64? = nil
        if cols.count > 1 {
            let runs = cols[1]["musicResponsiveListItemFlexColumnRenderer"]?["text"]?["runs"]?.arrayValue ?? []
            let texts = runs.compactMap { $0["text"]?.strictString }.filter { $0 != " • " && $0 != " · " }
            if let firstText = texts.first, !firstText.isEmpty {
                artist = firstText
            }
            for t in texts.reversed() {
                if let ms = parseDurationStringToMs(t) {
                    durationMs = ms
                    break
                }
            }
        }

        let cleaned = normalizeExternalMetadata(rawTitle: title, rawArtist: artist, allowSeparatorSplit: false)
        let thumbSmall = "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"
        let thumbLarge = "https://i.ytimg.com/vi/\(videoId)/maxresdefault.jpg"
        return YMTrack(
            id: "yt:\(videoId)",
            title: cleaned.title,
            artists: [YMArtist(id: "ext_yt:\(cleaned.artist.lowercased())", name: cleaned.artist, coverURL: nil)],
            albumId: nil,
            albumTitle: "YouTube Music",
            coverURL: thumbSmall,
            coverURLLarge: thumbLarge,
            durationMs: durationMs,
            available: true
        )
    }

    private static func buildMusicQuery(from raw: String) -> String {
        let lower = raw.lowercased()
        let musicHints = ["трек", "песня", "музыка", "audio", "song", "music", "official", "remix", "минус", "альбом", "album"]
        if musicHints.contains(where: { lower.contains($0) }) {
            return raw
        }
        let hasCyrillic = raw.unicodeScalars.contains { (0x0400...0x04FF).contains($0.value) }
        return hasCyrillic ? "\(raw) трек" : "\(raw) official audio"
    }

    private static func collectYouTubeVideos(
        from node: JSONValue,
        queryTokens: [String],
        lowerQuery: String,
        into out: inout [(score: Double, track: YMTrack)],
        seen: inout Set<String>,
        limit: Int
    ) {
        guard out.count < limit else { return }
        switch node {
        case .object(let dict):
            if let video = dict["videoRenderer"] {
                if let parsed = parseYouTubeVideoRenderer(video, queryTokens: queryTokens, lowerQuery: lowerQuery),
                   seen.insert(parsed.track.id).inserted {
                    out.append(parsed)
                }
                return
            }
            for value in dict.values {
                collectYouTubeVideos(from: value, queryTokens: queryTokens, lowerQuery: lowerQuery, into: &out, seen: &seen, limit: limit)
                if out.count >= limit { return }
            }
        case .array(let arr):
            for value in arr {
                collectYouTubeVideos(from: value, queryTokens: queryTokens, lowerQuery: lowerQuery, into: &out, seen: &seen, limit: limit)
                if out.count >= limit { return }
            }
        default:
            break
        }
    }

    private static func parseYouTubeVideoRenderer(
        _ node: JSONValue,
        queryTokens: [String],
        lowerQuery: String
    ) -> (score: Double, track: YMTrack)? {
        guard let videoId = node["videoId"]?.strictString, !videoId.isEmpty else { return nil }
        let rawTitle = node["title"]?["runs"]?.arrayValue?.compactMap { $0["text"]?.strictString }.joined()
            ?? node["title"]?["simpleText"]?.strictString
            ?? ""
        guard !rawTitle.isEmpty else { return nil }

        let rawChannel = node["ownerText"]?["runs"]?.arrayValue?.first?["text"]?.strictString
            ?? node["shortBylineText"]?["runs"]?.arrayValue?.first?["text"]?.strictString
            ?? "YouTube"

        let lengthStr = node["lengthText"]?["simpleText"]?.strictString ?? ""
        guard let durationMs = parseDurationStringToMs(lengthStr) else { return nil }
        // Hard filter: skip shorts (<45s) and long non-music vlogs (>9 min) unless query explicitly asks for album/mix
        let allowLong = lowerQuery.contains("альбом") || lowerQuery.contains("mix") || lowerQuery.contains("сет")
        guard durationMs >= 45_000, durationMs <= (allowLong ? 45 * 60 * 1000 : 9 * 60 * 1000) else {
            return nil
        }

        // Clean split of "Artist - Song Title" & strip junk suffixes
        let cleaned = normalizeExternalMetadata(rawTitle: rawTitle, rawArtist: rawChannel)
        let artistName = cleaned.artist
        let trackTitle = cleaned.title

        var score: Double = 0
        // Official Artist Channel / Topic / VEVO / music keywords boost
        let lowerTitle = rawTitle.lowercased()
        let lowerChannel = rawChannel.lowercased()
        if lowerChannel.contains("- topic") || lowerChannel.contains("vevo") { score += 28 }
        if node["ownerBadges"]?.arrayValue?.contains(where: {
            ($0["metadataBadgeRenderer"]?["style"]?.strictString ?? "").contains("OFFICIAL_ARTIST")
        }) == true {
            score += 32
        }
        if rawTitle.contains(" - ") || rawTitle.contains(" — ") { score += 14 }
        if lowerTitle.contains("official audio") || lowerTitle.contains("official music video") || lowerTitle.contains("prod.") {
            score += 12
        }
        // Sweet spot song length (1:15 .. 6:00)
        if durationMs >= 75_000 && durationMs <= 360_000 {
            score += 14
        } else if durationMs > 420_000 {
            score -= 18
        }

        score += textMatchScore(title: rawTitle, artist: rawChannel, queryTokens: queryTokens, lowerQuery: lowerQuery)
        score -= junkPenalty(title: rawTitle, lowerQuery: lowerQuery)

        let thumbSmall = "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"
        let thumbLarge = "https://i.ytimg.com/vi/\(videoId)/maxresdefault.jpg"

        let track = YMTrack(
            id: "yt:\(videoId)",
            title: trackTitle,
            artists: [YMArtist(id: "ext_yt:\(artistName.lowercased())", name: artistName, coverURL: nil)],
            albumId: nil,
            albumTitle: "YouTube",
            coverURL: thumbSmall,
            coverURLLarge: thumbLarge,
            durationMs: durationMs,
            available: true
        )
        return (score, track)
    }

    // MARK: - Metadata Normalization (SoundCloud & YouTube)

    /// Separates "Artist - Track Title" duplicates and strips noisy video/audio tags.
    nonisolated static func normalizeExternalMetadata(
        rawTitle: String,
        rawArtist: String,
        allowSeparatorSplit: Bool = true
    ) -> (title: String, artist: String) {
        let fallbackArtist = rawArtist
            .replacingOccurrences(of: " - Topic", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: " Official", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Strip noisy bracketed tags like [Official Audio], (Official Video), (Lyrics), [Новый трек], (HQ)
        var workingTitle = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let junkPatterns = [
            #"(?i)\s*[\(\[]\s*(official\s*(music\s*)?(video|audio|lyric\s*video|visualizer)|lyrics?|audio|hd|hq|4k|clip|клип|новый\s*трек|премьера(\s*трека)?|full\s*version)\s*[\)\]]"#,
            #"(?i)\s*【[^】]*(official|audio|video|lyrics)[^】]*】"#
        ]
        for pattern in junkPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern) {
                let range = NSRange(workingTitle.startIndex..., in: workingTitle)
                workingTitle = regex.stringByReplacingMatches(in: workingTitle, range: range, withTemplate: "")
            }
        }
        workingTitle = workingTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        if workingTitle.isEmpty {
            workingTitle = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // 2. Try splitting by standard spaced separators (" - ", " – ", " — ", " | ")
        if allowSeparatorSplit {
            let versionHints = [
                "remix", "ремикс", "prod.", "prod ", "live", "slowed", "sped up",
                "instrumental", "минус", "edit", "demo", "acoustic", "cover", "кавер",
                "version", "версия", "from ", "from\"", "ost", "soundtrack", "radio edit",
                "extended", "remaster", "reverb"
            ]
            let spacedSeps = [" - ", " – ", " — ", " ― ", " | "]
            for sep in spacedSeps {
                if let range = workingTitle.range(of: sep) {
                    let left = String(workingTitle[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let right = String(workingTitle[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !left.isEmpty, !right.isEmpty else { continue }

                    let normFallback = fallbackArtist.lowercased()
                    let normLeft = left.lowercased()
                    let normRight = right.lowercased()

                    // Reversed format "Track Title - Artist" when right side matches channel/uploader
                    if !normFallback.isEmpty && normRight == normFallback && normLeft != normFallback {
                        return (title: left, artist: fallbackArtist)
                    }

                    // Do NOT split if right side is a version suffix like "Track - Slowed" or "Song - From The Movie"
                    let rightIsVersion = versionHints.contains(where: { normRight.contains($0) })
                    if rightIsVersion && normLeft != normFallback {
                        continue
                    }

                    // Standard format "Artist - Track Title"
                    if left.count <= 48 {
                        let chosenArtist: String
                        if !normFallback.isEmpty && normLeft == normFallback {
                            chosenArtist = fallbackArtist
                        } else {
                            chosenArtist = left
                        }
                        return (title: right, artist: chosenArtist)
                    }
                }
            }
        }

        // 3. Fallback: compact prefix without spaces like "FACE-ЛАБИРИНТ" or "FACE: ЛАБИРИНТ" when prefix matches artist
        if !fallbackArtist.isEmpty {
            let lowerTitle = workingTitle.lowercased()
            let lowerArtist = fallbackArtist.lowercased()
            if lowerTitle.hasPrefix(lowerArtist) && workingTitle.count > fallbackArtist.count {
                let afterIndex = workingTitle.index(workingTitle.startIndex, offsetBy: fallbackArtist.count)
                let rest = String(workingTitle[afterIndex...]).trimmingCharacters(in: .whitespaces)
                let seps: Set<Character> = ["-", "–", "—", ":", "|"]
                if let first = rest.first, seps.contains(first) {
                    let stripped = String(rest.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !stripped.isEmpty {
                        return (title: stripped, artist: fallbackArtist)
                    }
                }
            }
        }

        return (title: workingTitle, artist: fallbackArtist.isEmpty ? "Неизвестный исполнитель" : fallbackArtist)
    }

    // MARK: - Strict Artist Matching & Deduplication

    nonisolated static func matchesExternalArtist(track: YMTrack, targetArtist: String) -> Bool {
        if track.artists.contains(where: { matchesArtistName(candidate: $0.name, target: targetArtist) }) {
            return true
        }
        return matchesArtistName(candidate: track.artistNames, target: targetArtist)
    }

    nonisolated static func normalizeArtistToken(_ raw: String) -> String {
        var s = raw.lowercased()
        let stripSuffixes = [" - topic", " topic", " official", " vevo", " music"]
        for suffix in stripSuffixes where s.hasSuffix(suffix) {
            s = String(s.dropLast(suffix.count))
        }
        let cleaned = s.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        return cleaned.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    nonisolated static func matchesArtistName(candidate: String, target: String) -> Bool {
        let normTarget = normalizeArtistToken(target)
        guard !normTarget.isEmpty else { return false }

        let normCandidate = normalizeArtistToken(candidate)
        if normCandidate == normTarget { return true }

        // Split collaborations / features case-insensitively (e.g. "FACE, Yanix", "FACE FEAT. MARKUL", "FACE X Yanix")
        let collabSeps = [",", "&", "×", " / ", " + ", " feat. ", " feat ", " ft. ", " ft ", " x ", " х ", " при уч. ", " with "]
        var parts: [String] = [candidate.lowercased()]
        for sep in collabSeps {
            parts = parts.flatMap { segment -> [String] in
                segment.components(separatedBy: sep)
            }
        }

        for part in parts {
            let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
            let normPart = normalizeArtistToken(trimmed)
            if normPart == normTarget {
                return true
            }
            // Allow "FACE (Иван Дрёмин)" or "FACE [Official]"
            let lowerTrimmed = trimmed.lowercased()
            if lowerTrimmed.hasPrefix("\(normTarget) (") || lowerTrimmed.hasPrefix("\(normTarget) [") {
                return true
            }
            // For longer distinctive artist names (>= 5 chars), allow whole-word match inside the artist credit
            if normTarget.count >= 5 {
                let words = normPart.components(separatedBy: " ")
                let targetWords = normTarget.components(separatedBy: " ")
                if targetWords.count == 1, words.contains(normTarget) {
                    return true
                }
                if targetWords.count > 1 && normPart.contains(normTarget) {
                    return true
                }
            }
        }
        return false
    }

    nonisolated static func canonicalTrackTitleKey(_ title: String) -> String {
        var working = title.lowercased()
        // Strip "(prod. by ...)" or "[prod ...]" for deduping duplicate uploads of the same song
        if let regex = try? NSRegularExpression(pattern: #"\s*[\(\[]\s*prod\.?[^\)\]]*[\)\]]"#) {
            let range = NSRange(working.startIndex..., in: working)
            working = regex.stringByReplacingMatches(in: working, range: range, withTemplate: "")
        }
        let parts = working.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return parts.joined(separator: " ")
    }

    nonisolated static func dedupeArtistTracks(_ tracks: [YMTrack]) -> [YMTrack] {
        var result: [YMTrack] = []
        var seenIds: Set<String> = []
        var titleToIndex: [String: Int] = [:]

        for track in tracks {
            guard seenIds.insert(track.id).inserted else { continue }
            let key = canonicalTrackTitleKey(track.title)
            if !key.isEmpty, let existingIdx = titleToIndex[key] {
                // Upgrade existing entry if the new one has artwork and the old one doesn't
                let existing = result[existingIdx]
                let existingHasArt = !(existing.coverURL ?? "").isEmpty
                let newHasArt = !(track.coverURL ?? "").isEmpty
                if !existingHasArt && newHasArt {
                    result[existingIdx] = track
                }
                continue
            }
            if !key.isEmpty {
                titleToIndex[key] = result.count
            }
            result.append(track)
        }
        return result
    }

    // MARK: - Ranking Helpers

    private static func tokenize(_ text: String) -> [String] {
        text.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
    }

    private static func textMatchScore(title: String, artist: String, queryTokens: [String], lowerQuery: String) -> Double {
        let combined = "\(title) \(artist)".lowercased()
        let lowerTitle = title.lowercased()
        var score: Double = 0
        if lowerTitle == lowerQuery { score += 40 }
        else if lowerTitle.contains(lowerQuery) { score += 22 }
        for tok in queryTokens {
            if lowerTitle.contains(tok) { score += 10 }
            else if combined.contains(tok) { score += 6 }
        }
        return score
    }

    private static func junkPenalty(title: String, lowerQuery: String) -> Double {
        let lower = title.lowercased()
        let junkWords = [
            "минус", "караоке", "karaoke", "реакция", "обзор", "рецепт",
            "приготовить", "как сделать", "как приготовить", "1 hour", "10 hours",
            "type beat", "slowed", "sped up", "8d audio", "nightcore", "cover", "кавер"
        ]
        var penalty: Double = 0
        for w in junkWords {
            if lower.contains(w) && !lowerQuery.contains(w) {
                penalty += 25
            }
        }
        return penalty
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

    private func resolveYouTubeStream(
        trackId: String,
        videoId: String,
        preferDirectAudio: Bool = false
    ) async throws -> YMStreamInfo {
        let iosUA = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_0 like Mac OS X)"
        let vrUA = "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip"

        // 1. Prefer IOS client's native Apple HLS audio-only playlist (pure ADTS AAC, zero ftypdash errors, zero 403s!)
        var iosMuxedFallback: URL?
        var iosDirectAudioFallback: URL?
        for gl in ["RU", "US"] {
            if let ios = await fetchYouTubePlayerFormats(
                videoId: videoId,
                clientName: "IOS",
                clientVersion: "20.10.4",
                gl: gl,
                extraClientFields: [
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone16,2",
                    "osName": "iPhone",
                    "osVersion": "18.3.0.22D63"
                ],
                userAgent: iosUA
            ) {
                if !preferDirectAudio, let hlsURL = ios.hlsURL,
                   let audioOnlyHLS = await extractBestAudioHLSURL(from: hlsURL, userAgent: iosUA) {
                    return YMStreamInfo(
                        trackId: trackId,
                        url: audioOnlyHLS,
                        codec: "aac",
                        bitrate: 128,
                        source: "YouTube",
                        isCensorReplaced: false,
                        httpHeaders: ["User-Agent": iosUA]
                    )
                }
                if iosMuxedFallback == nil { iosMuxedFallback = ios.muxedMP4URL }
                if iosDirectAudioFallback == nil { iosDirectAudioFallback = ios.directAudioURL }
            }
        }

        // 2. Standard muxed MP4 (ftypmp42) from IOS -> plays natively on iOS AVPlayer without DASH issues
        if let muxedURL = iosMuxedFallback {
            return YMStreamInfo(
                trackId: trackId,
                url: muxedURL,
                codec: "aac",
                bitrate: 128,
                source: "YouTube",
                isCensorReplaced: false,
                httpHeaders: ["User-Agent": iosUA]
            )
        }

        // 3. Fallback to ANDROID_VR (does not require poToken; frequently provides standard muxed MP4)
        if let vr = await fetchYouTubePlayerFormats(
            videoId: videoId,
            clientName: "ANDROID_VR",
            clientVersion: "1.60.19",
            gl: "US",
            extraClientFields: [
                "deviceMake": "Oculus",
                "deviceModel": "Quest 3",
                "osName": "Android",
                "osVersion": "12L",
                "androidSdkVersion": 32
            ],
            userAgent: vrUA
        ) {
            if let muxedURL = vr.muxedMP4URL {
                return YMStreamInfo(
                    trackId: trackId,
                    url: muxedURL,
                    codec: "aac",
                    bitrate: 128,
                    source: "YouTube",
                    isCensorReplaced: false,
                    httpHeaders: ["User-Agent": vrUA]
                )
            }
            if let audioURL = vr.directAudioURL {
                return YMStreamInfo(
                    trackId: trackId,
                    url: audioURL,
                    codec: "aac",
                    bitrate: 128,
                    source: "YouTube",
                    isCensorReplaced: false,
                    httpHeaders: ["User-Agent": vrUA]
                )
            }
        }

        // 4. Last resort: IOS adaptive audio/mp4
        if let audioURL = iosDirectAudioFallback {
            return YMStreamInfo(
                trackId: trackId,
                url: audioURL,
                codec: "aac",
                bitrate: 128,
                source: "YouTube",
                isCensorReplaced: false,
                httpHeaders: ["User-Agent": iosUA]
            )
        }

        if preferDirectAudio {
            throw YMAPIError.network("Этот трек YouTube сейчас недоступен для загрузки")
        }
        throw YMAPIError.emptyResult("Не удалось получить аудиопоток YouTube (попробуй включить VPN)")
    }
}
