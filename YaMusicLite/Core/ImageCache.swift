import CryptoKit
import Foundation
import UIKit

private final class SyncImageMemoryCache: @unchecked Sendable {
    let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 280
        c.totalCostLimit = 72 * 1024 * 1024
        return c
    }()
}

actor ImageCache {
    static let shared = ImageCache()

    private static let sharedMemory = SyncImageMemoryCache()
    private let fileManager = FileManager.default
    private let diskDirectory: URL
    private let maxDiskBytes: UInt64 = 120 * 1024 * 1024
    private var inflight: [URL: Task<UIImage?, Never>] = [:]
    private var writesSinceTrim: Int = 0

    private init() {
        let fm = FileManager.default
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let dir = caches.appendingPathComponent("ImageCache", isDirectory: true)
        self.diskDirectory = dir
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    nonisolated func memoryImage(for urlString: String?) -> UIImage? {
        guard let urlString, !urlString.isEmpty else { return nil }
        let key = Self.cacheKey(for: urlString)
        return Self.sharedMemory.cache.object(forKey: key as NSString)
    }

    func image(for urlString: String?) async -> UIImage? {
        guard let urlString, let url = URL(string: urlString) else { return nil }
        let key = Self.cacheKey(for: urlString)

        if let cached = Self.sharedMemory.cache.object(forKey: key as NSString) {
            return cached
        }

        let diskURL = diskDirectory.appendingPathComponent(key)
        if let data = try? Data(contentsOf: diskURL), let rawImg = UIImage(data: data) {
            let decoded = await decodeForDisplay(rawImg)
            Self.sharedMemory.cache.setObject(decoded, forKey: key as NSString, cost: data.count)
            try? fileManager.setAttributes([.modificationDate: Date()], ofItemAtPath: diskURL.path)
            return decoded
        }

        if let existing = inflight[url] {
            return await existing.value
        }

        let memory = Self.sharedMemory
        let task = Task<UIImage?, Never> {
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                      let rawImg = UIImage(data: data) else {
                    return nil
                }
                let decoded = rawImg.preparingForDisplay() ?? rawImg
                memory.cache.setObject(decoded, forKey: key as NSString, cost: data.count)
                try? data.write(to: diskURL, options: .atomic)
                return decoded
            } catch {
                return nil
            }
        }

        inflight[url] = task
        let result = await task.value
        inflight[url] = nil

        if result != nil {
            writesSinceTrim += 1
            if writesSinceTrim >= 25 {
                writesSinceTrim = 0
                Task.detached(priority: .utility) { [weak self] in
                    await self?.trimDiskIfNeeded()
                }
            }
        }

        return result
    }

    private func decodeForDisplay(_ image: UIImage) async -> UIImage {
        await Task.detached(priority: .userInitiated) {
            image.preparingForDisplay() ?? image
        }.value
    }

    func totalDiskSizeBytes() -> UInt64 {
        guard let files = try? fileManager.contentsOfDirectory(
            at: diskDirectory,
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

    func clear() {
        Self.sharedMemory.cache.removeAllObjects()
        writesSinceTrim = 0
        if let files = try? fileManager.contentsOfDirectory(at: diskDirectory, includingPropertiesForKeys: nil) {
            for file in files {
                try? fileManager.removeItem(at: file)
            }
        }
    }

    private func trimDiskIfNeeded() {
        let current = totalDiskSizeBytes()
        guard current > maxDiskBytes else { return }

        guard let files = try? fileManager.contentsOfDirectory(
            at: diskDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        let sorted = files.sorted { a, b in
            let dateA = (try? a.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let dateB = (try? b.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return dateA < dateB
        }

        var remaining = current
        let target = UInt64(Double(maxDiskBytes) * 0.75)
        for file in sorted where remaining > target {
            let size = UInt64(max(0, (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0))
            try? fileManager.removeItem(at: file)
            remaining = remaining > size ? remaining - size : 0
        }
    }

    private nonisolated static func cacheKey(for string: String) -> String {
        let digest = SHA256.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
