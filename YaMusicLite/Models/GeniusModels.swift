import Foundation

struct GeniusPerson: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let role: String
    let imageURL: String?
}

struct GeniusQuote: Identifiable, Hashable, Sendable {
    let id: Int64
    let fragment: String
    let text: String
    let votes: Int64
    let verified: Bool
    let pinned: Bool
    let authorName: String?
}

struct GeniusHit: Identifiable, Hashable, Sendable {
    let id: Int64
    let title: String
    let fullTitle: String
    let artist: String
    let url: String
    let artURL: String?
}

struct GeniusSongDetail: Identifiable, Sendable {
    let id: Int64
    let title: String
    let fullTitle: String
    let artist: String
    let url: String
    let artURL: String?
    let albumName: String?
    let releaseDate: String?
    let description: String?
    let credits: [GeniusPerson]
    let lyricsLines: [String]
    let quotes: [GeniusQuote]
    let quotesNotice: String?
}
