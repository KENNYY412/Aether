import CryptoKit
import Foundation

actor YandexStreamService {
    private static let signSalt = "XGRlBW9FXlekgbPrRHuSiA"
    private static let fileInfoSecret = "kzqU4XhfCaY6B6JTHODeq5"
    private static let desktopClients = [
        "YandexMusicDesktopAppWindows/5.60.2",
        "YandexMusicDesktopAppWindows/5.13.2"
    ]
    private static let probeCodecs = [
        "flac-mp4,flac",
        "flac",
        "flac,aac,he-aac,mp3"
    ]
    private static let cacheTTL: TimeInterval = 240

    private struct CachedEntry {
        let info: YMStreamInfo
        let savedAt: Date
    }

    private var cache: [String: CachedEntry] = [:]
    private var bestProbeIndex: Int?
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        self.session = URLSession(configuration: config)
    }

    func clearCache() {
        cache.removeAll()
    }

    func resolveStream(
        trackId: String,
        quality: YMAudioQuality,
        token: String,
        censorBypassEnabled: Bool
    ) async throws -> YMStreamInfo {
        if censorBypassEnabled {
            let prefersOrig = await CensorBypassService.shared.prefersOriginal(for: trackId)
            if !prefersOrig, let replacementURL = await CensorBypassService.shared.replacementURL(for: trackId) {
                return YMStreamInfo(
                    trackId: trackId,
                    url: replacementURL,
                    codec: "mp3",
                    bitrate: 320,
                    source: "FckCensorData",
                    isCensorReplaced: true
                )
            }
        }

        let baseId = trackId.split(separator: ":").first.map(String.init) ?? trackId
        let cacheKey = "\(baseId):\(quality.rawValue)"
        let now = Date()
        cache = cache.filter { now.timeIntervalSince($0.value.savedAt) < Self.cacheTTL }
        if let hit = cache[cacheKey] {
            return hit.info
        }

        let fresh = try await fetchFreshStream(trackId: baseId, quality: quality, token: token)
        cache[cacheKey] = CachedEntry(info: fresh, savedAt: now)
        if cache.count > 24, let oldestKey = cache.min(by: { $0.value.savedAt < $1.value.savedAt })?.key {
            cache.removeValue(forKey: oldestKey)
        }
        return fresh
    }

    func invalidateCache(for trackId: String) {
        let baseId = trackId.split(separator: ":").first.map(String.init) ?? trackId
        cache = cache.filter { !$0.key.hasPrefix("\(baseId):") }
    }

    private func fetchFreshStream(trackId: String, quality: YMAudioQuality, token: String) async throws -> YMStreamInfo {
        if quality == .lossless {
            var fallback: YMStreamInfo?
            var errorCount = 0
            for pair in probeOrder() {
                do {
                    let info = try await streamFileInfo(
                        trackId: trackId,
                        quality: "lossless",
                        codecs: pair.codecs,
                        clientHeader: pair.client,
                        token: token
                    )
                    if !Self.isLossy(info.codec) {
                        bestProbeIndex = pair.originalIndex
                        return info
                    }
                    if fallback == nil {
                        fallback = info
                    }
                } catch YMAPIError.unauthorized {
                    throw YMAPIError.unauthorized
                } catch {
                    errorCount += 1
                    if errorCount >= 2 {
                        break
                    }
                }
            }
            if let fallback {
                return fallback
            }
            if let streamingLegacy = try? await streamLegacy(trackId: trackId, quality: quality, streaming: true, token: token) {
                return streamingLegacy
            }
        }

        return try await streamLegacy(trackId: trackId, quality: quality, streaming: false, token: token)
    }

    private struct ProbePair {
        let originalIndex: Int
        let client: String
        let codecs: String
    }

    private func probeOrder() -> [ProbePair] {
        var all: [ProbePair] = []
        var idx = 0
        for client in Self.desktopClients {
            for codecs in Self.probeCodecs {
                all.append(ProbePair(originalIndex: idx, client: client, codecs: codecs))
                idx += 1
            }
        }
        if let best = bestProbeIndex, best < all.count {
            let winner = all.remove(at: best)
            all.insert(winner, at: 0)
        }
        return all
    }

    private static func fileInfoSign(
        ts: Int64,
        trackId: String,
        quality: String,
        codecs: String,
        transports: String
    ) -> String {
        let cleanCodecs = codecs.replacingOccurrences(of: ",", with: "")
        let cleanTransports = transports.replacingOccurrences(of: ",", with: "")
        let message = "\(ts)\(trackId)\(quality)\(cleanCodecs)\(cleanTransports)"
        let key = SymmetricKey(data: Data(fileInfoSecret.utf8))
        let mac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: key)
        let base64 = Data(mac).base64EncodedString()
        return base64.trimmingCharacters(in: CharacterSet(charactersIn: "="))
    }

    private func streamFileInfo(
        trackId: String,
        quality: String,
        codecs: String,
        clientHeader: String,
        token: String
    ) async throws -> YMStreamInfo {
        let transports = "raw"
        let ts = Int64(Date().timeIntervalSince1970)
        let sign = Self.fileInfoSign(
            ts: ts,
            trackId: trackId,
            quality: quality,
            codecs: codecs,
            transports: transports
        )
        let encodedCodecs = YMURLHelper.encodeQueryComponent(codecs)
        let encodedSign = YMURLHelper.encodeQueryComponent(sign)
        let urlStr = "\(YandexAPIClient.baseURL)/get-file-info?ts=\(ts)&trackId=\(trackId)&quality=\(quality)&codecs=\(encodedCodecs)&transports=\(transports)&sign=\(encodedSign)"
        guard let url = URL(string: urlStr) else {
            throw YMAPIError.invalidURL
        }

        var request = URLRequest(url: url)
        request.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(clientHeader, forHTTPHeaderField: "X-Yandex-Music-Client")
        request.setValue("Yandex-Music-API", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("ru", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw YMAPIError.network("Нет ответа get-file-info")
        }
        if http.statusCode == 401 {
            throw YMAPIError.unauthorized
        }
        guard (200..<300).contains(http.statusCode) else {
            throw YMAPIError.httpStatus(http.statusCode, "Поток недоступен")
        }

        let root = try JSONDecoder().decode(JSONValue.self, from: data)
        let info = root["result"]?["downloadInfo"] ?? root["result"]?["download_info"]
        guard let info else {
            throw YMAPIError.emptyResult("Нет данных о потоке")
        }

        var rawURL = info["url"]?.strictString
            ?? info["urls"]?.arrayValue?.first?.strictString
            ?? ""
        guard !rawURL.isEmpty else {
            throw YMAPIError.emptyResult("Нет ссылки на поток")
        }
        if rawURL.hasPrefix("//") {
            rawURL = "https:\(rawURL)"
        }
        guard let streamURL = URL(string: rawURL) else {
            throw YMAPIError.invalidURL
        }

        let codec = info["codec"]?.strictString ?? "flac"
        let bitrate = info["bitrate"]?.intValue ?? 0

        return YMStreamInfo(
            trackId: trackId,
            url: streamURL,
            codec: codec,
            bitrate: bitrate,
            source: "get-file-info",
            isCensorReplaced: false
        )
    }

    private struct DownloadVariant {
        let codec: String
        let bitrate: Int64
        let downloadInfoURL: String
    }

    private func streamLegacy(
        trackId: String,
        quality: YMAudioQuality,
        streaming: Bool,
        token: String
    ) async throws -> YMStreamInfo {
        let suffix = streaming ? "?can_use_streaming=true" : ""
        guard let url = URL(string: "\(YandexAPIClient.baseURL)/tracks/\(trackId)/download-info\(suffix)") else {
            throw YMAPIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(YandexAPIClient.musicClientHeader, forHTTPHeaderField: "X-Yandex-Music-Client")
        request.setValue("Yandex-Music-API", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw YMAPIError.network("Нет ответа download-info")
        }
        if http.statusCode == 401 {
            throw YMAPIError.unauthorized
        }
        guard (200..<300).contains(http.statusCode) else {
            throw YMAPIError.httpStatus(http.statusCode, "Поток недоступен")
        }

        let root = try JSONDecoder().decode(JSONValue.self, from: data)
        let rawList = root["result"]?.arrayValue ?? []
        let variants: [DownloadVariant] = rawList.compactMap { item in
            guard let codec = item["codec"]?.strictString,
                  let infoURL = item["downloadInfoUrl"]?.strictString,
                  !infoURL.isEmpty else { return nil }
            let br = item["bitrateInKbps"]?.intValue ?? 0
            return DownloadVariant(codec: codec, bitrate: br, downloadInfoURL: infoURL)
        }

        guard let best = pickVariant(from: variants, quality: quality) else {
            throw YMAPIError.emptyResult("Нет доступных аудиопотоков для этого трека")
        }

        guard let xmlURL = URL(string: best.downloadInfoURL) else {
            throw YMAPIError.invalidURL
        }
        let xmlReq = URLRequest(url: xmlURL)
        let (xmlData, xmlResponse) = try await session.data(for: xmlReq)
        if let xmlHTTP = xmlResponse as? HTTPURLResponse, !(200..<300).contains(xmlHTTP.statusCode) {
            throw YMAPIError.httpStatus(xmlHTTP.statusCode, "CDN вернул ошибку при загрузке потока")
        }
        guard let xml = String(data: xmlData, encoding: .utf8) else {
            throw YMAPIError.decodingFailed("Некорректный XML CDN")
        }

        guard let host = Self.between(xml, "<host>", "</host>"),
              let path = Self.between(xml, "<path>", "</path>"),
              let ts = Self.between(xml, "<ts>", "</ts>"),
              let s = Self.between(xml, "<s>", "</s>"),
              !path.isEmpty else {
            throw YMAPIError.decodingFailed("Неполные данные CDN")
        }

        let trimmedPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        let rawSign = "\(Self.signSalt)\(trimmedPath)\(s)"
        let md5Digest = Insecure.MD5.hash(data: Data(rawSign.utf8))
        let signHex = md5Digest.map { String(format: "%02x", $0) }.joined()
        let finalURLString = "https://\(host)/get-mp3/\(signHex)/\(ts)\(path)"
        guard let finalURL = URL(string: finalURLString) else {
            throw YMAPIError.invalidURL
        }

        return YMStreamInfo(
            trackId: trackId,
            url: finalURL,
            codec: best.codec,
            bitrate: best.bitrate,
            source: streaming ? "download-info+streaming" : "download-info",
            isCensorReplaced: false
        )
    }

    private func pickVariant(from variants: [DownloadVariant], quality: YMAudioQuality) -> DownloadVariant? {
        guard !variants.isEmpty else { return nil }

        func rank(_ v: DownloadVariant) -> Int64 {
            let bonus: Int64
            if !Self.isLossy(v.codec) {
                bonus = 3000
            } else if v.codec.lowercased().contains("aac") {
                bonus = 1000
            } else {
                bonus = 0
            }
            return v.bitrate + bonus
        }

        switch quality {
        case .low:
            return variants.filter { $0.bitrate <= 128 }.max(by: { $0.bitrate < $1.bitrate })
                ?? variants.min(by: { rank($0) < rank($1) })
        case .normal:
            return variants.filter { Self.isLossy($0.codec) && $0.bitrate <= 256 }.max(by: { rank($0) < rank($1) })
                ?? variants.min(by: { rank($0) < rank($1) })
        case .high:
            return variants.filter { Self.isLossy($0.codec) }.max(by: { rank($0) < rank($1) })
                ?? variants.max(by: { rank($0) < rank($1) })
        case .lossless:
            return variants.max(by: { rank($0) < rank($1) })
        }
    }

    private static func isLossy(_ codec: String) -> Bool {
        let lower = codec.lowercased()
        return !(lower.contains("flac") || lower.contains("alac") || lower.hasPrefix("wav") || lower.hasPrefix("aiff"))
    }

    private static func between(_ text: String, _ startTag: String, _ endTag: String) -> String? {
        guard let startRange = text.range(of: startTag) else { return nil }
        let afterStart = startRange.upperBound
        guard let endRange = text[afterStart...].range(of: endTag) else { return nil }
        return String(text[afterStart..<endRange.lowerBound])
    }
}
