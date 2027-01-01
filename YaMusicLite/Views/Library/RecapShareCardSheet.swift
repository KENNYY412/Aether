import SwiftUI
import UIKit

enum RecapCardStyle: String, CaseIterable, Identifiable {
    case aetherNeon
    case yinYang
    case topCover
    case warmVinyl

    var id: String { rawValue }

    var title: String {
        switch self {
        case .aetherNeon: return "Aether Неон"
        case .yinYang: return "Инь и Янь"
        case .topCover: return "Обложка №1"
        case .warmVinyl: return "Тёплый винил"
        }
    }
}

private struct ShareImagePayload: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct RecapShareCardSheet: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var stats = ListeningStatsStore.shared
    @Environment(\.dismiss) private var dismiss

    @State private var selectedMonthKey: String?
    @State private var selectedStyle: RecapCardStyle = .aetherNeon
    @State private var loadedImages: [String: UIImage] = [:]
    @State private var isPreparingImage = false
    @State private var sharePayload: ShareImagePayload?

    init(initialMonthKey: String? = nil) {
        _selectedMonthKey = State(initialValue: initialMonthKey)
    }

    private var summary: ListeningRecapSummary {
        stats.recap(forMonthKey: selectedMonthKey)
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    // Period selector pills
                    periodSelector

                    // Card visual style picker
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(RecapCardStyle.allCases) { style in
                                let active = selectedStyle == style
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        selectedStyle = style
                                    }
                                } label: {
                                    Text(style.title)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(active ? settings.accentForegroundColor : Theme.foregroundDim)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 7)
                                        .background(active ? settings.accentColor : Theme.surface)
                                        .overlay(Capsule().stroke(active ? Color.clear : Theme.line, lineWidth: 0.8))
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    if summary.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "sparkles.rectangle.stack")
                                .font(.system(size: 40))
                                .foregroundStyle(Theme.foregroundFaint)
                            Text("Пока мало данных для итогов")
                                .font(.headline)
                                .foregroundStyle(Theme.foreground)
                            Text("Послушай несколько треков в Aether - карточка с твоим топом артистов, треков и часами прослушивания соберётся автоматически.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.foregroundDim)
                                .multilineTextAlignment(.center)
                        }
                        .padding(24)
                        .frame(maxWidth: .infinity)
                        .background(Theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .padding(.horizontal, 16)
                    } else {
                        // Live scaled 9:16 Share Card Preview
                        RecapCardCanvasView(
                            summary: summary,
                            style: selectedStyle,
                            accentColor: settings.accentColor,
                            accentForegroundColor: settings.accentForegroundColor,
                            userName: appState.profile?.displayName,
                            images: loadedImages
                        )
                        .frame(width: 340, height: 604)
                        .clipped()
                        .dynamicTypeSize(.medium)
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 28, style: .continuous)
                                .stroke(Color.white.opacity(0.16), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.55), radius: 22, y: 12)
                    }

                    // Export Actions
                    VStack(spacing: 10) {
                        Button {
                            Task { await renderAndShare() }
                        } label: {
                            HStack(spacing: 8) {
                                if isPreparingImage {
                                    ProgressView().tint(settings.accentForegroundColor)
                                } else {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.subheadline.weight(.bold))
                                }
                                Text("Поделиться карточкой (Stories / PNG)")
                                    .font(.subheadline.weight(.bold))
                            }
                            .foregroundStyle(settings.accentForegroundColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(settings.accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isPreparingImage || summary.isEmpty)

                        Button {
                            Task { await renderAndCopyToPasteboard() }
                        } label: {
                            Label("Скопировать картинку в буфер", systemImage: "doc.on.doc")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.foreground)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Theme.surface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous)
                                        .stroke(Theme.line, lineWidth: 0.9)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .disabled(isPreparingImage || summary.isEmpty)
                    }
                    .padding(.horizontal, 16)
                }
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Итоги · Share Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .overlay(alignment: .top) {
                ToastOverlayView(message: appState.toastMessage)
                    .animation(.easeInOut(duration: 0.22), value: appState.toastMessage)
            }
            .sheet(item: $sharePayload) { payload in
                ShareActivitySheet(items: [payload.image])
                    .ignoresSafeArea()
            }
            .task(id: selectedMonthKey ?? "all") {
                await preloadArtworks()
            }
        }
        .preferredColorScheme(.dark)
        .tint(settings.accentColor)
    }

    private var periodSelector: some View {
        let months = stats.availableMonthKeys
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(months, id: \.self) { key in
                    let active = selectedMonthKey == key
                    Button {
                        selectedMonthKey = key
                    } label: {
                        Text(stats.displayTitle(forMonthKey: key))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(active ? Color.white : Theme.foregroundDim)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(active ? Theme.elevated : Theme.surface)
                            .overlay(Capsule().stroke(active ? settings.accentColor : Theme.line, lineWidth: active ? 1.1 : 0.8))
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                let allActive = selectedMonthKey == nil
                Button {
                    selectedMonthKey = nil
                } label: {
                    Text("Всё время")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(allActive ? Color.white : Theme.foregroundDim)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(allActive ? Theme.elevated : Theme.surface)
                        .overlay(Capsule().stroke(allActive ? settings.accentColor : Theme.line, lineWidth: allActive ? 1.1 : 0.8))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
        }
    }

    private func preloadArtworks() async {
        var urls: [String] = []
        if let u = summary.topArtists.first?.coverURL { urls.append(u) }
        for t in summary.topTracks.prefix(5) {
            if let u = t.coverURL { urls.append(u) }
        }
        let missing = Array(Set(urls)).filter { loadedImages[$0] == nil }
        guard !missing.isEmpty else { return }

        await withTaskGroup(of: (String, UIImage?).self) { group in
            for urlStr in missing {
                group.addTask {
                    let img = await ImageCache.shared.image(for: urlStr)
                    return (urlStr, img)
                }
            }
            for await (urlStr, img) in group {
                if let img {
                    loadedImages[urlStr] = img
                }
            }
        }
    }

    @MainActor
    private func renderCardPNG() async -> UIImage? {
        isPreparingImage = true
        defer { isPreparingImage = false }
        await preloadArtworks()

        let card = RecapCardCanvasView(
            summary: summary,
            style: selectedStyle,
            accentColor: settings.accentColor,
            accentForegroundColor: settings.accentForegroundColor,
            userName: appState.profile?.displayName,
            images: loadedImages
        )
        .frame(width: 360, height: 640)
        .clipped()
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.medium)

        let renderer = ImageRenderer(content: card)
        renderer.scale = 3.0 // 1080 x 1920 crisp Stories PNG
        renderer.isOpaque = true
        return renderer.uiImage
    }

    private func renderAndShare() async {
        guard let image = await renderCardPNG() else {
            appState.showToast("Не удалось сформировать карточку")
            return
        }
        sharePayload = ShareImagePayload(image: image)
    }

    private func renderAndCopyToPasteboard() async {
        guard let image = await renderCardPNG() else {
            appState.showToast("Не удалось сформировать карточку")
            return
        }
        UIPasteboard.general.image = image
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        appState.showToast("Карточка скопирована в буфер")
    }
}

