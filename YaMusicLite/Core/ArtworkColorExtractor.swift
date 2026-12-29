import SwiftUI
import UIKit

/// Extracts a pleasant, saturated dominant color from album artwork for dynamic player & mini-player fills.
actor ArtworkColorExtractor {
    static let shared = ArtworkColorExtractor()

    private var cache: [String: (r: Double, g: Double, b: Double)] = [:]

    func dominantColor(for urlString: String?, fallback: Color) async -> Color {
        guard let urlString, !urlString.isEmpty else { return fallback }
        if let hit = cache[urlString] {
            return Color(.sRGB, red: hit.r, green: hit.g, blue: hit.b, opacity: 1.0)
        }
        guard let image = await ImageCache.shared.image(for: urlString),
              let rgb = Self.extractRGB(from: image) else {
            return fallback
        }
        cache[urlString] = rgb
        if cache.count > 120 {
            cache.removeAll()
        }
        return Color(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b, opacity: 1.0)
    }

    private static func extractRGB(from image: UIImage) -> (r: Double, g: Double, b: Double)? {
        guard let cgImage = image.cgImage else { return nil }
        let width = 16
        let height = 16
        let bytesPerPixel = 4
        let bytesPerRow = bytesPerPixel * width
        var rawData = [UInt8](repeating: 0, count: width * height * bytesPerPixel)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        guard let context = CGContext(
            data: &rawData,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }

        context.interpolationQuality = .medium
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        var weightedR = 0.0
        var weightedG = 0.0
        var weightedB = 0.0
        var totalWeight = 0.0

        for i in stride(from: 0, to: rawData.count, by: 4) {
            let r = Double(rawData[i]) / 255.0
            let g = Double(rawData[i + 1]) / 255.0
            let b = Double(rawData[i + 2]) / 255.0

            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let saturation = maxC > 0 ? (delta / maxC) : 0
            let brightness = maxC

            // Ignore near-black and washed-out pure white pixels
            if brightness < 0.12 || (brightness > 0.94 && saturation < 0.12) {
                continue
            }

            // Favor colorful, mid-bright tones that look rich on OLED dark surfaces
            let weight = 0.35 + (saturation * 2.4) + (brightness > 0.25 && brightness < 0.85 ? 0.5 : 0.1)
            weightedR += r * weight
            weightedG += g * weight
            weightedB += b * weight
            totalWeight += weight
        }

        guard totalWeight > 0 else {
            return (0.38, 0.38, 0.42)
        }

        var r = weightedR / totalWeight
        var g = weightedG / totalWeight
        var b = weightedB / totalWeight

        // Gently boost saturation and clamp luminance so the color stays legible behind white text
        let uiColor = UIColor(red: r, green: g, blue: b, alpha: 1.0)
        var h: CGFloat = 0
        var s: CGFloat = 0
        var v: CGFloat = 0
        var a: CGFloat = 0
        if uiColor.getHue(&h, saturation: &s, brightness: &v, alpha: &a) {
            let boostedS = min(1.0, max(s * 1.18, s > 0.08 ? 0.38 : s))
            let clampedV = min(0.82, max(0.36, v))
            let tuned = UIColor(hue: h, saturation: boostedS, brightness: clampedV, alpha: 1.0)
            var nr: CGFloat = 0
            var ng: CGFloat = 0
            var nb: CGFloat = 0
            var na: CGFloat = 0
            if tuned.getRed(&nr, green: &ng, blue: &nb, alpha: &na) {
                r = Double(nr)
                g = Double(ng)
                b = Double(nb)
            }
        }

        return (r, g, b)
    }
}
