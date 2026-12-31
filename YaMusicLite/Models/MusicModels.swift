import Foundation

struct YMUserProfile: Codable, Equatable, Sendable {
    let uid: Int64
    let login: String
    let displayName: String
    let avatarURL: String?
    let hasPlus: Bool
}

struct YMArtist: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let coverURL: String?
}

struct YMTrack: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let artists: [YMArtist]
    let albumId: String?
    let albumTitle: String?
    let coverURL: String?
    let coverURLLarge: String?
    let durationMs: Int64?
    let available: Bool

    var artistNames: String {
        let names = artists.map { $0.name }.filter { !$0.isEmpty }
        return names.isEmpty ? "Неизвестный исполнитель" : names.joined(separator: ", ")
    }

    var durationSeconds: Double {
        Double(durationMs ?? 0) / 1000.0
    }

    var formattedDuration: String {
        YMTimeFormat.mmss(durationSeconds)
    }

    var baseId: String {
        if isExternal { return id }
        return id.split(separator: ":").first.map(String.init) ?? id
    }

    var isExternal: Bool {
        id.hasPrefix("sc:") || id.hasPrefix("yt:")
    }

    var externalSourceLabel: String? {
        if id.hasPrefix("sc:") { return "SoundCloud" }
        if id.hasPrefix("yt:") { return "YouTube" }
        return nil
    }
}

struct YMAlbumBrief: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let coverURL: String?
    let year: Int64?
    let artistNames: String?
}

struct YMAlbumDetail: Identifiable, Sendable {
    let id: String
    let title: String
    let coverURL: String?
    let year: Int64?
    let genre: String?
    let artists: [YMArtist]
    let tracks: [YMTrack]
}

struct YMArtistLink: Codable, Identifiable, Hashable, Sendable {
    let title: String
    let href: String
    let type: String?
    let socialNetwork: String?

    var id: String { href }
}

struct YMArtistDetail: Identifiable, Sendable {
    let id: String
    let name: String
    let coverURL: String?
    let coverImages: [String]
    let description: String?
    let listeners: Int64?
    let listenersDelta: Int64?
    let likes: Int64?
    let tracksCount: Int64?
    let albumsCount: Int64?
    let genres: [String]
    let labels: [String]
    let links: [YMArtistLink]
    let popularTracks: [YMTrack]
    let albums: [YMAlbumBrief]
    let similarArtists: [YMArtist]
}

struct YMPlaylist: Codable, Identifiable, Hashable, Sendable {
    let kind: Int64
    let ownerUid: Int64
    let title: String
    let trackCount: Int64
    let coverURL: String?
    let ownerName: String?

    var id: String { "\(ownerUid):\(kind)" }
}

struct YMExternalPlaylist: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let author: String
    let trackCount: Int
    let coverURL: String?
    let source: String
}

struct YMSearchResult: Sendable {
    let tracks: [YMTrack]
    let albums: [YMAlbumBrief]
    let artists: [YMArtist]
    let playlists: [YMPlaylist]

    static let empty = YMSearchResult(tracks: [], albums: [], artists: [], playlists: [])

    var isEmpty: Bool {
        tracks.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty
    }
}

struct YMStreamInfo: Sendable {
    let trackId: String
    let url: URL
    let codec: String
    let bitrate: Int64
    let source: String
    let isCensorReplaced: Bool
    var httpHeaders: [String: String] = [:]

    var qualityBadge: String {
        if isCensorReplaced {
            return "Без цензуры"
        }
        let upperCodec = codec.uppercased()
        if upperCodec.contains("FLAC") {
            return bitrate > 0 ? "FLAC \(bitrate) kbps" : "FLAC"
        }
        if bitrate > 0 {
            return "\(upperCodec) \(bitrate) kbps"
        }
        return upperCodec
    }
}

enum YMAudioQuality: String, CaseIterable, Codable, Identifiable, Sendable {
    case lossless
    case high
    case normal
    case low

    var id: String { rawValue }

    var title: String {
        switch self {
        case .lossless: return "Lossless (FLAC)"
        case .high: return "Высокое (320 kbps)"
        case .normal: return "Обычное (192-256 kbps)"
        case .low: return "Экономное (до 128 kbps)"
        }
    }

    var shortTitle: String {
        switch self {
        case .lossless: return "FLAC"
        case .high: return "320"
        case .normal: return "192"
        case .low: return "128"
        }
    }
}

enum YMRepeatMode: String, Codable, CaseIterable, Sendable {
    case off
    case all
    case one

    func next() -> YMRepeatMode {
        switch self {
        case .off: return .all
        case .all: return .one
        case .one: return .off
        }
    }

    var iconName: String {
        switch self {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }
}

enum YMAITrackAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case none
    case skip
    case dislike

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Выкл"
        case .skip: return "Пропускать"
        case .dislike: return "Дизлайк и пропуск"
        }
    }
}

