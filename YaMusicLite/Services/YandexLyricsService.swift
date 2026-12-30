import CryptoKit
import Foundation

enum LyricsSourcePreference: String, CaseIterable, Identifiable, Sendable {
    case auto = "Авто"
    case lrclib = "LRCLIB"
    case yandex = "Яндекс"
    case genius = "Genius"

    var id: String { rawValue }
}

actor YandexLyricsService {
    private static let lyricsSecret = "p93jhgh689SBReK6ghtw62"
    private let session: URLSession
    private var cache: [String: YMLyrics] = [:]

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 8
        self.session = URLSession(configuration: config)
    }

    func fetchLyrics(
        for track: YMTrack,
        token: String,
        source: LyricsSourcePreference = .auto,
        geniusToken: String? = nil
    ) async throws -> YMLyrics {
        let cacheKey = "\(track.id)::\(source.rawValue)"
        if let cached = cache[cacheKey] {
            return cached
        }

        switch source {
        case .auto:
            let result = try await fetchAuto(for: track, token: token, geniusToken: geniusToken)
            cache[cacheKey] = result
            return result

        case .yandex:
            guard !track.isExternal, !token.isEmpty else {
                throw YMAPIError.emptyResult("Для внешних треков текст из Яндекса недоступен. Выберите LRCLIB или Genius.")
            }
            if let yandex = await fetchYandexAny(trackId: track.baseId, token: token) {
                cache[cacheKey] = yandex
                return yandex
            }
            throw YMAPIError.emptyResult("На Яндекс Музыке текст для этого трека не найден.")

        case .lrclib:
            if let lrclib = await fetchLRCLIB(track: track) {
                cache[cacheKey] = lrclib
                return lrclib
            }
            throw YMAPIError.emptyResult("В базе LRCLIB текст для этого трека не найден.")

        case .genius:
            guard let geniusToken, !geniusToken.isEmpty else {
                throw YMAPIError.emptyResult("Добавьте Genius Client Access Token в Настройках, чтобы брать текст с Genius.")
            }
            let song = try await GeniusAPIService.shared.fetchSongForTrack(track, token: geniusToken)
            guard !song.lyricsLines.isEmpty else {
                throw YMAPIError.emptyResult("Не удалось извлечь текст со страницы Genius.")
            }
            let lines = song.lyricsLines.enumerated().map { idx, text in
                YMLyricsLine(id: idx, timeMs: 0, text: text)
            }
            let lyrics = YMLyrics(
                trackId: track.id,
                synced: false,
                lines: lines,
                writers: song.credits.filter {
                    let r = $0.role.lowercased()
                    return r.contains("writer") || r.contains("автор")
                }.map { $0.name },
                sourceLabel: "Genius"
            )
            cache[cacheKey] = lyrics
            return lyrics
        }
    }

    private func fetchAuto(for track: YMTrack, token: String, geniusToken: String?) async throws -> YMLyrics {
        // 1. Official Yandex synced LRC (only for Yandex catalog tracks)
        if !track.isExternal, !token.isEmpty {
            let baseId = track.baseId
            let ts = Int64(Date().timeIntervalSince1970)
            let sign = Self.lyricsSign(trackId: baseId, ts: ts)
            if let yandexLRC = try? await fetchYandexLyrics(trackId: baseId, ts: ts, sign: sign, format: "LRC", token: token) {
                return yandexLRC
            }
        }

        // 2. Fallback to LRCLIB (prefer synced)
        var plainFallback: YMLyrics?
        if let lrclib = await fetchLRCLIB(track: track) {
            if lrclib.synced {
                return lrclib
            }
            plainFallback = lrclib
        }

        // 3. Official Yandex plain text & supplement
        if !track.isExternal, !token.isEmpty {
            let baseId = track.baseId
            let ts = Int64(Date().timeIntervalSince1970)
            let sign = Self.lyricsSign(trackId: baseId, ts: ts)
            if let yandexText = try? await fetchYandexLyrics(trackId: baseId, ts: ts, sign: sign, format: "TEXT", token: token) {
                return yandexText
            }
            if let supplement = try? await fetchSupplementLyrics(trackId: baseId, token: token) {
                return supplement
            }
        }

        if let plainFallback {
            return plainFallback
        }

        // 4. Optional Genius fallback if user configured token
        if let geniusToken, !geniusToken.isEmpty,
           let song = try? await GeniusAPIService.shared.fetchSongForTrack(track, token: geniusToken),
           !song.lyricsLines.isEmpty {
            let lines = song.lyricsLines.enumerated().map { idx, text in
                YMLyricsLine(id: idx, timeMs: 0, text: text)
            }
            return YMLyrics(
                trackId: track.id,
                synced: false,
                lines: lines,
                writers: [],
                sourceLabel: "Genius"
            )
        }

        throw YMAPIError.emptyResult("Для этого трека текст пока не найден.")
    }

    private func fetchYandexAny(trackId: String, token: String) async -> YMLyrics? {
        let ts = Int64(Date().timeIntervalSince1970)
        let sign = Self.lyricsSign(trackId: trackId, ts: ts)
        if let lrc = try? await fetchYandexLyrics(trackId: trackId, ts: ts, sign: sign, format: "LRC", token: token) {
            return lrc
        }
        if let text = try? await fetchYandexLyrics(trackId: trackId, ts: ts, sign: sign, format: "TEXT", token: token) {
            return text
        }
        return try? await fetchSupplementLyrics(trackId: trackId, token: token)
    }

    private static func lyricsSign(trackId: String, ts: Int64) -> String {
        let key = SymmetricKey(data: Data(Self.lyricsSecret.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data("\(trackId)\(ts)".utf8), using: key)
        return Data(mac).base64EncodedString().trimmingCharacters(in: CharacterSet(charactersIn: "="))
    }

    private func fetchYandexLyrics(
        trackId: String,
        ts: Int64,
        sign: String,
        format: String,
        token: String
    ) async throws -> YMLyrics {
        let encodedSign = YMURLHelper.encodeQueryComponent(sign)
        guard let url = URL(string: "\(YandexAPIClient.baseURL)/tracks/\(trackId)/lyrics?format=\(format)&timeStamp=\(ts)&sign=\(encodedSign)") else {
            throw YMAPIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(YandexAPIClient.musicClientHeader, forHTTPHeaderField: "X-Yandex-Music-Client")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ru", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw YMAPIError.emptyResult("Нет текста")
        }
        let root = try JSONDecoder().decode(JSONValue.self, from: data)
        let result = root["result"] ?? .null

        let rawText: String
        if let downloadURLStr = result["downloadUrl"]?.strictString, let dlURL = URL(string: downloadURLStr) {
            let (lrcData, dlResp) = try await session.data(from: dlURL)
            guard let dlHTTP = dlResp as? HTTPURLResponse, (200..<300).contains(dlHTTP.statusCode),
                  let text = String(data: lrcData, encoding: .utf8) else {
                throw YMAPIError.emptyResult("Не удалось скачать текст")
            }
            rawText = text
        } else if let inline = result["lyrics"]?["fullLyrics"]?.strictString
                    ?? result["lyrics"]?["lyrics"]?.strictString
                    ?? result["lyrics"]?["text"]?.strictString {
            rawText = inline
        } else {
            throw YMAPIError.emptyResult("Нет текста")
        }

        let writers = (result["writers"]?.arrayValue ?? []).compactMap { $0.strictString }
        let lines = LRCParser.parse(rawText)
        guard !lines.isEmpty else {
            throw YMAPIError.emptyResult("Пустой текст")
        }
        let synced = lines.contains { $0.timeMs > 0 }
        return YMLyrics(
            trackId: trackId,
            synced: synced,
            lines: lines,
            writers: writers,
            sourceLabel: "Яндекс Музыка"
        )
    }

    private func fetchSupplementLyrics(trackId: String, token: String) async throws -> YMLyrics {
        guard let url = URL(string: "\(YandexAPIClient.baseURL)/tracks/\(trackId)/supplement") else {
            throw YMAPIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(YandexAPIClient.musicClientHeader, forHTTPHeaderField: "X-Yandex-Music-Client")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw YMAPIError.emptyResult("Нет supplement")
        }
        let root = try JSONDecoder().decode(JSONValue.self, from: data)
        let node = root["result"]?["lyrics"] ?? .null
        let text = node["fullLyrics"]?.strictString
            ?? node["lyrics"]?.strictString
            ?? node["text"]?.strictString
            ?? ""
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw YMAPIError.emptyResult("Пустой текст") }

        let writers = (node["textAuthor"]?.strictString ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        let lines = LRCParser.parse(trimmed)
        return YMLyrics(
            trackId: trackId,
            synced: lines.contains { $0.timeMs > 0 },
            lines: lines,
            writers: writers,
            sourceLabel: "Яндекс Музыка"
        )
    }

    private func fetchLRCLIB(track: YMTrack) async -> YMLyrics? {
        let artist = track.artists.first?.name ?? ""
        let title = track.title
        guard !artist.isEmpty, !title.isEmpty else { return nil }
        let durationSec = max(0, Int((track.durationMs ?? 0) / 1000))

        func extractText(_ node: JSONValue) -> (String, Bool)? {
            if let synced = node["syncedLyrics"]?.strictString?.trimmingCharacters(in: .whitespacesAndNewlines), !synced.isEmpty {
                return (synced, true)
            }
            if let plain = node["plainLyrics"]?.strictString?.trimmingCharacters(in: .whitespacesAndNewlines), !plain.isEmpty {
                return (plain, false)
            }
            return nil
        }

        let exactURLStr = "https://lrclib.net/api/get?artist_name=\(YMURLHelper.encodeQueryComponent(artist))&track_name=\(YMURLHelper.encodeQueryComponent(title))&duration=\(durationSec)"
        if let json = await lrclibJSON(urlString: exactURLStr), let (text, _) = extractText(json) {
            let lines = LRCParser.parse(text)
            if !lines.isEmpty {
                return YMLyrics(
                    trackId: track.id,
                    synced: lines.contains { $0.timeMs > 0 },
                    lines: lines,
                    writers: [],
                    sourceLabel: "LRCLIB"
                )
            }
        }

        let searchURLStr = "https://lrclib.net/api/search?artist_name=\(YMURLHelper.encodeQueryComponent(artist))&track_name=\(YMURLHelper.encodeQueryComponent(title))"
        if let list = await lrclibJSON(urlString: searchURLStr)?.arrayValue {
            var best: (delta: Int, synced: Bool, text: String)?
            for item in list {
                guard let (text, synced) = extractText(item) else { continue }
                let itemDur = Int((item["duration"]?.doubleValue ?? 0).rounded())
                let delta = abs(itemDur - durationSec)
                if let current = best {
                    let isBetter = (synced && !current.synced) || (synced == current.synced && delta < current.delta)
                    if isBetter {
                        best = (delta, synced, text)
                    }
                } else {
                    best = (delta, synced, text)
                }
            }
            if let best {
                let lines = LRCParser.parse(best.text)
                if !lines.isEmpty {
                    return YMLyrics(
                        trackId: track.id,
                        synced: lines.contains { $0.timeMs > 0 },
                        lines: lines,
                        writers: [],
                        sourceLabel: "LRCLIB"
                    )
                }
            }
        }

        return nil
    }

    private func lrclibJSON(urlString: String) async -> JSONValue? {
        guard let url = URL(string: urlString) else { return nil }
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Aether/1.0 (iOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            return nil
        }
        return try? JSONDecoder().decode(JSONValue.self, from: data)
    }
}
