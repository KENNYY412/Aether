import Foundation

actor GeniusAPIService {
    static let shared = GeniusAPIService()

    private static let apiBase = "https://api.genius.com"
    private static let siteBase = "https://genius.com/api"
    private static let userAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"

    private let session: URLSession
    private var songCache: [String: GeniusSongDetail] = [:]

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        self.session = URLSession(configuration: config)
    }

    func fetchSongForTrack(_ track: YMTrack, token: String) async throws -> GeniusSongDetail {
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedToken.isEmpty else {
            throw YMAPIError.missingToken
        }

        let cacheKey = track.baseId
        if let cached = songCache[cacheKey] {
            return cached
        }

        let artist = track.artists.first?.name ?? ""
        guard let songId = try await matchSong(token: trimmedToken, title: track.title, artist: artist) else {
            throw YMAPIError.emptyResult("Трек не найден на Genius.")
        }

        let detail = try await fetchSongDetail(token: trimmedToken, songId: songId)
        songCache[cacheKey] = detail
        return detail
    }

    func clearCache() {
        songCache.removeAll()
    }

    // MARK: - Search & Match

    private func matchSong(token: String, title: String, artist: String) async throws -> Int64? {
        let query = "\(title) \(artist)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        let encoded = Self.encodeQuery(query)
        let body = try await getAPI(token: token, path: "/search?q=\(encoded)")
        let hitsRaw = body["hits"]?.arrayValue ?? []

        let hits: [GeniusHit] = hitsRaw.compactMap { item in
            let type = item["type"]?.strictString ?? "song"
            guard type == "song", let res = item["result"] else { return nil }
            guard let id = res["id"]?.intValue, let hitTitle = res["title"]?.strictString else { return nil }
            let hitArtist = res["artist_names"]?.strictString
                ?? res["primary_artist"]?["name"]?.strictString
                ?? ""
            return GeniusHit(
                id: id,
                title: hitTitle,
                fullTitle: res["full_title"]?.strictString ?? hitTitle,
                artist: hitArtist,
                url: res["url"]?.strictString ?? "",
                artURL: res["song_art_image_thumbnail_url"]?.strictString ?? res["song_art_image_url"]?.strictString
            )
        }

        var best: (score: Int, id: Int64)?
        for hit in hits {
            let pts = Self.score(hit: hit, title: title, artist: artist)
            guard pts >= 3 else { continue }
            if best == nil || pts > best!.score {
                best = (pts, hit.id)
            }
        }
        return best?.id ?? hits.first?.id
    }

    // MARK: - Song Details + Annotations + Lyrics HTML

    private func fetchSongDetail(token: String, songId: Int64) async throws -> GeniusSongDetail {
        let payload = try await getAPI(token: token, path: "/songs/\(songId)?text_format=plain,html")
        guard let song = payload["song"] else {
            throw YMAPIError.emptyResult("Genius вернул пустой ответ по треку.")
        }

        let url = song["url"]?.strictString ?? ""
        let lyricsLines: [String]
        if !url.isEmpty, let html = try? await fetchHTML(urlString: url) {
            lyricsLines = Self.extractLyrics(from: html)
        } else {
            lyricsLines = []
        }

        var quotes = await fetchReferentsAPI(token: token, songId: songId)
        if quotes.isEmpty {
            quotes = await fetchReferentsSite(songId: songId)
        }
        quotes.sort { a, b in
            if a.pinned != b.pinned { return a.pinned }
            if a.verified != b.verified { return a.verified }
            return a.votes > b.votes
        }
        if quotes.count > 40 {
            quotes = Array(quotes.prefix(40))
        }

        let primary = song["primary_artist"] ?? .null
        let album = song["album"] ?? .null
        let rawDesc = Self.extractRichText(song["description"])
        let cleanDesc = (rawDesc == "?") ? nil : rawDesc

        return GeniusSongDetail(
            id: songId,
            title: song["title"]?.strictString ?? "",
            fullTitle: song["full_title"]?.strictString ?? "",
            artist: song["artist_names"]?.strictString ?? primary["name"]?.strictString ?? "",
            url: url,
            artURL: song["song_art_image_url"]?.strictString
                ?? song["song_art_image_thumbnail_url"]?.strictString
                ?? song["header_image_url"]?.strictString,
            albumName: album["name"]?.strictString,
            releaseDate: song["release_date_for_display"]?.strictString ?? song["release_date"]?.strictString,
            description: cleanDesc,
            credits: Self.parseCredits(song: song),
            lyricsLines: lyricsLines,
            quotes: quotes,
            quotesNotice: quotes.isEmpty ? "На Genius у этого трека пока нет аннотаций." : nil
        )
    }

    private func fetchReferentsAPI(token: String, songId: Int64) async -> [GeniusQuote] {
        let path = "/referents?song_id=\(songId)&text_format=plain,html&per_page=50&page=1"
        guard let body = try? await getAPI(token: token, path: path),
              let list = body["referents"]?.arrayValue else {
            return []
        }
        return Self.parseQuotes(from: list)
    }

    private func fetchReferentsSite(songId: Int64) async -> [GeniusQuote] {
        guard let url = URL(string: "\(Self.siteBase)/referents?song_id=\(songId)&text_format=plain,html&per_page=50&page=1") else {
            return []
        }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let root = try? JSONDecoder().decode(JSONValue.self, from: data) else {
            return []
        }
        let body = root["response"] ?? root
        let list = body["referents"]?.arrayValue ?? []
        return Self.parseQuotes(from: list)
    }

    // MARK: - HTTP

    private func getAPI(token: String, path: String) async throws -> JSONValue {
        guard let url = URL(string: "\(Self.apiBase)\(path)") else {
            throw YMAPIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw YMAPIError.network("Genius не ответил")
        }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw YMAPIError.httpStatus(http.statusCode, "Genius не принял токен. Проверьте Client Access Token в Настройках.")
        }
        if http.statusCode == 429 {
            throw YMAPIError.httpStatus(429, "Слишком много запросов к Genius. Подождите немного.")
        }
        guard (200..<300).contains(http.statusCode) else {
            throw YMAPIError.httpStatus(http.statusCode, "Ошибка Genius")
        }

        let root = try JSONDecoder().decode(JSONValue.self, from: data)
        return root["response"] ?? root
    }

    private func fetchHTML(urlString: String) async throws -> String {
        guard let url = URL(string: urlString) else { throw YMAPIError.invalidURL }
        var request = URLRequest(url: url)
        request.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        request.setValue("ru,en-US;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) else {
            throw YMAPIError.emptyResult("Не удалось загрузить страницу Genius")
        }
        return html
    }

    // MARK: - Parsing Helpers (ported from mashiro genius/search.rs, parse.rs, lyrics.rs)

    private static func parseQuotes(from referents: [JSONValue]) -> [GeniusQuote] {
        var out: [GeniusQuote] = []
        var seen: Set<Int64> = []
        for ref in referents {
            let fragment = ref["fragment"]?.strictString?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            for ann in ref["annotations"]?.arrayValue ?? [] {
                guard let text = extractRichText(ann["body"]), !text.isEmpty else { continue }
                let id = ann["id"]?.intValue ?? Int64(out.count + 1)
                guard seen.insert(id).inserted else { continue }
                let author = ann["authors"]?.arrayValue?.first?["user"]?["name"]?.strictString
                    ?? ann["authors"]?.arrayValue?.first?["user"]?["login"]?.strictString
                out.append(GeniusQuote(
                    id: id,
                    fragment: fragment,
                    text: text,
                    votes: ann["votes_total"]?.intValue ?? 0,
                    verified: ann["verified"]?.boolValue ?? false,
                    pinned: ann["pinned"]?.boolValue ?? false,
                    authorName: author
                ))
            }
        }
        return out
    }

    private static func parseCredits(song: JSONValue) -> [GeniusPerson] {
        var out: [GeniusPerson] = []
        var seen: Set<String> = []

        func addPerson(_ node: JSONValue, role: String) {
            guard let name = node["name"]?.strictString?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !name.isEmpty else { return }
            let dedupe = "\(role):\(name)"
            guard seen.insert(dedupe).inserted else { return }
            out.append(GeniusPerson(
                id: dedupe,
                name: name,
                role: role,
                imageURL: node["image_url"]?.strictString
            ))
        }

        func collect(key: String, role: String) {
            for item in song[key]?.arrayValue ?? [] {
                addPerson(item, role: role)
            }
        }

        collect(key: "producer_artists", role: "Продюсер")
        collect(key: "writer_artists", role: "Автор")
        collect(key: "featured_artists", role: "Участвует")

        for item in song["custom_performances"]?.arrayValue ?? [] {
            let role = item["label"]?.strictString ?? "Участник"
            for artist in item["artists"]?.arrayValue ?? [] {
                addPerson(artist, role: role)
            }
        }

        if let primary = song["primary_artist"] {
            addPerson(primary, role: "Исполнитель")
        }

        return out
    }

    private static func extractRichText(_ node: JSONValue?) -> String? {
        guard let node else { return nil }
        if let plain = node["plain"]?.strictString?.trimmingCharacters(in: .whitespacesAndNewlines), !plain.isEmpty {
            return plain
        }
        if let html = node["html"]?.strictString {
            let stripped = stripHTMLTags(html).trimmingCharacters(in: .whitespacesAndNewlines)
            if !stripped.isEmpty { return stripped }
        }
        if let direct = node.strictString?.trimmingCharacters(in: .whitespacesAndNewlines), !direct.isEmpty {
            return direct
        }
        return nil
    }

    private static func extractLyrics(from html: String) -> [String] {
        let needles = [
            "data-lyrics-container=\"true\"",
            "data-lyrics-container='true'",
            "class=\"lyrics\"",
            "class=\"Lyrics__Container"
        ]
        var blocks: [String] = []
        for needle in needles {
            blocks = divBlocks(in: html, matching: needle)
            if !blocks.isEmpty { break }
        }
        guard !blocks.isEmpty else { return [] }

        var rawLines: [String] = []
        for block in blocks {
            if !rawLines.isEmpty { rawLines.append("") }
            let text = stripHTMLTags(block)
            rawLines.append(contentsOf: text.components(separatedBy: .newlines).map {
                $0.trimmingCharacters(in: .whitespaces)
            })
        }

        // Remove Genius chrome lines
        let filtered = rawLines.filter { line in
            let lower = line.lowercased()
            if lower == "embed" || lower == "you might also like" || lower == "copy link" || lower == "read more" {
                return false
            }
            if lower.hasSuffix("contributors") || lower.hasSuffix("contributor") || lower.hasSuffix(" lyrics") {
                return false
            }
            return true
        }

        // Collapse multiple blank lines
        var tidy: [String] = []
        for line in filtered {
            if line.isEmpty && (tidy.last?.isEmpty ?? true) { continue }
            tidy.append(line)
        }
        while tidy.last?.isEmpty == true {
            tidy.removeLast()
        }
        return tidy
    }

    private static func divBlocks(in html: String, matching needle: String) -> [String] {
        var results: [String] = []
        var searchStart = html.startIndex

        while let foundRange = html.range(of: needle, range: searchStart..<html.endIndex) {
            guard let tagClose = html[foundRange.lowerBound...].firstIndex(of: ">") else { break }
            let contentStart = html.index(after: tagClose)
            var depth = 1
            var cursor = contentStart
            var contentEnd = contentStart

            while cursor < html.endIndex {
                if html[cursor...].hasPrefix("<div") {
                    depth += 1
                    cursor = html.index(cursor, offsetBy: 4, limitedBy: html.endIndex) ?? html.endIndex
                } else if html[cursor...].hasPrefix("</div>") {
                    depth -= 1
                    if depth == 0 {
                        contentEnd = cursor
                        break
                    }
                    cursor = html.index(cursor, offsetBy: 6, limitedBy: html.endIndex) ?? html.endIndex
                } else {
                    cursor = html.index(after: cursor)
                }
            }

            if contentEnd > contentStart {
                results.append(String(html[contentStart..<contentEnd]))
                searchStart = contentEnd
            } else {
                searchStart = contentStart
            }
        }
        return results
    }

    private static func stripHTMLTags(_ html: String) -> String {
        let normalized = html
            .replacingOccurrences(of: "<br/>", with: "\n")
            .replacingOccurrences(of: "<br />", with: "\n")
            .replacingOccurrences(of: "<br>", with: "\n")
            .replacingOccurrences(of: "</p>", with: "\n")
            .replacingOccurrences(of: "</div>", with: "\n")
            .replacingOccurrences(of: "</li>", with: "\n")

        var output = ""
        output.reserveCapacity(normalized.count)
        var insideTag = false
        for ch in normalized {
            if ch == "<" {
                insideTag = true
            } else if ch == ">" {
                insideTag = false
            } else if !insideTag {
                output.append(ch)
            }
        }
        return decodeEntities(output)
    }

    private static func decodeEntities(_ str: String) -> String {
        str
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#34;", with: "\"")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&hellip;", with: "...")
            .replacingOccurrences(of: "&mdash;", with: "-")
            .replacingOccurrences(of: "&ndash;", with: "-")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func norm(_ value: String) -> String {
        var out = ""
        var gap = false
        for ch in value.lowercased() {
            let mapped: Character = (ch == "ё") ? "е" : ch
            if mapped.isLetter || mapped.isNumber {
                if gap && !out.isEmpty { out.append(" ") }
                gap = false
                out.append(mapped)
            } else {
                gap = true
            }
        }
        return out
    }

    private static func core(_ value: String) -> String {
        var plain = ""
        var depth = 0
        for ch in value {
            if ch == "(" || ch == "[" || ch == "{" {
                depth += 1
            } else if ch == ")" || ch == "]" || ch == "}" {
                depth = max(0, depth - 1)
            } else if depth == 0 {
                plain.append(ch)
            }
        }
        var lower = plain.lowercased()
        for marker in [" feat.", " feat ", " ft.", " ft ", " prod.", " prod ", " with ", " совместно "] {
            if let range = lower.range(of: marker) {
                lower = String(lower[..<range.lowerBound])
            }
        }
        return norm(lower)
    }

    private static func score(hit: GeniusHit, title: String, artist: String) -> Int {
        let wantTitle = core(title)
        let wantArtist = norm(artist)
        let gotTitle = core(hit.title)
        let gotArtist = norm(hit.artist)

        var points = 0
        if !wantTitle.isEmpty && !gotTitle.isEmpty {
            if gotTitle == wantTitle {
                points += 3
            } else if gotTitle.contains(wantTitle) || wantTitle.contains(gotTitle) {
                points += 2
            }
        }
        if !wantArtist.isEmpty && !gotArtist.isEmpty {
            if gotArtist == wantArtist {
                points += 2
            } else if gotArtist.contains(wantArtist) || wantArtist.contains(gotArtist) {
                points += 1
            }
        }
        return points
    }

    private static func encodeQuery(_ value: String) -> String {
        YMURLHelper.encodeQueryComponent(value).replacingOccurrences(of: "%20", with: "+")
    }
}
