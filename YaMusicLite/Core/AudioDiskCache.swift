import Foundation

actor AudioDiskCache {
    static let shared = AudioDiskCache()

    private let fileManager = FileManager.default
    private let directory: URL
    private let downloadsDirectory: URL
    private var activeDownloads: Set<String> = []
    private static let knownExtensions = ["mp3", "m4a", "flac", "aac", "wav", "ogg"]

    private init() {
        let fm = FileManager.default
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let dir = caches.appendingPathComponent("AudioCache", isDirectory: true)
        self.directory = dir
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        var dlDir = appSupport.appendingPathComponent("Aether/Downloads", isDirectory: true)
        self.downloadsDirectory = dlDir
        try? fm.createDirectory(at: dlDir, withIntermediateDirectories: true)
        var backupValues = URLResourceValues()
        backupValues.isExcludedFromBackup = true
        try? dlDir.setResourceValues(backupValues)
    }

    private static func isInvalidAudioHeader(_ headerData: Data) -> Bool {
        let headerText = String(decoding: headerData, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return headerText.hasPrefix("#extm3u")
            || headerText.hasPrefix("<!doc")
            || headerText.hasPrefix("<html")
            || headerText.hasPrefix("<?xml")
            || headerText.hasPrefix("{\"error")
    }

    private func canonicalTrackKey(_ trackId: String) -> String {
        if trackId.hasPrefix("sc:") || trackId.hasPrefix("yt:") {
            return safeFilename(trackId)
        }
        let baseId = trackId.split(separator: ":").first.map(String.init) ?? trackId
        return safeFilename(baseId)
    }

    // MARK: - Permanent Offline Downloads (never evicted by LRU cache)

    func downloadedFileURL(trackId: String) -> (url: URL, codec: String, isCensorReplaced: Bool)? {
        let key = canonicalTrackKey(trackId)
        let variants: [(prefix: String, isCensor: Bool)] = [
            ("dl_censor_\(key)", true),
            ("dl_\(key)", false)
        ]
        for variant in variants {
            for ext in Self.knownExtensions {
                let candidate = downloadsDirectory.appendingPathComponent("\(variant.prefix).\(ext)")
                if fileManager.fileExists(atPath: candidate.path) {
                    let size = (try? candidate.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    if size > 4096 {
                        let codec = (ext == "m4a") ? "aac" : ext
                        return (candidate, codec, variant.isCensor)
                    } else {
                        try? fileManager.removeItem(at: candidate)
                    }
                }
            }
        }
        return nil
    }

    func copyToPermanentStorage(
        from localURL: URL,
        trackId: String,
        codec: String,
        isCensor: Bool = false
    ) -> (url: URL, codec: String, isCensorReplaced: Bool)? {
        if let existing = downloadedFileURL(trackId: trackId) {
            return existing
        }
        let ext = localURL.pathExtension.isEmpty ? fileExtension(for: codec, url: localURL) : localURL.pathExtension.lowercased()
        let prefix = isCensor ? "dl_censor_" : "dl_"
        let target = downloadsDirectory.appendingPathComponent("\(prefix)\(canonicalTrackKey(trackId)).\(ext)")
        do {
            if fileManager.fileExists(atPath: target.path) {
                try? fileManager.removeItem(at: target)
            }
            try fileManager.copyItem(at: localURL, to: target)
            return (target, codec.isEmpty ? ext : codec, isCensor)
        } catch {
            return nil
        }
    }

    func downloadToPermanentStorage(
        from remoteURL: URL,
        trackId: String,
        codec: String,
        headers: [String: String] = [:],
        isCensor: Bool = false
    ) async throws -> (url: URL, codec: String, isCensorReplaced: Bool) {
        if let existing = downloadedFileURL(trackId: trackId) {
            return existing
        }

        var request = URLRequest(url: remoteURL)
        request.timeoutInterval = 60
        for (k, v) in headers {
            request.setValue(v, forHTTPHeaderField: k)
        }
        if request.value(forHTTPHeaderField: "User-Agent") == nil {
            request.setValue("Aether/1.0", forHTTPHeaderField: "User-Agent")
        }

        let (tempURL, response) = try await URLSession.shared.download(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            try? fileManager.removeItem(at: tempURL)
            throw YMAPIError.network("Не удалось скачать трек")
        }

        let fileSize = (try? tempURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard fileSize > 4096 else {
            try? fileManager.removeItem(at: tempURL)
            throw YMAPIError.network("Скачанный файл поврежден или пуст")
        }

        // Always inspect leading bytes to prevent saving HLS playlists (.m3u8) or HTML error pages as audio!
        var headerData = Data()
        if let handle = try? FileHandle(forReadingFrom: tempURL) {
            headerData = (try? handle.read(upToCount: 64)) ?? Data()
            try? handle.close()
        }
        if Self.isInvalidAudioHeader(headerData) {
            try? fileManager.removeItem(at: tempURL)
            throw YMAPIError.network("Этот трек отдаётся потоком и не поддерживается для офлайн-загрузки")
        }

        var resolvedExt = fileExtension(for: codec, url: remoteURL)
        var resolvedCodec = codec
        if (codec.isEmpty || codec == "unknown"), !headerData.isEmpty {
            let detected = CensorBypassService.detectAudioFormat(from: headerData)
            resolvedExt = detected.ext
            resolvedCodec = detected.codec
        }

        let prefix = isCensor ? "dl_censor_" : "dl_"
        let target = downloadsDirectory.appendingPathComponent("\(prefix)\(canonicalTrackKey(trackId)).\(resolvedExt)")
        if fileManager.fileExists(atPath: target.path) {
            try? fileManager.removeItem(at: target)
        }
        try fileManager.moveItem(at: tempURL, to: target)
        return (target, resolvedCodec.isEmpty ? resolvedExt : resolvedCodec, isCensor)
    }

    /// Saves already-assembled audio bytes (e.g. merged SoundCloud/YouTube HLS segments or direct download) to permanent offline storage.
    func saveDownloadedData(
        _ data: Data,
        trackId: String,
        codec: String,
        ext: String,
        isCensor: Bool = false
    ) throws -> (url: URL, codec: String, isCensorReplaced: Bool) {
        if let existing = downloadedFileURL(trackId: trackId) {
            return existing
        }
        guard data.count > 4096 else {
            throw YMAPIError.network("Скачанный файл поврежден или пуст")
        }
        if Self.isInvalidAudioHeader(data.prefix(64)) {
            throw YMAPIError.network("Некорректный формат аудиофайла")
        }

        let cleanExt = ext.isEmpty ? fileExtension(for: codec, url: URL(fileURLWithPath: "track.mp3")) : ext.lowercased()
        let prefix = isCensor ? "dl_censor_" : "dl_"
        let target = downloadsDirectory.appendingPathComponent("\(prefix)\(canonicalTrackKey(trackId)).\(cleanExt)")
        if fileManager.fileExists(atPath: target.path) {
            try? fileManager.removeItem(at: target)
        }
        try data.write(to: target, options: .atomic)
        return (target, codec.isEmpty ? cleanExt : codec, isCensor)
    }

    func removeDownload(trackId: String) {
        let key = canonicalTrackKey(trackId)
        for prefix in ["dl_\(key)", "dl_censor_\(key)"] {
            for ext in Self.knownExtensions {
                let candidate = downloadsDirectory.appendingPathComponent("\(prefix).\(ext)")
                if fileManager.fileExists(atPath: candidate.path) {
                    try? fileManager.removeItem(at: candidate)
                }
            }
        }
    }

    func downloadsSizeBytes() -> UInt64 {
        guard let files = try? fileManager.contentsOfDirectory(
            at: downloadsDirectory,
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

    func clearDownloads() {
        if let files = try? fileManager.contentsOfDirectory(at: downloadsDirectory, includingPropertiesForKeys: nil) {
            for file in files {
                try? fileManager.removeItem(at: file)
            }
        }
    }

    func cachedFileURL(trackId: String, quality: YMAudioQuality) -> URL? {
        let baseId = trackId.split(separator: ":").first.map(String.init) ?? trackId
        let basePrefix = safeFilename("\(baseId)_\(quality.rawValue)")
        let legacyPrefix = safeFilename("\(trackId)_\(quality.rawValue)")

        for prefix in [basePrefix, legacyPrefix] {
            for ext in Self.knownExtensions {
                let candidate = directory.appendingPathComponent("\(prefix).\(ext)")
                if fileManager.fileExists(atPath: candidate.path) {
                    let size = (try? candidate.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                    if size > 4096 {
                        try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: candidate.path)
                        return candidate
                    } else {
                        try? fileManager.removeItem(at: candidate)
                    }
                }
            }
        }
        return nil
    }

    func cachedCensorFileURL(trackId: String) -> (url: URL, codec: String)? {
        let baseId = trackId.split(separator: ":").first.map(String.init) ?? trackId
        let prefix = safeFilename("censor_\(baseId)")
        for ext in Self.knownExtensions {
            let candidate = directory.appendingPathComponent("\(prefix).\(ext)")
            if fileManager.fileExists(atPath: candidate.path) {
                let size = (try? candidate.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                if size > 4096 {
                    try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: candidate.path)
                    let codec = (ext == "m4a") ? "aac" : ext
                    return (candidate, codec)
                } else {
                    try? fileManager.removeItem(at: candidate)
                }
            }
        }
        return nil
    }

    /// Downloads an extensionless FckCensorData track, detects its real container from magic bytes,
    /// writes it locally with the proper file extension so iOS AVPlayer decodes it reliably, and returns it.
    func downloadAndCacheCensorAudio(
        from remoteURL: URL,
        trackId: String,
        maxBytes: UInt64
    ) async throws -> (url: URL, codec: String) {
        if let hit = cachedCensorFileURL(trackId: trackId) {
            return hit
        }

        var request = URLRequest(url: remoteURL)
        request.timeoutInterval = 20
        request.setValue("Aether/1.0", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              data.count > 4096,
              !Self.isInvalidAudioHeader(data.prefix(64)) else {
            throw YMAPIError.network("Не удалось загрузить трек без цензуры")
        }

        let detected = CensorBypassService.detectAudioFormat(from: data)
        let baseId = trackId.split(separator: ":").first.map(String.init) ?? trackId
        let targetURL = directory.appendingPathComponent(safeFilename("censor_\(baseId).\(detected.ext)"))

        try data.write(to: targetURL, options: .atomic)
        Task.detached(priority: .utility) { [weak self] in
            await self?.enforceLimit(maxBytes: maxBytes)
        }
        return (targetURL, detected.codec)
    }

    func cacheAudioInBackground(
        from remoteURL: URL,
        trackId: String,
        quality: YMAudioQuality,
        codec: String,
        maxBytes: UInt64
    ) {
        let baseId = trackId.split(separator: ":").first.map(String.init) ?? trackId
        let key = "\(baseId)_\(quality.rawValue)"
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
                let fileSize = (try? tempURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                var headerData = Data()
                if let handle = try? FileHandle(forReadingFrom: tempURL) {
                    headerData = (try? handle.read(upToCount: 64)) ?? Data()
                    try? handle.close()
                }
                guard fileSize > 4096, !AudioDiskCache.isInvalidAudioHeader(headerData) else {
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

    func removeCachedAudio(trackId: String, quality: YMAudioQuality) {
        let baseId = trackId.split(separator: ":").first.map(String.init) ?? trackId
        for prefix in [safeFilename("\(baseId)_\(quality.rawValue)"), safeFilename("\(trackId)_\(quality.rawValue)")] {
            for ext in Self.knownExtensions {
                let candidate = directory.appendingPathComponent("\(prefix).\(ext)")
                if fileManager.fileExists(atPath: candidate.path) {
                    try? fileManager.removeItem(at: candidate)
                }
            }
        }
    }

    func removeCachedCensorAudio(trackId: String) {
        let baseId = trackId.split(separator: ":").first.map(String.init) ?? trackId
        let prefix = safeFilename("censor_\(baseId)")
        for ext in Self.knownExtensions {
            let candidate = directory.appendingPathComponent("\(prefix).\(ext)")
            if fileManager.fileExists(atPath: candidate.path) {
                try? fileManager.removeItem(at: candidate)
            }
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
        if Self.knownExtensions.contains(pathExt) {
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
