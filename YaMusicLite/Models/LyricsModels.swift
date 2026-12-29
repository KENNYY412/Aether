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

            if trimmed.hasPrefix("["), let closeIdx = trimmed.firstIndex(of: "]") {
                let stampStart = trimmed.index(after: trimmed.startIndex)
                let stamp = String(trimmed[stampStart..<closeIdx])
                let afterClose = trimmed.index(after: closeIdx)
                let text = String(trimmed[afterClose...]).trimmingCharacters(in: .whitespaces)

                if let ms = parseStamp(stamp) {
                    collected.append((ms, text))
                    continue
                }

                let tagKey = stamp.split(separator: ":").first.map { String($0).lowercased() } ?? ""
                if metadataTags.contains(tagKey) {
                    continue
                }

                collected.append((0, text))
                continue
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
