import Foundation
import UIKit

struct WidgetRecentTrack: Codable, Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let artist: String
}

struct WidgetPlaybackSnapshot: Codable, Sendable {
    let trackId: String?
    let title: String
    let artist: String
    let isPlaying: Bool
    let isWave: Bool
    let stationName: String
    let isLiked: Bool
    let accentHex: UInt32
    let accentDarkForeground: Bool
    let isYinYang: Bool
    let updatedAt: Date
    let recentTracks: [WidgetRecentTrack]

    static let placeholder = WidgetPlaybackSnapshot(
        trackId: nil,
        title: "Моя волна",
        artist: "Нажми, чтобы включить музыку",
        isPlaying: false,
        isWave: true,
        stationName: "Моя волна",
        isLiked: false,
        accentHex: 0xA855F7,
        accentDarkForeground: false,
        isYinYang: false,
        updatedAt: Date(),
        recentTracks: []
    )
}

enum WidgetSharedStore {
    private static let defaultGroupId = "group.com.aether.music.app"
    private static let snapshotFileName = "widget_snapshot.json"
    private static let artworkFileName = "widget_artwork.jpg"
    private static let pendingActionFileName = "widget_pending_action.json"
    private static let defaultsSnapshotKey = "aether_widget_snapshot_v1"

    private struct PendingWidgetAction: Codable {
        let command: String
        let createdAt: TimeInterval
    }

    /// Resolves and caches the active App Group dynamically so sideloading tools that rewrite the
    /// bundle ID & App Group suffix (e.g. SideStore / AltStore / Sideloadly) still share data.
    /// Handles both `com.aether.music.app.widget` and `com.aether.music.app.widget.<TEAMID>`.
    static let resolvedGroupIdentifier: String? = {
        var candidates: [String] = []
        if let bundleId = Bundle.main.bundleIdentifier, !bundleId.isEmpty {
            let baseId: String
            if let range = bundleId.range(of: ".widget.") {
                baseId = bundleId.replacingCharacters(in: range, with: ".")
            } else if bundleId.hasSuffix(".widget") {
                baseId = String(bundleId.dropLast(".widget".count))
            } else {
                baseId = bundleId
            }
            candidates.append("group.\(baseId)")
        }
        if !candidates.contains(defaultGroupId) {
            candidates.append(defaultGroupId)
        }
        let fm = FileManager.default
        for id in candidates {
            if fm.containerURL(forSecurityApplicationGroupIdentifier: id) != nil {
                return id
            }
        }
        return nil
    }()

    private static var containerURL: URL? {
        guard let groupId = resolvedGroupIdentifier else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: groupId)
    }

    private static var sharedDefaults: UserDefaults? {
        guard let groupId = resolvedGroupIdentifier else { return nil }
        return UserDefaults(suiteName: groupId)
    }

    static func saveSnapshot(_ snapshot: WidgetPlaybackSnapshot) {
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        if let dir = containerURL {
            let url = dir.appendingPathComponent(snapshotFileName)
            try? data.write(to: url, options: .atomic)
        }
        sharedDefaults?.set(data, forKey: defaultsSnapshotKey)
    }

    static func loadSnapshot() -> WidgetPlaybackSnapshot {
        if let dir = containerURL {
            let url = dir.appendingPathComponent(snapshotFileName)
            if let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder().decode(WidgetPlaybackSnapshot.self, from: data) {
                return decoded
            }
        }
        if let data = sharedDefaults?.data(forKey: defaultsSnapshotKey),
           let decoded = try? JSONDecoder().decode(WidgetPlaybackSnapshot.self, from: data) {
            return decoded
        }
        return .placeholder
    }

    /// Saves a compact 180x180 JPEG artwork (~12 KB) to stay well within WidgetKit's 30 MB memory limit.
    static func saveArtworkImage(_ image: UIImage?) {
        guard let dir = containerURL else { return }
        let url = dir.appendingPathComponent(artworkFileName)
        guard let image else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        let targetSide: CGFloat = 180
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: targetSide, height: targetSide), format: format)
        let scaled = renderer.image { _ in
            let size = image.size
            guard size.width > 0, size.height > 0 else { return }
            let scale = max(targetSide / size.width, targetSide / size.height)
            let drawW = size.width * scale
            let drawH = size.height * scale
            let origin = CGPoint(x: (targetSide - drawW) / 2, y: (targetSide - drawH) / 2)
            image.draw(in: CGRect(origin: origin, size: CGSize(width: drawW, height: drawH)))
        }
        if let jpeg = scaled.jpegData(compressionQuality: 0.78) {
            try? jpeg.write(to: url, options: .atomic)
        }
    }

    static func loadArtworkImage() -> UIImage? {
        guard let dir = containerURL else { return nil }
        let url = dir.appendingPathComponent(artworkFileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    static func savePendingAction(_ rawCommand: String) {
        guard let dir = containerURL else { return }
        let url = dir.appendingPathComponent(pendingActionFileName)
        let payload = PendingWidgetAction(command: rawCommand, createdAt: Date().timeIntervalSince1970)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func consumePendingAction(maxAgeSeconds: TimeInterval = 15) -> String? {
        guard let dir = containerURL else { return nil }
        let url = dir.appendingPathComponent(pendingActionFileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        try? FileManager.default.removeItem(at: url)
        guard let payload = try? JSONDecoder().decode(PendingWidgetAction.self, from: data),
              !payload.command.isEmpty,
              Date().timeIntervalSince1970 - payload.createdAt <= maxAgeSeconds else {
            return nil
        }
        return payload.command
    }
}