// MARK: - Pure SwiftUI Canvas (safe for ImageRenderer -> 1080x1920 PNG)

private struct RecapCardCanvasView: View {
    let summary: ListeningRecapSummary
    let style: RecapCardStyle
    let accentColor: Color
    let accentForegroundColor: Color
    let userName: String?
    let images: [String: UIImage]

    private var effectiveAccent: Color {
        switch style {
        case .aetherNeon: return accentColor
        case .yinYang: return Color.white
        case .topCover: return Color.white
        case .warmVinyl: return Color(hex: 0xFB923C)
        }
    }

    private var effectiveAccentForeground: Color {
        switch style {
        case .aetherNeon: return accentForegroundColor
        case .yinYang, .topCover: return Color.black
        case .warmVinyl: return Color.white
        }
    }

    var body: some View {
        ZStack {
            backdropLayer

            VStack(alignment: .leading, spacing: 16) {
                // Header
                HStack(alignment: .center) {
                    HStack(spacing: 6) {
                        Image(systemName: style == .yinYang ? "circle.lefthalf.filled" : "waveform")
                            .font(.caption.bold())
                        Text("AETHER")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .tracking(1.6)
                    }
                    .foregroundStyle(effectiveAccent)

                    Spacer()

                    Text(summary.vibeBadge)
                        .font(.system(size: 9, weight: .heavy))
                        .tracking(0.8)
                        .foregroundStyle(effectiveAccentForeground)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(effectiveAccent)
                        .clipShape(Capsule())
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("Итоги · \(summary.periodTitle)")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if let userName, !userName.isEmpty {
                        Text(userName)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.white.opacity(0.62))
                    }
                }

                // Hero #1 Artist Card
                if let topArtist = summary.topArtists.first {
                    HStack(spacing: 12) {
                        artworkThumb(url: topArtist.coverURL, size: 62, cornerRadius: 31, fallbackIcon: "person.fill")
                            .overlay(Circle().stroke(effectiveAccent.opacity(0.6), lineWidth: 1.4))

                        VStack(alignment: .leading, spacing: 3) {
                            Text("АРТИСТ №1")
                                .font(.system(size: 9, weight: .bold))
                                .tracking(1.1)
                                .foregroundStyle(effectiveAccent)
                            Text(topArtist.name)
                                .font(.title3.bold())
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text("\(topArtist.plays) \(YMTimeFormat.plural(topArtist.plays, one: "прослушивание", few: "прослушивания", many: "прослушиваний")) · \(formattedTime(topArtist.totalSeconds))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(Color.white.opacity(0.68))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(12)
                    .background(Color.white.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: 0.9)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                // Top 5 Tracks
                if !summary.topTracks.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("ТОП ТРЕКОВ")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(1.1)
                            .foregroundStyle(Color.white.opacity(0.55))

                        VStack(spacing: 7) {
                            ForEach(Array(summary.topTracks.prefix(5).enumerated()), id: \.element.id) { idx, track in
                                HStack(spacing: 10) {
                                    Text("\(idx + 1)")
                                        .font(.caption.bold().monospacedDigit())
                                        .foregroundStyle(idx == 0 ? effectiveAccent : Color.white.opacity(0.55))
                                        .frame(width: 14)

                                    artworkThumb(url: track.coverURL, size: 32, cornerRadius: 7, fallbackIcon: "music.note")

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(track.title)
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text(track.artistNames)
                                            .font(.system(size: 10))
                                            .foregroundStyle(Color.white.opacity(0.60))
                                            .lineLimit(1)
                                    }

                                    Spacer(minLength: 4)

                                    Text("\(track.plays)×")
                                        .font(.caption2.bold().monospacedDigit())
                                        .foregroundStyle(Color.white.opacity(0.75))
                                }
                            }
                        }
                    }
                    .padding(12)
                    .background(Color.black.opacity(0.32))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(Color.white.opacity(0.10), lineWidth: 0.8)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                // Compact Top Artists strip (#2..#5)
                if summary.topArtists.count > 1 {
                    let rest = summary.topArtists.dropFirst().prefix(4).map(\.name).joined(separator: " · ")
                    VStack(alignment: .leading, spacing: 3) {
                        Text("ТАКЖЕ В ТОПЕ")
                            .font(.system(size: 9, weight: .bold))
                            .tracking(1.0)
                            .foregroundStyle(Color.white.opacity(0.48))
                        Text(rest)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.white.opacity(0.84))
                            .lineLimit(2)
                    }
                }

                Spacer(minLength: 4)

                // Bottom big metrics bar
                HStack(spacing: 8) {
                    metricPill(value: formattedTime(summary.totalSeconds), label: "Слушал")
                    metricPill(value: "\(summary.totalPlays)", label: "Треков")
                    metricPill(value: "\(summary.uniqueArtistsCount)", label: "Артистов")
                }
            }
            .padding(20)
        }
    }

