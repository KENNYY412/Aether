import SwiftUI
import UIKit

enum Theme {
    static let background = Color(hex: 0x000000)
    static let surface = Color(hex: 0x111114)
    static let surface2 = Color(hex: 0x1A1A1F)
    static let elevated = Color(hex: 0x24242B)
    static let line = Color.white.opacity(0.08)

    static let foreground = Color(hex: 0xF5F5F7)
    static let foregroundDim = Color(hex: 0x9A9AA3)
    static let foregroundFaint = Color(hex: 0x62626B)

    // Default warm gold accent (also customizable via SettingsStore.accentTheme)
    static let accent = Color(hex: 0xFFCC00)
    static let accentSoft = Color(hex: 0xFFCC00).opacity(0.16)

    // Signature dark-crimson "без цензуры" pill colors
    static let censorBackground = Color(hex: 0x3D1218)
    static let censorForeground = Color(hex: 0xFF4557)

    static let danger = Color(hex: 0xFF453A)
    static let success = Color(hex: 0x30D158)

    static let radiusSmall: CGFloat = 10
    static let radiusMedium: CGFloat = 14
    static let radiusLarge: CGFloat = 20

    static func configureSystemAppearance() {
        let standardAppearance = UINavigationBarAppearance()
        standardAppearance.configureWithDefaultBackground()
        standardAppearance.backgroundEffect = UIBlurEffect(style: .systemChromeMaterialDark)
        standardAppearance.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        standardAppearance.shadowColor = .clear
        standardAppearance.titleTextAttributes = [.foregroundColor: UIColor(red: 245/255, green: 245/255, blue: 247/255, alpha: 1)]
        standardAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor(red: 245/255, green: 245/255, blue: 247/255, alpha: 1)]

        let edgeAppearance = UINavigationBarAppearance()
        edgeAppearance.configureWithTransparentBackground()
        edgeAppearance.shadowColor = .clear
        edgeAppearance.titleTextAttributes = [.foregroundColor: UIColor(red: 245/255, green: 245/255, blue: 247/255, alpha: 1)]
        edgeAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor(red: 245/255, green: 245/255, blue: 247/255, alpha: 1)]

        UINavigationBar.appearance().standardAppearance = standardAppearance
        UINavigationBar.appearance().scrollEdgeAppearance = edgeAppearance
        UINavigationBar.appearance().compactAppearance = standardAppearance
        UINavigationBar.appearance().tintColor = UIColor.white
    }

    private static let prodTagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)(?<=\S)(\s*[\(\[][^\)\]]+[\)\]]|\s+(?:feat\.?|ft\.?|prod\.?(?:\s+by)?|при\s+уч\.?)\s+.+|\s+[-–—]\s+(?:remix|ремикс|slowed|sped\s+up|reverb|acoustic|live|demo|edit|radio\s+edit|extended|instrumental|минус|remaster(?:ed)?|version|версия|vip|cover|кавер)\b.*)"#
    )

    /// Returns a styled AttributedString where secondary metadata suffixes (parenthesized/bracketed tags like
    /// "(prod. ...)", "(Remix)", "(feat. ...)", trailing "feat./prod.", or "- Remix / Slowed") are muted,
    /// leaving only the original track title bright.
    static func styledTrackTitle(
        _ title: String,
        primary: Color = Theme.foreground,
        muted: Color = Theme.foregroundFaint
    ) -> AttributedString {
        var attributed = AttributedString(title)
        attributed.foregroundColor = primary
        guard let regex = prodTagRegex else { return attributed }

        let nsRange = NSRange(title.startIndex..., in: title)
        let matches = regex.matches(in: title, range: nsRange)
        for match in matches {
            if let swiftRange = Range(match.range, in: title),
               let attrRange = Range(swiftRange, in: attributed) {
                attributed[attrRange].foregroundColor = muted
            }
        }
        return attributed
    }
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }

    init?(hexString: String?) {
        guard let hexString else { return nil }
        let cleaned = hexString
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
        guard cleaned.count == 6, let value = UInt32(cleaned, radix: 16) else {
            return nil
        }
        self.init(hex: value)
    }
}
