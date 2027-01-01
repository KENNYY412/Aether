import SwiftUI
import UIKit
import WidgetKit
#if canImport(AppIntents)
import AppIntents
#endif

struct AetherWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetPlaybackSnapshot
    let artwork: UIImage?
}

struct AetherWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> AetherWidgetEntry {
        AetherWidgetEntry(date: Date(), snapshot: .placeholder, artwork: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (AetherWidgetEntry) -> Void) {
        let snap = WidgetSharedStore.loadSnapshot()
        let art = WidgetSharedStore.loadArtworkImage()
        completion(AetherWidgetEntry(date: Date(), snapshot: snap, artwork: art))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AetherWidgetEntry>) -> Void) {
        let snap = WidgetSharedStore.loadSnapshot()
        let art = WidgetSharedStore.loadArtworkImage()
        let entry = AetherWidgetEntry(date: Date(), snapshot: snap, artwork: art)
        // App explicitly calls WidgetCenter.shared.reloadAllTimelines() on state changes;
        // add a gentle 30-min refresh safety net.
        let nextRefresh = Calendar.current.date(byAdding: .minute, value: 30, to: Date()) ?? Date().addingTimeInterval(1800)
        completion(Timeline(entries: [entry], policy: .after(nextRefresh)))
    }
}

struct AetherWidgetEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: AetherWidgetEntry

    private var snap: WidgetPlaybackSnapshot { entry.snapshot }

    private var accentColor: Color {
        widgetColor(hex: snap.accentHex)
    }

    private var accentFg: Color {
        snap.accentDarkForeground ? Color.black : Color.white
    }

    private var outerPadding: CGFloat {
        if #available(iOS 17.0, *) {
            return 0
        }
        return 14
    }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallLayout
            case .systemLarge:
                largeLayout
            default:
                mediumLayout
            }
        }
        .padding(outerPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .widgetURL(URL(string: snap.trackId != nil ? "aether://player" : "aether://wave"))
    }

    // MARK: - Small Widget (2x2)

    private var smallLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                artworkView(size: 52, cornerRadius: 12)
                Spacer(minLength: 6)
                widgetControlButton(
                    command: snap.trackId != nil ? "playpause" : "wave",
                    deepLink: snap.trackId != nil ? "aether://playpause" : "aether://wave"
                ) {
                    ZStack {
                        Circle()
                            .fill(accentColor)
                            .frame(width: 36, height: 36)
                        Image(systemName: snap.trackId == nil ? "waveform" : (snap.isPlaying ? "pause.fill" : "play.fill"))
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(accentFg)
                            .offset(x: (snap.trackId != nil && !snap.isPlaying) ? 1 : 0)
                    }
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                Image(systemName: snap.isYinYang ? "circle.lefthalf.filled" : "waveform")
                    .font(.system(size: 9, weight: .bold))
                Text(snap.isWave ? snap.stationName.uppercased() : "AETHER")
                    .font(.system(size: 9, weight: .heavy))
                    .tracking(0.8)
                    .lineLimit(1)
            }
            .foregroundStyle(accentColor)
            .padding(.bottom, 2)

            Text(snap.title)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(1)

            Text(snap.artist)
                .font(.caption2)
                .foregroundStyle(Color.white.opacity(0.66))
                .lineLimit(1)
        }
    }

    // MARK: - Medium Widget (4x2 Interactive Mini-Player, fits comfortably even on iPhone SE)

    private var mediumLayout: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                artworkView(size: 54, cornerRadius: 12)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: snap.isYinYang ? "circle.lefthalf.filled" : "waveform")
                            .font(.system(size: 9, weight: .bold))
                        Text(snap.isWave ? snap.stationName.uppercased() : "AETHER")
                            .font(.system(size: 9, weight: .heavy))
                            .tracking(0.8)
                            .lineLimit(1)
                    }
                    .foregroundStyle(accentColor)

                    Text(snap.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Text(snap.artist)
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.68))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if snap.trackId != nil {
                    widgetControlButton(command: "like", deepLink: "aether://like") {
                        Image(systemName: snap.isLiked ? "heart.fill" : "heart")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(snap.isLiked ? accentColor : Color.white.opacity(0.7))
                            .frame(width: 32, height: 32)
                            .background(Color.white.opacity(0.08))
                            .clipShape(Circle())
                    }
                }
            }

            // Interactive transport & Wave row
            HStack(spacing: 8) {
                widgetControlButton(command: "prev", deepLink: "aether://prev") {
                    transportPillIcon("backward.fill", height: 34)
                }

                widgetControlButton(
                    command: snap.trackId != nil ? "playpause" : "wave",
                    deepLink: snap.trackId != nil ? "aether://playpause" : "aether://wave"
                ) {
                    HStack(spacing: 6) {
                        Image(systemName: snap.trackId == nil ? "waveform" : (snap.isPlaying ? "pause.fill" : "play.fill"))
                            .font(.system(size: 12, weight: .bold))
                        Text(snap.trackId == nil ? "Волна" : (snap.isPlaying ? "Пауза" : "Играть"))
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(accentFg)
                    .frame(maxWidth: .infinity)
                    .frame(height: 34)
                    .background(accentColor)
                    .clipShape(Capsule())
                }

                widgetControlButton(command: "next", deepLink: "aether://next") {
                    transportPillIcon("forward.fill", height: 34)
                }

                widgetControlButton(command: "wave", deepLink: "aether://wave") {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(accentColor)
                        .frame(width: 36, height: 34)
                        .background(accentColor.opacity(0.16))
                        .overlay(Capsule().stroke(accentColor.opacity(0.35), lineWidth: 0.8))
                        .clipShape(Capsule())
                }
            }
        }
    }

    // MARK: - Large Widget (4x4 Player + Quick Actions + Recent Tracks, fits cleanly on iPhone SE)

    private var largeLayout: some View {
        VStack(alignment: .leading, spacing: 9) {
            mediumHeaderCompact

            // Quick jump pills
            HStack(spacing: 6) {
                widgetControlButton(command: "wave", deepLink: "aether://wave") {
                    quickLinkChip(icon: "waveform", title: "Волна", highlighted: true)
                }

                Link(destination: URL(string: "aether://liked")!) {
                    quickLinkChip(icon: "heart.fill", title: "Любимое", highlighted: false)
                }

                Link(destination: URL(string: "aether://explore")!) {
                    quickLinkChip(icon: "flame.fill", title: "Новинки", highlighted: false)
                }
            }

            Divider()
                .overlay(Color.white.opacity(0.10))

            // Recent tracks list
            VStack(alignment: .leading, spacing: 5) {
                Text("НЕДАВНИЕ ТРЕКИ")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(0.9)
                    .foregroundStyle(Color.white.opacity(0.5))

                if snap.recentTracks.isEmpty {
                    Text("Запусти любой трек в Aether - история появится здесь")
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.55))
                        .padding(.top, 4)
                } else {
                    ForEach(snap.recentTracks.prefix(3)) { item in
                        if let url = Self.playDeepLink(for: item.id) {
                            Link(destination: url) {
                                HStack(spacing: 8) {
                                    Image(systemName: "play.fill")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(accentColor)
                                        .frame(width: 22, height: 22)
                                        .background(accentColor.opacity(0.16))
                                        .clipShape(Circle())

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.title)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text(item.artist)
                                            .font(.system(size: 10))
                                            .foregroundStyle(Color.white.opacity(0.6))
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                }
                                .padding(.vertical, 3.5)
                                .padding(.horizontal, 8)
                                .background(Color.white.opacity(0.05))
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 0)
        }
    }

    private static func playDeepLink(for trackId: String) -> URL? {
        var comps = URLComponents()
        comps.scheme = "aether"
        comps.host = "play"
        comps.queryItems = [URLQueryItem(name: "id", value: trackId)]
        return comps.url
    }

    private var mediumHeaderCompact: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                artworkView(size: 50, cornerRadius: 11)

                VStack(alignment: .leading, spacing: 2) {
                    Text(snap.isWave ? snap.stationName.uppercased() : "СЕЙЧАС ИГРАЕТ")
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(0.8)
                        .foregroundStyle(accentColor)
                    Text(snap.title)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(snap.artist)
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.66))
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if snap.trackId != nil {
                    widgetControlButton(command: "like", deepLink: "aether://like") {
                        Image(systemName: snap.isLiked ? "heart.fill" : "heart")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(snap.isLiked ? accentColor : Color.white.opacity(0.7))
                            .frame(width: 30, height: 30)
                            .background(Color.white.opacity(0.08))
                            .clipShape(Circle())
                    }
                }
            }

            HStack(spacing: 8) {
                widgetControlButton(command: "prev", deepLink: "aether://prev") {
                    transportPillIcon("backward.fill", height: 32)
                }
                widgetControlButton(
                    command: snap.trackId != nil ? "playpause" : "wave",
                    deepLink: snap.trackId != nil ? "aether://playpause" : "aether://wave"
                ) {
                    HStack(spacing: 6) {
                        Image(systemName: snap.trackId == nil ? "waveform" : (snap.isPlaying ? "pause.fill" : "play.fill"))
                            .font(.system(size: 12, weight: .bold))
                        Text(snap.trackId == nil ? "Моя волна" : (snap.isPlaying ? "Пауза" : "Играть"))
                            .font(.caption.weight(.bold))
                    }
                    .foregroundStyle(accentFg)
                    .frame(maxWidth: .infinity)
                    .frame(height: 32)
                    .background(accentColor)
                    .clipShape(Capsule())
                }
                widgetControlButton(command: "next", deepLink: "aether://next") {
                    transportPillIcon("forward.fill", height: 32)
                }
            }
        }
    }

    // MARK: - Reusable Building Blocks

    @ViewBuilder
    private func widgetControlButton<Label: View>(
        command: String,
        deepLink: String,
        @ViewBuilder label: () -> Label
    ) -> some View {
        #if canImport(AppIntents)
        if #available(iOS 17.0, *), let cmd = AetherWidgetCommand(rawValue: command) {
            Button(intent: AetherControlIntent(command: cmd)) {
                label()
            }
            .buttonStyle(.plain)
        } else if let url = URL(string: deepLink) {
            Link(destination: url) {
                label()
            }
        }
        #else
        if let url = URL(string: deepLink) {
            Link(destination: url) {
                label()
            }
        }
        #endif
    }

    private func transportPillIcon(_ name: String, height: CGFloat = 34) -> some View {
        Image(systemName: name)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 38, height: height)
            .background(Color.white.opacity(0.11))
            .clipShape(Capsule())
    }

    private func quickLinkChip(icon: String, title: String, highlighted: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
            Text(title)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(highlighted ? accentColor : .white)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(highlighted ? accentColor.opacity(0.16) : Color.white.opacity(0.08))
        .overlay(Capsule().stroke(highlighted ? accentColor.opacity(0.35) : Color.white.opacity(0.10), lineWidth: 0.7))
        .clipShape(Capsule())
    }

    @ViewBuilder
    private func artworkView(size: CGFloat, cornerRadius: CGFloat) -> some View {
        if let img = entry.artwork {
            Image(uiImage: img)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(Color.white.opacity(0.15), lineWidth: 0.8)
                )
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [accentColor.opacity(0.35), Color(hexWidget: 0x141419)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: snap.isYinYang ? "circle.lefthalf.filled" : "waveform")
                    .font(.system(size: size * 0.38, weight: .bold))
                    .foregroundStyle(accentColor)
            }
            .frame(width: size, height: size)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.12), lineWidth: 0.8)
            )
        }
    }

    fileprivate var widgetBackdrop: some View {
        GeometryReader { geo in
            ZStack {
                Color(hexWidget: 0x07070A)

                if let img = entry.artwork {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 24)
                        .scaleEffect(1.18)
                        .opacity(0.42)
                        .clipped()
                }

                RadialGradient(
                    colors: [accentColor.opacity(snap.isYinYang ? 0.22 : 0.30), Color.clear],
                    center: .topLeading,
                    startRadius: 4,
                    endRadius: max(geo.size.width, geo.size.height) * 0.9
                )

                LinearGradient(
                    colors: [Color.black.opacity(0.28), Color.black.opacity(0.76)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }

    private func widgetColor(hex: UInt32) -> Color {
        Color(hexWidget: hex)
    }
}

private extension Color {
    init(hexWidget: UInt32) {
        let r = Double((hexWidget >> 16) & 0xFF) / 255.0
        let g = Double((hexWidget >> 8) & 0xFF) / 255.0
        let b = Double(hexWidget & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1.0)
    }
}

struct AetherPlayerWidget: Widget {
    let kind: String = "AetherPlayerWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: AetherWidgetProvider()) { entry in
            let view = AetherWidgetEntryView(entry: entry)
            if #available(iOS 17.0, *) {
                view
                    .containerBackground(for: .widget) {
                        view.widgetBackdrop
                    }
            } else {
                view
                    .background(view.widgetBackdrop)
            }
        }
        .configurationDisplayName("Aether Плеер")
        .description("Управляй музыкой, запускай Мою волну и открывай любимые треки прямо с экрана домой.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct AetherWidgetBundle: WidgetBundle {
    var body: some Widget {
        AetherPlayerWidget()
    }
}
