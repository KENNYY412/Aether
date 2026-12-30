import Foundation

struct YMLyricsLine: Identifiable, Hashable, Sendable {
    let id: Int
    let timeMs: Int64
    let text: String

    var timeSeconds: Double {
        Double(timeMs) / 1000.0
    }
}

struct YMLyrics: Sendable {
    let trackId: String
    let synced: Bool
    let lines: [YMLyricsLine]
    let writers: [String]
    let sourceLabel: String
}

enum LRCParser {
    private static let metadataTags: Set<String> = [
        "ar", "al", "ti", "au", "by", "re", "ve", "length", "offset"
    ]

    static func parse(_ raw: String) -> [YMLyricsLine] {
        var collected: [(Int64, String)] = []

        for rawLine in raw.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            // Extract ALL leading LRC timestamps (supports multi-stamp lines like "[00:12.00][01:05.00]Припев")
            var cursor = trimmed[...]
            var timestamps: [Int64] = []
            while cursor.hasPrefix("["), let closeIdx = cursor.firstIndex(of: "]") {
                let inside = String(cursor[cursor.index(after: cursor.startIndex)..<closeIdx])
                if let ms = parseStamp(inside) {
                    timestamps.append(ms)
                    cursor = cursor[cursor.index(after: closeIdx)...]
                    while cursor.first == " " || cursor.first == "\t" {
                        cursor = cursor.dropFirst()
                    }
                } else {
                    break
                }
            }

            if !timestamps.isEmpty {
                let lyricText = String(cursor).trimmingCharacters(in: .whitespaces)
                for ms in timestamps {
                    collected.append((ms, lyricText))
                }
                continue
            }

            // Skip standard LRC metadata tags like [ar:Artist], [ti:Title], [length:03:20]
            // while preserving section headers like [Припев], [Куплет 1], [Verse]
            if trimmed.hasPrefix("["), trimmed.hasSuffix("]"), trimmed.contains(":") {
                let inside = String(trimmed.dropFirst().dropLast())
                let tagKey = inside.split(separator: ":", maxSplits: 1).first
                    .map { String($0).trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
                if metadataTags.contains(tagKey) {
                    continue
                }
            }

            collected.append((0, trimmed))
        }

        if collected.contains(where: { $0.0 > 0 }) {
            collected.sort { $0.0 < $1.0 }
        }

        return collected.enumerated().map { index, pair in
            YMLyricsLine(id: index, timeMs: pair.0, text: pair.1)
        }
    }

    static func parseStamp(_ stamp: String) -> Int64? {
        let parts = stamp.split(separator: ":", maxSplits: 1)
        guard parts.count == 2 else { return nil }
        guard let minutes = Int64(parts[0].trimmingCharacters(in: .whitespaces)) else { return nil }
        let secString = parts[1]
            .replacingOccurrences(of: ",", with: ".")
            .trimmingCharacters(in: .whitespaces)
        guard let seconds = Double(secString) else { return nil }
        return minutes * 60_000 + Int64((seconds * 1000.0).rounded())
    }
}