    @ViewBuilder
    private var backdropLayer: some View {
        switch style {
        case .aetherNeon:
            ZStack {
                Color(hex: 0x06060A)
                RadialGradient(
                    colors: [accentColor.opacity(0.55), Color.clear],
                    center: UnitPoint(x: 0.15, y: 0.12),
                    startRadius: 10,
                    endRadius: 320
                )
                RadialGradient(
                    colors: [accentColor.opacity(0.35), Color.clear],
                    center: UnitPoint(x: 0.88, y: 0.86),
                    startRadius: 10,
                    endRadius: 300
                )
            }

        case .yinYang:
            ZStack {
                Color(hex: 0x050507)
                RadialGradient(
                    colors: [Color.white.opacity(0.38), Color(hex: 0x71717A).opacity(0.14), Color.clear],
                    center: UnitPoint(x: 0.85, y: 0.12),
                    startRadius: 10,
                    endRadius: 320
                )
                LinearGradient(
                    colors: [Color.white.opacity(0.10), Color.clear, Color.black.opacity(0.7)],
                    startPoint: .topTrailing,
                    endPoint: .bottomLeading
                )
            }

        case .topCover:
            ZStack {
                Color(hex: 0x09090D)
                if let url = summary.topTracks.first?.coverURL ?? summary.topArtists.first?.coverURL,
                   let img = images[url] {
                    Color.clear
                        .overlay {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .blur(radius: 26)
                                .scaleEffect(1.2)
                        }
                        .clipped()
                }
                LinearGradient(
                    colors: [Color.black.opacity(0.55), Color.black.opacity(0.78)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }

        case .warmVinyl:
            ZStack {
                Color(hex: 0x0C0805)
                RadialGradient(
                    colors: [Color(hex: 0xEA580C).opacity(0.52), Color.clear],
                    center: UnitPoint(x: 0.2, y: 0.18),
                    startRadius: 10,
                    endRadius: 320
                )
                RadialGradient(
                    colors: [Color(hex: 0xB45309).opacity(0.45), Color.clear],
                    center: UnitPoint(x: 0.85, y: 0.82),
                    startRadius: 10,
                    endRadius: 300
                )
            }
        }
    }

    @ViewBuilder
    private func artworkThumb(url: String?, size: CGFloat, cornerRadius: CGFloat, fallbackIcon: String) -> some View {
        if let url, let img = images[url] {
            Image(uiImage: img)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.white.opacity(0.10))
                Image(systemName: fallbackIcon)
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.55))
            }
            .frame(width: size, height: size)
        }
    }

    private func metricPill(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.subheadline.bold().monospacedDigit())
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.58))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.08))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 0.8)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func formattedTime(_ seconds: Double) -> String {
        let totalMinutes = Int(seconds / 60)
        if totalMinutes >= 60 {
            let h = totalMinutes / 60
            let m = totalMinutes % 60
            return m > 0 ? "\(h)ч \(m)м" : "\(h)ч"
        }
        if totalMinutes >= 1 {
            return "\(totalMinutes) мин"
        }
        return "\(Int(seconds)) сек"
    }
}

private struct ShareActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
