import Foundation

struct YMWaveResponse: Sendable {
    let stationId: String
    let radioSessionId: String?
    let batchId: String?
    let tracks: [YMTrack]
}

struct YMStationOption: Identifiable, Hashable, Sendable {
    let value: String
    let name: String

    var id: String { value }
}

struct YMStationInfo: Sendable {
    let id: String
    let name: String
    var language: String?
    var moodEnergy: String?
    var diversity: String?
    let languages: [YMStationOption]
    let moods: [YMStationOption]
    let diversities: [YMStationOption]

    static let defaultMoodOptions: [YMStationOption] = [
        YMStationOption(value: "all", name: "Любое"),
        YMStationOption(value: "active", name: "Бодрое"),
        YMStationOption(value: "fun", name: "Веселое"),
        YMStationOption(value: "calm", name: "Спокойное"),
        YMStationOption(value: "sad", name: "Грустное")
    ]

    static let defaultDiversityOptions: [YMStationOption] = [
        YMStationOption(value: "default", name: "По умолчанию"),
        YMStationOption(value: "favorite", name: "Любимое"),
        YMStationOption(value: "discover", name: "Незнакомое"),
        YMStationOption(value: "popular", name: "Популярное")
    ]

    static let defaultLanguageOptions: [YMStationOption] = [
        YMStationOption(value: "any", name: "Любой"),
        YMStationOption(value: "russian", name: "Русский"),
        YMStationOption(value: "not-russian", name: "Иностранный"),
        YMStationOption(value: "without-words", name: "Без слов")
    ]
}

struct YMWheelItem: Identifiable, Hashable, Sendable {
    let id: String
    let kind: String // "wave", "album", "artist"
    let name: String
    let description: String?
    let coverURL: String?
    let colorHex: String?
    let station: String?
    let artists: [YMArtist]
}

struct YMStationBrief: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let colorHex: String?
    let iconURL: String?
}