struct YMTrackInfo: Sendable {
    let trackId: String
    let title: String
    let version: String?
    let label: String?
    let source: String?
    let artists: [String]
    let composers: [String]
    let lyricists: [String]
    let album: String?
    let year: Int64?
    let releaseDate: String?
    let genre: String?
    let durationMs: Int64?
    let explicit: Bool
}

enum YMWaveVisualStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case orb
    case yinYang
    case aurora
    case bar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .orb: return "Сфера (OLED)"
        case .yinYang: return "Инь и Янь"
        case .aurora: return "Поток (Mashiro)"
        case .bar: return "Компактная волна"
        }
    }

    var subtitle: String {
        switch self {
        case .orb: return "Светящийся орб по центру экрана"
        case .yinYang: return "Живой контрастный баланс тьмы и света"
        case .aurora: return "Широкая карточка с живой волной"
        case .bar: return "Строгая горизонтальная полоса"
        }
    }
}

enum YMAccentTheme: String, CaseIterable, Codable, Identifiable, Sendable {
    case violet
    case yinYang
    case gold
    case crimson
    case emerald
    case cyberIce
    case sakura
    case amberSunset
    case acidLime
    case monochrome

    var id: String { rawValue }

    var title: String {
        switch self {
        case .violet: return "Aether Фиолетовый"
        case .yinYang: return "Инь и Янь"
        case .gold: return "Золотой"
        case .crimson: return "Алый"
        case .emerald: return "Изумрудный"
        case .cyberIce: return "Ледяной Неон"
        case .sakura: return "Сакура"
        case .amberSunset: return "Закат"
        case .acidLime: return "Кислотный Лайм"
        case .monochrome: return "Чистый Белый"
        }
    }

    var colorHex: UInt32 {
        switch self {
        case .violet: return 0xA855F7
        case .yinYang: return 0xFFFFFF
        case .gold: return 0xFFCC00
        case .crimson: return 0xFA2D48
        case .emerald: return 0x22C55E
        case .cyberIce: return 0x38BDF8
        case .sakura: return 0xF472B6
        case .amberSunset: return 0xFB923C
        case .acidLime: return 0xA3E635
        case .monochrome: return 0xF5F5F7
        }
    }

    var secondaryColorHex: UInt32 {
        switch self {
        case .violet: return 0x6D28D9
        case .yinYang: return 0x09090B
        case .gold: return 0xB45309
        case .crimson: return 0x9F1239
        case .emerald: return 0x047857
        case .cyberIce: return 0x0284C7
        case .sakura: return 0xBE185D
        case .amberSunset: return 0xC2410C
        case .acidLime: return 0x4D7C0F
        case .monochrome: return 0x71717A
        }
    }

    var isDualTone: Bool {
        self == .yinYang
    }

    var usesDarkForeground: Bool {
        switch self {
        case .yinYang, .gold, .monochrome, .emerald, .cyberIce, .acidLime: return true
        case .crimson, .violet, .sakura, .amberSunset: return false
        }
    }
}

enum AppBackgroundMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case oled
    case preset
    case photo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .oled: return "OLED Чёрный"
        case .preset: return "Атмосфера"
        case .photo: return "Своё фото"
        }
    }
}

enum AppBackgroundPreset: String, CaseIterable, Codable, Identifiable, Sendable {
    case yinYang
    case dynamicArtwork
    case midnightViolet
    case aurora
    case neonTokyo
    case warmVinyl

    var id: String { rawValue }

    var title: String {
        switch self {
        case .yinYang: return "Инь и Янь"
        case .dynamicArtwork: return "Обложка трека"
        case .midnightViolet: return "Ночной Aether"
        case .aurora: return "Северное сияние"
        case .neonTokyo: return "Неоновый Токио"
        case .warmVinyl: return "Тёплый винил"
        }
    }

    var previewColors: [UInt32] {
        switch self {
        case .yinYang: return [0xE5E5EA, 0x26262B, 0x050507]
        case .dynamicArtwork: return [0xA855F7, 0xEC4899, 0x0F172A]
        case .midnightViolet: return [0x4C1D95, 0x1E1B4B, 0x050507]
        case .aurora: return [0x065F46, 0x1E3A8A, 0x050507]
        case .neonTokyo: return [0x831843, 0x0E7490, 0x090910]
        case .warmVinyl: return [0x92400E, 0x451A03, 0x080706]
        }
    }
}

struct YMNewRelease: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let artistNames: String
    let coverURL: String?
    let year: Int64?
    let releaseDate: String?
    let releaseType: String?
    let isPersonal: Bool

    var typeBadge: String? {
        guard let raw = releaseType?.lowercased(), !raw.isEmpty else { return nil }
        switch raw {
        case "single": return "Сингл"
        case "album": return "Альбом"
        case "compilation": return "Сборник"
        case "ep": return "EP"
        default: return nil
        }
    }
}

struct YMChartTrackItem: Identifiable, Hashable, Sendable {
    let position: Int
    let progress: String // "up", "down", "same", "new"
    let shift: Int
    let listeners: Int64?
    let track: YMTrack

