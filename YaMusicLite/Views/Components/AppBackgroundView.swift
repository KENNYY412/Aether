import SwiftUI

/// Renders the global app backdrop: pure OLED black, atmospheric presets (including Yin-Yang
/// and live current-track artwork), or the user's custom photo with configurable blur & dim.
struct AppBackgroundView: View {
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var player: AudioPlayerService

    var isActive: Bool = true
    var overrideMode: AppBackgroundMode? = nil
    var overridePreset: AppBackgroundPreset? = nil
    var overrideBlur: Double? = nil
    var overrideDim: Double? = nil

    private var mode: AppBackgroundMode { overrideMode ?? settings.backgroundMode }
    private var preset: AppBackgroundPreset { overridePreset ?? settings.backgroundPreset }
    private var blurRadius: Double { overrideBlur ?? settings.backgroundBlurRadius }
    private var dimOpacity: Double { overrideDim ?? settings.backgroundDimOpacity }

    var body: some View {
        ZStack {
            Theme.background

            if isActive {
                switch mode {
                case .oled:
                    EmptyView()

                case .preset:
                    presetBackdrop
                        .blur(radius: CGFloat(blurRadius))
                        .scaleEffect(blurRadius > 0 ? 1.14 : 1.0)
                        .clipped()
                    dimOverlay

                case .photo:
                    if let img = settings.customBackgroundImage {
                        GeometryReader { geo in
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: geo.size.width, height: geo.size.height)
                                .clipped()
                        }
                        .blur(radius: CGFloat(blurRadius))
                        .scaleEffect(blurRadius > 0 ? 1.16 : 1.02)
                        .clipped()
                        dimOverlay
                    }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var presetBackdrop: some View {
        switch preset {
        case .yinYang:
            GeometryReader { geo in
                ZStack {
                    Color(hex: 0x050507)

                    // Soft lunar white upper-right glow contrasted with obsidian void lower-left
                    RadialGradient(
                        colors: [
                            Color.white.opacity(0.46),
                            Color(hex: 0xA1A1AA).opacity(0.20),
                            Color.clear
                        ],
                        center: UnitPoint(x: 0.84, y: 0.14),
                        startRadius: 10,
                        endRadius: max(geo.size.width, geo.size.height) * 0.72
                    )

                    RadialGradient(
                        colors: [
                            Color(hex: 0x18181B).opacity(0.85),
                            Color(hex: 0x000000).opacity(0.95)
                        ],
                        center: UnitPoint(x: 0.16, y: 0.82),
                        startRadius: 10,
                        endRadius: max(geo.size.width, geo.size.height) * 0.65
                    )

                    // Subtle diagonal yin-yang silk ribbon
                    LinearGradient(
                        colors: [
                            Color.white.opacity(0.18),
                            Color.clear,
                            Color.white.opacity(0.08)
                        ],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    )
                }
            }

        case .dynamicArtwork:
            ZStack {
                LinearGradient(
                    colors: [player.dominantColor.opacity(0.75), Color(hex: 0x09090D)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                // Use compact 200x200 artwork when blurred to keep GPU & battery usage minimal
                let coverURL = blurRadius > 6
                    ? (player.currentTrack?.coverURL ?? player.currentTrack?.coverURLLarge)
                    : (player.currentTrack?.coverURLLarge ?? player.currentTrack?.coverURL)
                if let coverURL {
                    GeometryReader { geo in
                        CachedAsyncImage(urlString: coverURL, cornerRadius: 0)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                    }
                    .animation(.easeInOut(duration: 0.6), value: coverURL)
                }
            }

        case .midnightViolet:
            layeredOrbs(
                base: Color(hex: 0x06050B),
                topLeft: Color(hex: 0x7C3AED).opacity(0.68),
                bottomRight: Color(hex: 0x2563EB).opacity(0.45),
                accentCenter: Color(hex: 0xA855F7).opacity(0.32)
            )

        case .aurora:
            layeredOrbs(
                base: Color(hex: 0x040A09),
                topLeft: Color(hex: 0x10B981).opacity(0.58),
                bottomRight: Color(hex: 0x1D4ED8).opacity(0.52),
                accentCenter: Color(hex: 0x06B6D4).opacity(0.30)
            )

        case .neonTokyo:
            layeredOrbs(
                base: Color(hex: 0x08050D),
                topLeft: Color(hex: 0xEC4899).opacity(0.60),
                bottomRight: Color(hex: 0x06B6D4).opacity(0.55),
                accentCenter: Color(hex: 0x8B5CF6).opacity(0.32)
            )

        case .warmVinyl:
            layeredOrbs(
                base: Color(hex: 0x0B0806),
                topLeft: Color(hex: 0xEA580C).opacity(0.58),
                bottomRight: Color(hex: 0x78350F).opacity(0.62),
                accentCenter: Color(hex: 0xF59E0B).opacity(0.28)
            )
        }
    }

    private func layeredOrbs(base: Color, topLeft: Color, bottomRight: Color, accentCenter: Color) -> some View {
        GeometryReader { geo in
            let span = max(geo.size.width, geo.size.height)
            ZStack {
                base
                RadialGradient(
                    colors: [topLeft, Color.clear],
                    center: UnitPoint(x: 0.18, y: 0.16),
                    startRadius: 10,
                    endRadius: span * 0.7
                )
                RadialGradient(
                    colors: [bottomRight, Color.clear],
                    center: UnitPoint(x: 0.85, y: 0.78),
                    startRadius: 10,
                    endRadius: span * 0.75
                )
                RadialGradient(
                    colors: [accentCenter, Color.clear],
                    center: UnitPoint(x: 0.52, y: 0.45),
                    startRadius: 10,
                    endRadius: span * 0.55
                )
            }
        }
    }

    private var dimOverlay: some View {
        ZStack {
            Color.black.opacity(dimOpacity)

            // Authentic OLED vignette so header & bottom tab bar remain crisp
            LinearGradient(
                colors: [
                    Color.black.opacity(0.32),
                    Color.clear,
                    Color.black.opacity(0.45)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

struct AetherBackgroundModifier: ViewModifier {
    let isActive: Bool

    func body(content: Content) -> some View {
        content
            .background {
                AppBackgroundView(isActive: isActive)
            }
    }
}

extension View {
    func aetherBackground(isActive: Bool = true) -> some View {
        modifier(AetherBackgroundModifier(isActive: isActive))
    }
}
