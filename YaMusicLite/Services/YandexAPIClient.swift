import Foundation

actor YandexAPIClient {
    static let baseURL = "https://api.music.yandex.net"
    static let musicClientHeader = "YandexMusicAndroid/24023621"
    static let oauthClientID = "23cabbbdc6cd418abb4b39c32c41195d"
    static let defaultStation = "user:onyourwave"

    static let oauthAuthorizeURL = URL(string: "https://oauth.yandex.ru/authorize?response_type=token&client_id=\(oauthClientID)")!

    private var token: String
    private let session: URLSession

    init(token: String = "") {
        self.token = token
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)
    }

    func updateToken(_ newToken: String) {
        self.token = newToken.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func currentToken() -> String {
        token
    }

    // MARK: - Low-level HTTP

    private func authHeader() throws -> String {
        let cleaned = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw YMAPIError.missingToken }
        return "OAuth \(cleaned)"
    }

    func getResult(path: String, extraHeaders: [String: String] = [:]) async throws -> JSONValue {
        guard let url = URL(string: "\(Self.baseURL)\(path)") else {
            throw YMAPIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue(try authHeader(), forHTTPHeaderField: "Authorization")
        request.setValue("Yandex-Music-API", forHTTPHeaderField: "User-Agent")
        request.setValue(Self.musicClientHeader, forHTTPHeaderField: "X-Yandex-Music-Client")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ru", forHTTPHeaderField: "Accept-Language")
        for (k, v) in extraHeaders {
            request.setValue(v, forHTTPHeaderField: k)
        }

        let (data, response) = try await perform(request)
        try validateHTTP(response: response, data: data)
        let root = try decodeJSON(data)
        return root["result"] ?? root
    }

    func postJSON(path: String, body: Any? = nil) async throws -> JSONValue {
        guard let url = URL(string: "\(Self.baseURL)\(path)") else {
            throw YMAPIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(try authHeader(), forHTTPHeaderField: "Authorization")
        request.setValue("Yandex-Music-API", forHTTPHeaderField: "User-Agent")
        request.setValue(Self.musicClientHeader, forHTTPHeaderField: "X-Yandex-Music-Client")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ru", forHTTPHeaderField: "Accept-Language")

        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } else {
            request.httpBody = Data("{}".utf8)
        }

        let (data, response) = try await perform(request)
        try validateHTTP(response: response, data: data)
        let root = try decodeJSON(data)
        if let inner = root["result"], case .null = inner {
            return root
        }
        return root["result"] ?? root
    }

    func postForm(path: String, params: [(String, String)]) async throws -> JSONValue {
        guard let url = URL(string: "\(Self.baseURL)\(path)") else {
            throw YMAPIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(try authHeader(), forHTTPHeaderField: "Authorization")
        request.setValue("Yandex-Music-API", forHTTPHeaderField: "User-Agent")
        request.setValue(Self.musicClientHeader, forHTTPHeaderField: "X-Yandex-Music-Client")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("ru", forHTTPHeaderField: "Accept-Language")

        let encodedBody = params
            .map { "\(YMURLHelper.encodeQueryComponent($0.0))=\(YMURLHelper.encodeQueryComponent($0.1))" }
            .joined(separator: "&")
        request.httpBody = Data(encodedBody.utf8)

        let (data, response) = try await perform(request)
        try validateHTTP(response: response, data: data)
        if data.isEmpty { return .null }
        let root = (try? decodeJSON(data)) ?? .null
        return root["result"] ?? root
    }

    private func postFormStatus(path: String, bodyString: String) async throws -> Int {
        guard let url = URL(string: "\(Self.baseURL)\(path)") else {
            throw YMAPIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue(try authHeader(), forHTTPHeaderField: "Authorization")
        request.setValue("Yandex-Music-API", forHTTPHeaderField: "User-Agent")
        request.setValue(Self.musicClientHeader, forHTTPHeaderField: "X-Yandex-Music-Client")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(bodyString.utf8)

        let (_, response) = try await perform(request)
        guard let http = response as? HTTPURLResponse else {
            throw YMAPIError.network("Нет HTTP-ответа")
        }
        if http.statusCode == 401 {
            throw YMAPIError.unauthorized
        }
        return http.statusCode
    }

    private func perform(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch {
            throw YMAPIError.network(error.localizedDescription)
        }
    }

    private func validateHTTP(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw YMAPIError.network("Некорректный ответ сервера")
        }
        if http.statusCode == 401 {
            throw YMAPIError.unauthorized
        }
        guard (200..<300).contains(http.statusCode) else {
            let preview = String(data: data.prefix(200), encoding: .utf8)
            throw YMAPIError.httpStatus(http.statusCode, preview)
        }
    }

    private func decodeJSON(_ data: Data) throws -> JSONValue {
        do {
            return try JSONDecoder().decode(JSONValue.self, from: data)
        } catch {
            throw YMAPIError.decodingFailed(error.localizedDescription)
        }
    }

    // MARK: - Account

    func accountStatus() async throws -> YMUserProfile {
        let result = try await getResult(path: "/account/status")
        let account = result["account"] ?? .null
        let uid = account["uid"]?.intValue ?? 0
        guard uid > 0 else {
            throw YMAPIError.unauthorized
        }
        let login = account["login"]?.strictString ?? ""
        let display = account["displayName"]?.strictString
            ?? account["fullName"]?.strictString
            ?? (login.isEmpty ? "Пользователь" : login)

        let rawAvatar: String?
        if let direct = account["avatarUrl"]?.strictString, !direct.isEmpty {
            rawAvatar = direct
        } else if let avatarId = account["avatarId"]?.strictString, !avatarId.isEmpty {
            rawAvatar = "https://avatars.yandex.net/get-yapic/\(avatarId)/islands-200"
        } else {
            rawAvatar = nil
        }

        let avatarURL = YMURLHelper.coverURL(from: rawAvatar, size: "200x200")
        let hasPlus = result["plus"]?["hasPlus"]?.boolValue ?? false

        return YMUserProfile(
            uid: uid,
            login: login,
            displayName: display,
            avatarURL: avatarURL,
            hasPlus: hasPlus
        )
    }

    // MARK: - Wave / Rotor

    func waveSession(
        station: String = YandexAPIClient.defaultStation,
        sessionId: String? = nil,
        queue: [String] = []
    ) async throws -> YMWaveResponse {
        let path: String
        let body: [String: Any]
        if let sid = sessionId, !sid.isEmpty {
            path = "/rotor/session/\(sid)/tracks"
            body = ["queue": queue]
        } else {
            path = "/rotor/session/new"
            body = [
                "seeds": [station],
                "includeTracksInResponse": true
            ]
        }

        let result = try await postJSON(path: path, body: body)
        let newSid = result["radioSessionId"]?.strictString ?? sessionId
        let batchId = result["batchId"]?.strictString
        let seq = result["sequence"]?.arrayValue ?? []
        let tracks = seq.compactMap { item -> YMTrack? in
            guard let trackObj = item["track"] else { return nil }
            return Self.parseTrack(trackObj)
        }

        return YMWaveResponse(
            stationId: station,
            radioSessionId: newSid,
            batchId: batchId,
            tracks: tracks
        )
    }

    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    func sendWaveFeedback(
        station: String = YandexAPIClient.defaultStation,
        sessionId: String? = nil,
        type: String,
        trackId: String? = nil,
        batchId: String? = nil,
        totalPlayedSeconds: Double? = nil
    ) async {
        let timestamp = Self.isoFormatter.string(from: Date())

        // Prefer official Rotor Session Feedback API when a sessionId is active
        if let sid = sessionId, !sid.isEmpty {
            var event: [String: Any] = [
                "type": type,
                "timestamp": timestamp
            ]
            if let trackId, !trackId.isEmpty {
                event["trackId"] = trackId
            }
            if let totalPlayedSeconds, totalPlayedSeconds.isFinite {
                event["totalPlayedSeconds"] = totalPlayedSeconds
            }
            var body: [String: Any] = ["event": event]
            if let batchId, !batchId.isEmpty {
                body["batchId"] = batchId
            }
            if (try? await postJSON(path: "/rotor/session/\(sid)/feedback", body: body)) != nil {
                return
            }
        }

        // Legacy station feedback fallback
        var path = "/rotor/station/\(station)/feedback"
        if let batchId, !batchId.isEmpty {
            path += "?batch-id=\(YMURLHelper.encodeQueryComponent(batchId))"
        }
        var body: [String: Any] = [
            "type": type,
            "from": "aether",
            "timestamp": timestamp
        ]
        if let trackId, !trackId.isEmpty {
            body["trackId"] = trackId
        }
        if let totalPlayedSeconds, totalPlayedSeconds.isFinite {
            body["totalPlayedSeconds"] = totalPlayedSeconds
        }
        _ = try? await postJSON(path: path, body: body)
    }

    func stationInfo(station: String = YandexAPIClient.defaultStation) async throws -> YMStationInfo {
        let result = try await getResult(path: "/rotor/station/\(station)/info")
        let entry: JSONValue
        if let arr = result.arrayValue, let first = arr.first {
            entry = first
        } else {
            entry = result
        }

        let stationObj = entry["station"] ?? entry
        let settings = entry["settings2"] ?? entry["settings"] ?? .null
        let restrictions = stationObj["restrictions2"] ?? stationObj["restrictions"] ?? .null

        let languages = Self.parseStationOptions(restrictions["language"])
        let moods = Self.parseStationOptions(restrictions["moodEnergy"])
        let diversities = Self.parseStationOptions(restrictions["diversity"])

        return YMStationInfo(
            id: station,
            name: stationObj["name"]?.strictString ?? "Моя волна",
            language: settings["language"]?.strictString,
            moodEnergy: settings["moodEnergy"]?.strictString,
            diversity: settings["diversity"]?.strictString,
            languages: languages.isEmpty ? YMStationInfo.defaultLanguageOptions : languages,
            moods: moods.isEmpty ? YMStationInfo.defaultMoodOptions : moods,
            diversities: diversities.isEmpty ? YMStationInfo.defaultDiversityOptions : diversities
        )
    }

    func setStationSettings(
        station: String = YandexAPIClient.defaultStation,
        language: String? = nil,
        moodEnergy: String? = nil,
        diversity: String? = nil
    ) async throws {
        var body: [String: Any] = [:]
        if let language { body["language"] = language }
        if let moodEnergy { body["moodEnergy"] = moodEnergy }
        if let diversity { body["diversity"] = diversity }
        guard !body.isEmpty else { return }
        _ = try await postJSON(path: "/rotor/station/\(station)/settings3", body: body)
    }

    func wheel() async throws -> [YMWheelItem] {
        let value = try await postJSON(path: "/wheel/new", body: nil)
        guard let items = value["items"]?.arrayValue else { return [] }
        var out: [YMWheelItem] = []
        for item in items {
            let kindRaw = (item["type"]?.strictString ?? "").uppercased()
            let id = item["id"]?.stringValue ?? UUID().uuidString
            let data = item["data"]
            let itemDesc = item["description"]?.strictString

            switch kindRaw {
            case "WAVE":
                let wave = data?["wave"]
                let agent = data?["agent"]
                let seed = wave?["seeds"]?.arrayValue?.first?.strictString ?? id
                out.append(YMWheelItem(
                    id: id,
                    kind: "wave",
                    name: wave?["name"]?.strictString ?? "Волна",
                    description: wave?["description"]?.strictString ?? itemDesc,
                    coverURL: YMURLHelper.coverURL(from: agent?.string(at: ["cover", "uri"]), size: "400x400"),
                    colorHex: agent?.string(at: ["cover", "color"]),
                    station: seed,
                    artists: []
                ))
            case "ALBUM":
                let album = data?["album"]
                let artists = (data?["artists"]?.arrayValue ?? []).compactMap(Self.parseArtist)
                let albumId = album?["id"]?.stringValue ?? id
                out.append(YMWheelItem(
                    id: albumId,
                    kind: "album",
                    name: album?["title"]?.strictString ?? "Альбом",
                    description: itemDesc,
                    coverURL: YMURLHelper.coverURL(from: album?.string(at: ["cover", "uri"]) ?? album?["coverUri"]?.strictString, size: "400x400"),
                    colorHex: album?.string(at: ["cover", "color"]),
                    station: nil,
                    artists: artists
                ))
            case "ARTIST":
                let artist = data?["artist"]
                let artistId = artist?["id"]?.stringValue ?? id
                out.append(YMWheelItem(
                    id: artistId,
                    kind: "artist",
                    name: artist?["name"]?.strictString ?? "Артист",
                    description: itemDesc,
                    coverURL: YMURLHelper.coverURL(from: artist?.string(at: ["cover", "uri"]), size: "400x400"),
                    colorHex: artist?.string(at: ["cover", "color"]),
                    station: nil,
                    artists: []
                ))
            default:
                continue
            }
        }
        return out
    }

    func stations() async throws -> [YMStationBrief] {
        let result = try await getResult(path: "/rotor/stations/dashboard")
        let arr = result["stations"]?.arrayValue ?? []
        var out: [YMStationBrief] = []
        for item in arr {
            let st = item["station"] ?? item
            let idObj = st["id"]
            let kind = idObj?["type"]?.strictString ?? ""
            let tag = idObj?["tag"]?.strictString ?? ""
            guard !kind.isEmpty, !tag.isEmpty else { continue }
            let icon = st["icon"]
            out.append(YMStationBrief(
                id: "\(kind):\(tag)",
                name: st["name"]?.strictString ?? "Станция",
                colorHex: icon?["backgroundColor"]?.strictString,
                iconURL: YMURLHelper.coverURL(from: icon?["imageUrl"]?.strictString, size: "200x200")
            ))
        }
        return out
    }

    // MARK: - Library & Likes

    func likedTrackIDs(uid: Int64) async throws -> [String] {
        let result = try await getResult(path: "/users/\(uid)/likes/tracks")
        let arr = result["library"]?["tracks"]?.arrayValue ?? []
        return arr.compactMap { $0["id"]?.stringValue }.filter { !$0.isEmpty }
    }

    func dislikedTrackIDs(uid: Int64) async throws -> [String] {
        let result = try await getResult(path: "/users/\(uid)/dislikes/tracks")
        let arr = result["library"]?["tracks"]?.arrayValue ?? []
        return arr.compactMap { $0["id"]?.stringValue }.filter { !$0.isEmpty }
    }

    func tracks(ids: [String]) async throws -> [YMTrack] {
        guard !ids.isEmpty else { return [] }
        var all: [YMTrack] = []
        let chunkSize = 100
        var start = 0
        while start < ids.count {
            let end = min(start + chunkSize, ids.count)
            let chunk = Array(ids[start..<end])
            let joined = chunk.joined(separator: ",")
            let result = try await getResult(path: "/tracks?track-ids=\(YMURLHelper.encodeQueryComponent(joined))")
            if let arr = result.arrayValue {
                all.append(contentsOf: arr.compactMap(Self.parseTrack))
            }
            start = end
        }
        return all
    }

    func likedTracks(uid: Int64, limit: Int = 300) async throws -> [YMTrack] {
        let ids = try await likedTrackIDs(uid: uid)
        let slice = Array(ids.prefix(limit))
        return try await tracks(ids: slice)
    }

    func setLike(uid: Int64, trackId: String, dislike: Bool, remove: Bool) async throws {
        guard uid > 0 else { throw YMAPIError.unauthorized }
        let bucket = dislike ? "dislikes" : "likes"
        let action = remove ? "remove" : "add-multiple"
        let body = "track-ids=\(YMURLHelper.encodeQueryComponent(trackId))"
        let status = try await postFormStatus(path: "/users/\(uid)/\(bucket)/tracks/\(action)", bodyString: body)
        if status < 300 { return }
        if !remove {
            let fallbackStatus = try await postFormStatus(path: "/users/\(uid)/\(bucket)/tracks/add", bodyString: body)
            if fallbackStatus < 300 { return }
        }
        throw YMAPIError.httpStatus(status, "Не удалось обновить оценку")
    }

    func playlists(uid: Int64) async throws -> [YMPlaylist] {
        let result = try await getResult(path: "/users/\(uid)/playlists/list")
        let arr = result.arrayValue ?? []
        return arr.compactMap { Self.parsePlaylist($0, fallbackUid: uid) }
    }

    func playlistTracks(ownerUid: Int64, kind: Int64) async throws -> [YMTrack] {
        let result = try await getResult(path: "/users/\(ownerUid)/playlists/\(kind)")
        let wraps = result["tracks"]?.arrayValue ?? []
        return wraps.compactMap { wrap -> YMTrack? in
            if let nested = wrap["track"] {
                return Self.parseTrack(nested)
            }
            return Self.parseTrack(wrap)
        }
    }

    func playlistInsertTrack(uid: Int64, kind: Int64, trackId: String, albumId: String?) async throws {
        let playlist = try await getResult(path: "/users/\(uid)/playlists/\(kind)")
        guard let revision = playlist["revision"]?.intValue else {
            throw YMAPIError.emptyResult("Не удалось получить ревизию плейлиста")
        }
        var trackEntry: [String: Any] = ["id": trackId]
        if let albumId, !albumId.isEmpty {
            trackEntry["albumId"] = albumId
        }
        let diffObj: [[String: Any]] = [[
            "op": "insert",
            "at": 0,
            "tracks": [trackEntry]
        ]]
        let diffData = try JSONSerialization.data(withJSONObject: diffObj)
        let diffString = String(data: diffData, encoding: .utf8) ?? "[]"
        _ = try await postForm(
            path: "/users/\(uid)/playlists/\(kind)/change-relative",
            params: [("diff", diffString), ("revision", String(revision))]
        )
    }

    func createPlaylist(uid: Int64, title: String) async throws -> YMPlaylist {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            throw YMAPIError.emptyResult("Введите название плейлиста")
        }
        let result = try await postForm(
            path: "/users/\(uid)/playlists/create",
            params: [("title", cleaned), ("visibility", "private")]
        )
        let node = result["result"] ?? result
        guard let parsed = Self.parsePlaylist(node, fallbackUid: uid) else {
            throw YMAPIError.decodingFailed("Не удалось создать плейлист")
        }
        return parsed
    }

    func renamePlaylist(uid: Int64, kind: Int64, title: String) async throws -> YMPlaylist {
        let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            throw YMAPIError.emptyResult("Введите название плейлиста")
        }
        let result = try await postForm(
            path: "/users/\(uid)/playlists/\(kind)/name",
            params: [("value", cleaned)]
        )
        let node = result["result"] ?? result
        if let parsed = Self.parsePlaylist(node, fallbackUid: uid) {
            return parsed
        }
        return YMPlaylist(kind: kind, ownerUid: uid, title: cleaned, trackCount: 0, coverURL: nil, ownerName: nil)
    }

    func deletePlaylist(uid: Int64, kind: Int64) async throws {
        let status = try await postFormStatus(path: "/users/\(uid)/playlists/\(kind)/delete", bodyString: "")
        guard status < 300 else {
            throw YMAPIError.httpStatus(status, "Не удалось удалить плейлист")
        }
    }

    func playlistRemoveTrack(uid: Int64, kind: Int64, at index: Int) async throws {
        let playlist = try await getResult(path: "/users/\(uid)/playlists/\(kind)")
        guard let revision = playlist["revision"]?.intValue else {
            throw YMAPIError.emptyResult("Не удалось получить ревизию плейлиста")
        }
        let diffObj: [[String: Any]] = [[
            "op": "delete",
            "from": index,
            "to": index + 1
        ]]
        let diffData = try JSONSerialization.data(withJSONObject: diffObj)
        let diffString = String(data: diffData, encoding: .utf8) ?? "[]"
        _ = try await postForm(
            path: "/users/\(uid)/playlists/\(kind)/change-relative",
            params: [("diff", diffString), ("revision", String(revision))]
        )
    }

    // MARK: - Liked Albums & Artists

    func likedAlbums(uid: Int64) async throws -> [YMAlbumBrief] {
        let result = try await getResult(path: "/users/\(uid)/likes/albums?rich=true")
        let arr = result.arrayValue ?? []
        var direct: [YMAlbumBrief] = []
        var bareIds: [String] = []
        for item in arr {
            if let albumObj = item["album"], let parsed = Self.parseAlbumBrief(albumObj) {
                direct.append(parsed)
            } else if let parsed = Self.parseAlbumBrief(item), item["title"]?.strictString != nil {
                direct.append(parsed)
            } else if let id = item["id"]?.stringValue, !id.isEmpty {
                bareIds.append(id)
            }
        }
        if !direct.isEmpty || bareIds.isEmpty {
            return direct
        }
        let joined = bareIds.prefix(100).joined(separator: ",")
        let full = try await getResult(path: "/albums?album-ids=\(YMURLHelper.encodeQueryComponent(joined))")
        return (full.arrayValue ?? []).compactMap(Self.parseAlbumBrief)
    }

    func likedArtists(uid: Int64) async throws -> [YMArtist] {
        let result = try await getResult(path: "/users/\(uid)/likes/artists")
        let arr = result.arrayValue ?? []
        return arr.compactMap { item -> YMArtist? in
            if let nested = item["artist"] {
                return Self.parseArtist(nested)
            }
            return Self.parseArtist(item)
        }
    }

    func setAlbumLike(uid: Int64, albumId: String, remove: Bool) async throws {
        guard uid > 0 else { throw YMAPIError.unauthorized }
        let action = remove ? "remove" : "add-multiple"
        let body = "album-ids=\(YMURLHelper.encodeQueryComponent(albumId))"
        let status = try await postFormStatus(path: "/users/\(uid)/likes/albums/\(action)", bodyString: body)
        guard status < 300 else {
            throw YMAPIError.httpStatus(status, "Не удалось обновить лайк альбома")
        }
    }

    func setArtistLike(uid: Int64, artistId: String, remove: Bool) async throws {
        guard uid > 0 else { throw YMAPIError.unauthorized }
        let action = remove ? "remove" : "add-multiple"
        let body = "artist-ids=\(YMURLHelper.encodeQueryComponent(artistId))"
        let status = try await postFormStatus(path: "/users/\(uid)/likes/artists/\(action)", bodyString: body)
        guard status < 300 else {
            throw YMAPIError.httpStatus(status, "Не удалось обновить подписку на артиста")
        }
    }

    // MARK: - Search & Catalog

    func search(query: String) async throws -> YMSearchResult {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        let encoded = YMURLHelper.encodeQueryComponent(trimmed)
        let result = try await getResult(path: "/search?text=\(encoded)&type=all&page=0&nocorrect=false")

        let tracks = (result["tracks"]?["results"]?.arrayValue ?? [])
            .compactMap(Self.parseTrack)

        let albums = (result["albums"]?["results"]?.arrayValue ?? [])
            .prefix(15)
            .compactMap(Self.parseAlbumBrief)

        let artists = (result["artists"]?["results"]?.arrayValue ?? [])
            .prefix(15)
            .compactMap(Self.parseArtist)

        let playlists = (result["playlists"]?["results"]?.arrayValue ?? [])
            .prefix(15)
            .compactMap { Self.parsePlaylist($0, fallbackUid: 0) }

        return YMSearchResult(
            tracks: tracks,
            albums: Array(albums),
            artists: Array(artists),
            playlists: Array(playlists)
        )
    }

    func searchSuggest(part: String) async throws -> [String] {
        let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let result = try await getResult(path: "/search/suggest?part=\(YMURLHelper.encodeQueryComponent(trimmed))")
        var suggestions: [String] = []
        if let best = result["best"]?["text"]?.strictString {
            suggestions.append(best)
        }
        for item in result["suggestions"]?.arrayValue ?? [] {
            if let str = item.strictString {
                suggestions.append(str)
            } else if let str = item["text"]?.strictString {
                suggestions.append(str)
            }
        }
        var seen: Set<String> = []
        return suggestions.filter { s in
            let cleaned = s.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { return false }
            return seen.insert(cleaned.lowercased()).inserted
        }.prefix(8).map { $0 }
    }

    func album(albumId: String) async throws -> YMAlbumDetail {
        let result = try await getResult(path: "/albums/\(albumId)/with-tracks")
        let title = result["title"]?.strictString ?? "Альбом"
        let coverURI = result["coverUri"]?.strictString ?? result.string(at: ["cover", "uri"])
        let artists = (result["artists"]?.arrayValue ?? []).compactMap(Self.parseArtist)

        var tracks: [YMTrack] = []
        for volume in result["volumes"]?.arrayValue ?? [] {
            for raw in volume.arrayValue ?? [] {
                if let parsed = Self.parseTrack(raw) {
                    tracks.append(parsed)
                }
            }
        }

        return YMAlbumDetail(
            id: albumId,
            title: title,
            coverURL: YMURLHelper.coverURL(from: coverURI, size: "600x600"),
            year: result["year"]?.intValue,
            genre: result["genre"]?.strictString,
            artists: artists,
            tracks: tracks
        )
    }

    func artist(artistId: String) async throws -> YMArtistDetail {
        let result = try await getResult(path: "/artists/\(artistId)/brief-info")
        let artistObj = result["artist"] ?? .null
        let name = artistObj["name"]?.strictString ?? "Артист"
        let coverURI = artistObj.string(at: ["cover", "uri"]) ?? artistObj["ogImage"]?.strictString
        let description = artistObj.string(at: ["description", "text"])
        let listeners = result["stats"]?["lastMonthListeners"]?.intValue
            ?? artistObj["ratings"]?["month"]?.intValue
        let listenersDelta = result["stats"]?["lastMonthListenersDelta"]?.intValue
        let likes = artistObj["likesCount"]?.intValue ?? result["stats"]?["likesCount"]?.intValue
        let tracksCount = artistObj["counts"]?["tracks"]?.intValue
        let albumsCount = artistObj["counts"]?["directAlbums"]?.intValue
        let genres = (artistObj["genres"]?.arrayValue ?? []).compactMap { $0.strictString }

        // Collect all high-res artist photos for the full-screen gallery viewer
        var coverImages: [String] = []
        var seenCoverURIs: Set<String> = []
        func appendCover(_ rawURI: String?) {
            guard let rawURI, !rawURI.isEmpty, seenCoverURIs.insert(rawURI).inserted,
                  let full = YMURLHelper.coverURL(from: rawURI, size: "1000x1000") else { return }
            coverImages.append(full)
        }
        appendCover(coverURI)
        for item in result["allCovers"]?.arrayValue ?? [] {
            appendCover(item["uri"]?.strictString)
        }
        for item in artistObj["covers"]?.arrayValue ?? [] {
            appendCover(item["uri"]?.strictString)
        }

        // Parse official links & social networks
        var links: [YMArtistLink] = []
        var seenHrefs: Set<String> = []
        for rawLink in artistObj["links"]?.arrayValue ?? [] {
            guard let href = rawLink["href"]?.strictString, !href.isEmpty,
                  seenHrefs.insert(href).inserted else { continue }
            let linkTitle = rawLink["title"]?.strictString
                ?? rawLink["socialNetwork"]?.strictString
                ?? rawLink["type"]?.strictString
                ?? "Ссылка"
            links.append(YMArtistLink(
                title: linkTitle,
                href: href,
                type: rawLink["type"]?.strictString,
                socialNetwork: rawLink["socialNetwork"]?.strictString
            ))
        }

        let popularTracks = (result["popularTracks"]?.arrayValue ?? [])
            .prefix(30)
            .compactMap(Self.parseTrack)

        var albums: [YMAlbumBrief] = []
        var seenAlbumIds: Set<String> = []
        var labels: [String] = []
        var seenLabels: Set<String> = []

        for key in ["albums", "alsoAlbums"] {
            for raw in result[key]?.arrayValue ?? [] {
                if let brief = Self.parseAlbumBrief(raw), seenAlbumIds.insert(brief.id).inserted {
                    albums.append(brief)
                }
                for rawLabel in raw["labels"]?.arrayValue ?? [] {
                    let labelName = (rawLabel.strictString ?? rawLabel["name"]?.strictString ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !labelName.isEmpty && seenLabels.insert(labelName.lowercased()).inserted {
                        labels.append(labelName)
                    }
                }
            }
        }

        let similarArtists = (result["similarArtists"]?.arrayValue ?? [])
            .prefix(16)
            .compactMap(Self.parseArtist)

        return YMArtistDetail(
            id: artistId,
            name: name,
            coverURL: YMURLHelper.coverURL(from: coverURI, size: "600x600"),
            coverImages: coverImages,
            description: description,
            listeners: listeners,
            listenersDelta: listenersDelta,
            likes: likes,
            tracksCount: tracksCount,
            albumsCount: albumsCount,
            genres: genres,
            labels: labels,
            links: links,
            popularTracks: Array(popularTracks),
            albums: albums,
            similarArtists: Array(similarArtists)
        )
    }

    struct YMArtistTracksPage: Sendable {
        let tracks: [YMTrack]
        let total: Int
        let page: Int
        let perPage: Int

        var hasMore: Bool {
            if total > 0 {
                return (page + 1) * max(1, perPage) < total
            }
            return tracks.count >= perPage
        }
    }

    func artistTracks(artistId: String, page: Int = 0, pageSize: Int = 50) async throws -> YMArtistTracksPage {
        let result = try await getResult(path: "/artists/\(artistId)/tracks?page=\(page)&page-size=\(pageSize)")
        let tracks = (result["tracks"]?.arrayValue ?? []).compactMap(Self.parseTrack)
        let pager = result["pager"]
        let total = Int(pager?["total"]?.intValue ?? 0)
        let perPage = Int(pager?["perPage"]?.intValue ?? pager?["per_page"]?.intValue ?? Int64(pageSize))
        let respPage = Int(pager?["page"]?.intValue ?? Int64(page))
        return YMArtistTracksPage(
            tracks: tracks,
            total: total,
            page: respPage,
            perPage: max(1, perPage)
        )
    }

    func track(trackId: String) async throws -> YMTrack {
        let list = try await tracks(ids: [trackId])
        guard let first = list.first else {
            throw YMAPIError.emptyResult("Трек не найден")
        }
        return first
    }

    func similarTracks(trackId: String) async throws -> [YMTrack] {
        let result = try await getResult(path: "/tracks/\(trackId)/similar")
        let items = result["similarTracks"]?.arrayValue ?? []
        return items.compactMap(Self.parseTrack)
    }

    func trackInfo(trackId: String) async throws -> YMTrackInfo {
        let result = try await getResult(path: "/tracks?track-ids=\(YMURLHelper.encodeQueryComponent(trackId))")
        guard let item = result.arrayValue?.first else {
            throw YMAPIError.emptyResult("Информация о треке недоступна")
        }

        func cleanText(_ val: JSONValue?) -> String? {
            guard let s = val?.strictString?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
            return s
        }

        func extractNames(_ val: JSONValue?) -> [String] {
            (val?.arrayValue ?? []).compactMap { entry -> String? in
                if let s = cleanText(entry) { return s }
                return cleanText(entry["name"])
            }
        }

        func splitPeople(_ raw: String?) -> [String] {
            guard let raw else { return [] }
            return raw
                .components(separatedBy: CharacterSet(charactersIn: ",;"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }

        func majorName(_ val: JSONValue?) -> String? {
            guard let raw = cleanText(val?["name"]) else { return nil }
            let upper = raw.uppercased()
            if ["UNKNOWN", "NO_MAJOR", "NOMAJOR", "NONE", "OTHER", "-"].contains(upper) { return nil }
            switch upper {
            case "WARNER": return "Warner Music"
            case "UNIVERSAL": return "Universal Music"
            case "SONY": return "Sony Music"
            case "BELIEVE": return "Believe"
            case "MERLIN": return "Merlin"
            case "ORCHARD": return "The Orchard"
            case "FRESHTUNES": return "FreshTunes"
            case "DISTROKID": return "DistroKid"
            case "NATIONAL": return "Национальное музыкальное издательство"
            default: return raw
            }
        }

        let meta = item["metaData"]
        let album = item["albums"]?.arrayValue?.first
        var releaseDate = cleanText(item["releaseDate"])
            ?? cleanText(album?["releaseDate"])
            ?? cleanText(album?["originalReleaseDate"])
        var source = majorName(item["major"]) ?? majorName(album?["major"])
        var labels = extractNames(item["labels"])
        if labels.isEmpty {
            labels = extractNames(album?["labels"])
        }

        if (labels.isEmpty || releaseDate == nil || source == nil),
           let albumId = album?["id"]?.stringValue, !albumId.isEmpty,
           let fullAlbum = try? await getResult(path: "/albums/\(albumId)") {
            if labels.isEmpty { labels = extractNames(fullAlbum["labels"]) }
            if releaseDate == nil {
                releaseDate = cleanText(fullAlbum["releaseDate"]) ?? cleanText(fullAlbum["originalReleaseDate"])
            }
            if source == nil {
                source = majorName(fullAlbum["major"])
            }
        }

        return YMTrackInfo(
            trackId: trackId,
            title: cleanText(item["title"]) ?? "Без названия",
            version: cleanText(item["version"]),
            label: labels.isEmpty ? nil : labels.joined(separator: ", "),
            source: source,
            artists: extractNames(item["artists"]),
            composers: splitPeople(cleanText(meta?["composer"])),
            lyricists: splitPeople(cleanText(meta?["lyricist"])),
            album: cleanText(album?["title"]) ?? cleanText(meta?["album"]),
            year: album?["year"]?.intValue,
            releaseDate: releaseDate,
            genre: cleanText(album?["genre"]),
            durationMs: item["durationMs"]?.intValue,
            explicit: cleanText(item["contentWarning"]) != nil
        )
    }

    // MARK: - Explore: Personalized New Releases & Trends (Chart)

    func newReleases() async throws -> [YMNewRelease] {
        var resultList: [YMNewRelease] = []
        var seenIds: Set<String> = []

        func appendRelease(_ item: YMNewRelease) {
            if seenIds.insert(item.id).inserted {
                resultList.append(item)
            }
        }

        // 1. Personalized new releases from user's /feed (favorite artists & taste events)
        if let feed = try? await getResult(path: "/feed") {
            var allEvents: [JSONValue] = []
            if let topEvents = feed["events"]?.arrayValue {
                allEvents.append(contentsOf: topEvents)
            }
            for day in feed["days"]?.arrayValue ?? [] {
                if let dayEvents = day["events"]?.arrayValue {
                    allEvents.append(contentsOf: dayEvents)
                }
            }
            for event in allEvents {
                let typeLower = (event["type"]?.strictString ?? "").lowercased()
                let isReleaseEvent = typeLower.contains("release") || typeLower.contains("album") || typeLower.contains("new")
                if let albums = event["albums"]?.arrayValue {
                    for raw in albums {
                        if let parsed = Self.parseNewRelease(raw, isPersonal: true) {
                            appendRelease(parsed)
                        }
                    }
                }
                if isReleaseEvent, let tracks = event["tracks"]?.arrayValue {
                    for rawTrack in tracks {
                        if let alb = rawTrack["albums"]?.arrayValue?.first,
                           let parsed = Self.parseNewRelease(alb, isPersonal: true) {
                            appendRelease(parsed)
                        }
                    }
                }
            }
        }

        // 2. Personalized landing3 new-releases block
        var fallbackIds: [String] = []
        if let landing = try? await getResult(path: "/landing3?blocks=new-releases") {
            for block in landing["blocks"]?.arrayValue ?? [] {
                for entity in block["entities"]?.arrayValue ?? [] {
                    let data = entity["data"] ?? entity
                    let albumObj = data["album"] ?? data
                    if let parsed = Self.parseNewRelease(albumObj, isPersonal: false) {
                        appendRelease(parsed)
                    } else if let id = albumObj["id"]?.stringValue, !id.isEmpty {
                        fallbackIds.append(id)
                    }
                }
            }
        }

        // 3. Direct /landing3/new-releases endpoint (often returns array of album IDs)
        if resultList.count < 16, let direct = try? await getResult(path: "/landing3/new-releases") {
            for raw in direct["newReleases"]?.arrayValue ?? [] {
                if let parsed = Self.parseNewRelease(raw, isPersonal: false), raw["title"]?.strictString != nil {
                    appendRelease(parsed)
                } else if let id = raw.stringValue, !id.isEmpty {
                    fallbackIds.append(id)
                } else if let id = raw["id"]?.stringValue, !id.isEmpty {
                    fallbackIds.append(id)
                }
            }
        }

        // 4. Hydrate any bare album IDs in a single /albums batch request
        let missingIds = fallbackIds.filter { !seenIds.contains($0) }.prefix(36)
        if !missingIds.isEmpty {
            let joined = missingIds.joined(separator: ",")
            if let full = try? await getResult(path: "/albums?album-ids=\(YMURLHelper.encodeQueryComponent(joined))") {
                for raw in full.arrayValue ?? [] {
                    if let parsed = Self.parseNewRelease(raw, isPersonal: false) {
                        appendRelease(parsed)
                    }
                }
            }
        }

        return resultList
    }

    func chart(region: YMChartRegion = .russia) async throws -> [YMChartTrackItem] {
        let result = try await getResult(path: region.apiPath)
        let chartObj = result["chart"] ?? result
        let rawTracks = chartObj["tracks"]?.arrayValue ?? []
        var items: [YMChartTrackItem] = []
        items.reserveCapacity(rawTracks.count)

        for (idx, wrap) in rawTracks.enumerated() {
            guard let trackObj = wrap["track"], let track = Self.parseTrack(trackObj) else { continue }
            let meta = wrap["chart"]
            let pos = Int(meta?["position"]?.intValue ?? Int64(idx + 1))
            let progress = meta?["progress"]?.strictString ?? "same"
            let shift = Int(meta?["shift"]?.intValue ?? 0)
            let listeners = meta?["listeners"]?.intValue
            items.append(YMChartTrackItem(
                position: pos,
                progress: progress,
                shift: shift,
                listeners: listeners,
                track: track
            ))
        }
        return items
    }

    static func parseNewRelease(_ v: JSONValue, isPersonal: Bool) -> YMNewRelease? {
        guard let id = v["id"]?.stringValue, !id.isEmpty else { return nil }
        guard let title = v["title"]?.strictString, !title.isEmpty else { return nil }
        let coverURI = v["coverUri"]?.strictString ?? v.string(at: ["cover", "uri"])
        let artists = (v["artists"]?.arrayValue ?? [])
            .compactMap { $0["name"]?.strictString }
            .filter { !$0.isEmpty }
        let artistNames = artists.isEmpty ? "Исполнитель" : artists.joined(separator: ", ")
        return YMNewRelease(
            id: id,
            title: title,
            artistNames: artistNames,
            coverURL: YMURLHelper.coverURL(from: coverURI, size: "600x600"),
            year: v["year"]?.intValue,
            releaseDate: v["releaseDate"]?.strictString,
            releaseType: v["type"]?.strictString,
            isPersonal: isPersonal
        )
    }

    // MARK: - Defensive Parsing Helpers

    static func parseArtist(_ v: JSONValue) -> YMArtist? {
        guard let id = v["id"]?.stringValue, !id.isEmpty else { return nil }
        let name = v["name"]?.strictString ?? ""
        let uri = v.string(at: ["cover", "uri"]) ?? v["ogImage"]?.strictString
        return YMArtist(
            id: id,
            name: name,
            coverURL: YMURLHelper.coverURL(from: uri, size: "200x200")
        )
    }

    static func parseTrack(_ v: JSONValue) -> YMTrack? {
        guard let id = v["id"]?.stringValue, !id.isEmpty else { return nil }
        let title = v["title"]?.strictString ?? "Без названия"
        let artists = (v["artists"]?.arrayValue ?? []).compactMap(Self.parseArtist)
        let firstAlbum = v["albums"]?.arrayValue?.first
        let albumId = firstAlbum?["id"]?.stringValue
        let albumTitle = firstAlbum?["title"]?.strictString
        let coverURI = v["coverUri"]?.strictString ?? firstAlbum?["coverUri"]?.strictString

        return YMTrack(
            id: id,
            title: title,
            artists: artists,
            albumId: albumId,
            albumTitle: albumTitle,
            coverURL: YMURLHelper.coverURL(from: coverURI, size: "200x200"),
            coverURLLarge: YMURLHelper.coverURL(from: coverURI, size: "1000x1000"),
            durationMs: v["durationMs"]?.intValue,
            available: v["available"]?.boolValue ?? true
        )
    }

    static func parseAlbumBrief(_ v: JSONValue) -> YMAlbumBrief? {
        guard let id = v["id"]?.stringValue, !id.isEmpty else { return nil }
        let title = v["title"]?.strictString ?? "Альбом"
        let coverURI = v["coverUri"]?.strictString ?? v.string(at: ["cover", "uri"])
        let artists = (v["artists"]?.arrayValue ?? [])
            .compactMap { $0["name"]?.strictString }
            .filter { !$0.isEmpty }
        return YMAlbumBrief(
            id: id,
            title: title,
            coverURL: YMURLHelper.coverURL(from: coverURI, size: "400x400"),
            year: v["year"]?.intValue,
            artistNames: artists.isEmpty ? nil : artists.joined(separator: ", ")
        )
    }

    static func parsePlaylist(_ v: JSONValue, fallbackUid: Int64) -> YMPlaylist? {
        guard let kind = v["kind"]?.intValue else { return nil }
        let ownerUid = v["owner"]?["uid"]?.intValue ?? v["uid"]?.intValue ?? fallbackUid
        guard ownerUid > 0 else { return nil }
        let title = v["title"]?.strictString ?? "Плейлист"
        let trackCount = v["trackCount"]?.intValue ?? 0
        let coverURI = v.string(at: ["cover", "uri"])
            ?? v["cover"]?["itemsUri"]?.arrayValue?.first?.strictString
            ?? v["ogImage"]?.strictString
        let ownerName = v["owner"]?["name"]?.strictString ?? v["owner"]?["login"]?.strictString
        return YMPlaylist(
            kind: kind,
            ownerUid: ownerUid,
            title: title,
            trackCount: trackCount,
            coverURL: YMURLHelper.coverURL(from: coverURI, size: "400x400"),
            ownerName: ownerName
        )
    }

    private static func parseStationOptions(_ node: JSONValue?) -> [YMStationOption] {
        guard let items = node?["possibleValues"]?.arrayValue else { return [] }
        return items.compactMap { item in
            guard let val = item["value"]?.strictString, !val.isEmpty else { return nil }
            let name = item["name"]?.strictString ?? val
            return YMStationOption(value: val, name: name)
        }
    }
}
