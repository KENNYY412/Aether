import Foundation

actor AudioDiskCache {
    static let shared = AudioDiskCache()

    private let fileManager = FileManager.default
    private let directory: URL
    private var activeDownloads: Set<String> = []

    private init() {
        let caches = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let dir = caches.appendingPathComponent("AudioCache", isDirectory: true)
        self.directory = dir
        try? fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    func cachedFileURL(trackId: String, quality: YMAudioQuality) -> URL? {
        let prefix = safeFilename("\(trackId)_\(quality.rawValue).")
        guard let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return nil
        }
        guard let match = files.first(where: { $0.lastPathComponent.hasPrefix(prefix) }) else {
            return nil
        }
        let size = (try? match.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 4096 else {
            try? fileManager.removeItem(at: match)
            return nil
        }
        try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: match.path)
        return match
    }

    func cacheAudioInBackground(
        from remoteURL: URL,
        trackId: String,
        quality: YMAudioQuality,
        codec: String,
        maxBytes: UInt64
    ) {
        let key = "\(trackId)_\(quality.rawValue)"
        guard !activeDownloads.contains(key) else { return }
        if cachedFileURL(trackId: trackId, quality: quality) != nil { return }

        activeDownloads.insert(key)
        let ext = fileExtension(for: codec, url: remoteURL)
        let targetURL = directory.appendingPathComponent(safeFilename("\(key).\(ext)"))

        Task.detached(priority: .utility) { [weak self] in
            defer {
                Task { await self?.finishDownload(key: key) }
            }
            var request = URLRequest(url: remoteURL)
            request.setValue("YandexMusicAndroid/24023621", forHTTPHeaderField: "X-Yandex-Music-Client")
            request.timeoutInterval = 45

            do {
                let (tempURL, response) = try await URLSession.shared.download(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                    try? FileManager.default.removeItem(at: tempURL)
                    return
                }
                let fm = FileManager.default
                if fm.fileExists(atPath: targetURL.path) {
                    try? fm.removeItem(at: targetURL)
                }
                try fm.moveItem(at: tempURL, to: targetURL)
                await self?.enforceLimit(maxBytes: maxBytes)
            } catch {
                // Background caching is best-effort and never interrupts playback.
            }
        }
    }

    private func finishDownload(key: String) {
        activeDownloads.remove(key)
    }

    func totalSizeBytes() -> UInt64 {
        guard let files = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: UInt64 = 0
        for file in files {
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += UInt64(max(0, size))
        }
        return total
    }

    func enforceLimit(maxBytes: UInt64) {
        let current = totalSizeBytes()
        guard current > maxBytes else { return }

        guard let files = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        let sorted = files.sorted { a, b in
            let dateA = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let dateB = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return dateA < dateB
        }

        var remaining = current
        let target = UInt64(Double(maxBytes) * 0.85)
        for file in sorted where remaining > target {
            let size = UInt64(max(0, (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0))
            try? fileManager.removeItem(at: file)
            remaining = remaining > size ? remaining - size : 0
        }
    }

    func clear() {
        if let files = try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            for file in files {
                try? fileManager.removeItem(at: file)
            }
        }
    }

    private func fileExtension(for codec: String, url: URL) -> String {
        let lower = codec.lowercased()
        if lower.contains("flac-mp4") || lower.contains("aac") {
            return "m4a"
        }
        if lower.contains("flac") {
            return "flac"
        }
        let pathExt = url.pathExtension.lowercased()
        if ["mp3", "m4a", "aac", "flac"].contains(pathExt) {
            return pathExt
        }
        return "mp3"
    }

    private func safeFilename(_ name: String) -> String {
        name.replacingOccurrences(of: ":", with: "_")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
    }
}