    var id: String { "\(position)_\(track.id)" }
}

enum YMChartRegion: String, CaseIterable, Identifiable, Sendable {
    case russia
    case world

    var id: String { rawValue }

    var title: String {
        switch self {
        case .russia: return "Россия"
        case .world: return "Мир"
        }
    }

    var apiPath: String {
        switch self {
        case .russia: return "/landing3/chart"
        case .world: return "/landing3/chart/world"
        }
    }
}

enum HomeWidgetKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case myWave
    case quickAccess
    case wavePresets
    case stations
    case recentTracks
    case playlists

    var id: String { rawValue }

    var title: String {
        switch self {
        case .myWave: return "Моя волна"
        case .quickAccess: return "Быстрый доступ (сетка 2x2)"
        case .wavePresets: return "Подборки и волны"
        case .stations: return "Станции"
        case .recentTracks: return "Недавние треки"
        case .playlists: return "Мои плейлисты"
        }
    }

    var iconName: String {
        switch self {
        case .myWave: return "waveform.circle.fill"
        case .quickAccess: return "square.grid.2x2.fill"
        case .wavePresets: return "sparkles"
        case .stations: return "radio.fill"
        case .recentTracks: return "clock.arrow.circlepath"
        case .playlists: return "music.note.list"
        }
    }
}

struct HomeWidgetConfig: Codable, Identifiable, Hashable, Sendable {
    let kind: HomeWidgetKind
    var isEnabled: Bool

    var id: String { kind.rawValue }

    static let defaults: [HomeWidgetConfig] = [
        HomeWidgetConfig(kind: .myWave, isEnabled: true),
        HomeWidgetConfig(kind: .quickAccess, isEnabled: true),
        HomeWidgetConfig(kind: .wavePresets, isEnabled: true),
        HomeWidgetConfig(kind: .recentTracks, isEnabled: true),
        HomeWidgetConfig(kind: .stations, isEnabled: false),
        HomeWidgetConfig(kind: .playlists, isEnabled: false)
    ]
}

enum YMAPIError: LocalizedError, Sendable {
    case unauthorized
    case invalidURL
    case httpStatus(Int, String?)
    case decodingFailed(String)
    case emptyResult(String)
    case missingToken
    case network(String)

    var errorDescription: String? {
        switch self {
        case .unauthorized:
            return "Токен Яндекс Музыки недействителен или истек. Войдите заново."
        case .invalidURL:
            return "Некорректный адрес запроса."
        case .httpStatus(let code, let detail):
            if let detail, !detail.isEmpty {
                return "Ошибка сервера (\(code)): \(detail)"
            }
            return "Ошибка API Яндекс Музыки (код \(code))."
        case .decodingFailed(let detail):
            return "Не удалось разобрать ответ сервера: \(detail)"
        case .emptyResult(let msg):
            return msg
        case .missingToken:
            return "Не задан токен авторизации."
        case .network(let msg):
            return "Ошибка сети: \(msg)"
        }
    }
}

enum YMTimeFormat {
    static func mmss(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds > 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }

    static func compactCount(_ value: Int64) -> String {
        if value >= 1_000_000 {
            return String(format: "%.1fM", Double(value) / 1_000_000.0)
        }
        if value >= 1_000 {
            return String(format: "%.1fK", Double(value) / 1_000.0)
        }
        return String(value)
    }

    static func spacedNumber(_ value: Int64) -> String {
        let negative = value < 0
        let digits = String(abs(value))
        var out = ""
        let count = digits.count
        for (i, ch) in digits.enumerated() {
            if i > 0 && (count - i) % 3 == 0 {
                out.append(" ")
            }
            out.append(ch)
        }
        return negative ? "-\(out)" : out
    }

    static func pluralWord(_ value: Int64, _ one: String, _ few: String, _ many: String) -> String {
        let n = abs(value) % 100
        let last = n % 10
        if n >= 11 && n <= 19 { return many }
        if last == 1 { return one }
        if last >= 2 && last <= 4 { return few }
        return many
    }

    static func plural(_ value: Int64, _ one: String, _ few: String, _ many: String) -> String {
        "\(spacedNumber(value)) \(pluralWord(value, one, few, many))"
    }

    static func plural(_ value: Int, one: String, few: String, many: String) -> String {
        pluralWord(Int64(value), one, few, many)
    }
}

enum YMURLHelper {
    static func coverURL(from uri: String?, size: String = "400x400") -> String? {
        guard let uri, !uri.isEmpty else { return nil }
        let replaced = uri.replacingOccurrences(of: "%%", with: size)
        if replaced.hasPrefix("https://") || replaced.hasPrefix("http://") {
            return replaced
        }
        if replaced.hasPrefix("//") {
            return "https:\(replaced)"
        }
        return "https://\(replaced)"
    }

    static func encodeQueryComponent(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
