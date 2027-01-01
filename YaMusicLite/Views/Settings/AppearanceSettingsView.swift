import PhotosUI
import SwiftUI
import UIKit

struct AppearanceSettingsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isImportingPhoto = false

    private let themeColumns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 22) {
                livePreviewCard

                // Quick one-tap Yin-Yang bundle
                yinYangQuickCard

                // Accent Style Grid
                VStack(alignment: .leading, spacing: 12) {
                    Text("Цветовой стиль")
                        .font(.headline)
                        .foregroundStyle(Theme.foreground)

                    LazyVGrid(columns: themeColumns, spacing: 10) {
                        ForEach(YMAccentTheme.allCases) { theme in
                            themeCard(theme)
                        }
                    }
                }

                // Wave Visualizer Style
                VStack(alignment: .leading, spacing: 12) {
                    Text("Визуализация Моей волны")
                        .font(.headline)
                        .foregroundStyle(Theme.foreground)

                    VStack(spacing: 8) {
                        ForEach(YMWaveVisualStyle.allCases) { style in
                            let selected = settings.waveVisualStyle == style
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                settings.waveVisualStyle = style
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: waveIcon(for: style))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(selected ? settings.accentForegroundColor : settings.accentColor)
                                        .frame(width: 34, height: 34)
                                        .background(selected ? settings.accentColor : settings.accentColor.opacity(0.14))
                                        .clipShape(Circle())

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(style.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(Theme.foreground)
                                        Text(style.subtitle)
                                            .font(.caption)
                                            .foregroundStyle(Theme.foregroundDim)
                                    }

                                    Spacer()

                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(settings.accentColor)
                                    }
                                }
                                .padding(12)
                                .background(settings.surfaceFill)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(selected ? settings.accentColor : settings.surfaceBorder, lineWidth: selected ? 1.2 : 0.8)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Custom Background & Blur
                VStack(alignment: .leading, spacing: 14) {
                    Text("Фон приложения")
                        .font(.headline)
                        .foregroundStyle(Theme.foreground)

                    Picker("Режим фона", selection: $settings.backgroundMode) {
                        ForEach(AppBackgroundMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    if settings.backgroundMode == .preset {
                        presetGrid
                    } else if settings.backgroundMode == .photo {
                        photoPickerSection
                    } else {
                        Text("Абсолютно чёрный OLED-фон - минимальный расход батареи и максимальный контраст.")
                            .font(.caption)
                            .foregroundStyle(Theme.foregroundDim)
                    }

                    if settings.hasCustomBackground {
                        blurAndDimControls
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .aetherBackground()
        .navigationTitle("Стили и фон")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: selectedPhotoItem) { newItem in
            guard let newItem else { return }
            isImportingPhoto = true
            Task {
                defer {
                    isImportingPhoto = false
                    selectedPhotoItem = nil
                }
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    let ok = await settings.saveCustomBackgroundImageData(data)
                    if ok {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        appState.showToast("Фон обновлён")
                    } else {
                        appState.showToast("Не удалось обработать фото")
                    }
                } else {
                    appState.showToast("Не удалось загрузить фото")
                }
            }
        }
    }

    // MARK: - Live Preview Card

    private var livePreviewCard: some View {
        ZStack {
            AppBackgroundView()
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

            VStack(spacing: 14) {
                HStack {
                    Text("Предпросмотр")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.foregroundDim)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.35))
                        .clipShape(Capsule())
                    Spacer()
                    Text(settings.accentTheme.title)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(settings.accentForegroundColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(settings.accentColor)
                        .clipShape(Capsule())
                }

                // Mini card mockup
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        settings.accentColor,
                                        Color(hex: settings.accentTheme.secondaryColorHex)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 44, height: 44)
                        Image(systemName: settings.accentTheme.isDualTone ? "circle.lefthalf.filled" : "waveform")
                            .font(.headline.bold())
                            .foregroundStyle(settings.accentForegroundColor)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(player.currentTrack?.title ?? "Aether OLED")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.foreground)
                            .lineLimit(1)
                        Text(player.currentTrack?.artistNames ?? "Твой звук и атмосфера")
                            .font(.caption)
                            .foregroundStyle(Theme.foregroundDim)
                            .lineLimit(1)
                    }

                    Spacer()

                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .foregroundStyle(settings.accentColor)
                }
                .padding(12)
                .background(settings.surfaceFill)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(settings.surfaceBorder, lineWidth: 0.9)
                )
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(16)
        }
        .frame(height: 150)
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(settings.surfaceBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: - One-Tap Yin-Yang Bundle

    private var yinYangQuickCard: some View {
        let isFullYinYang = settings.accentTheme == .yinYang
            && settings.waveVisualStyle == .yinYang
            && settings.backgroundMode == .preset
            && settings.backgroundPreset == .yinYang

        return Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(.easeInOut(duration: 0.28)) {
                settings.accentTheme = .yinYang
                settings.waveVisualStyle = .yinYang
                settings.backgroundMode = .preset
                settings.backgroundPreset = .yinYang
                settings.backgroundBlurRadius = 22
                settings.backgroundDimOpacity = 0.56
            }
            appState.showToast("Стиль «Инь и Янь» применён")
        } label: {
            HStack(spacing: 14) {
                yinYangBadge(size: 40)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Полный стиль «Инь и Янь»")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Theme.foreground)
                    Text("Чёрно-белый контраст + сфера Инь-Янь + лунный фон")
                        .font(.caption)
                        .foregroundStyle(Theme.foregroundDim)
                        .lineLimit(2)
                }

                Spacer(minLength: 6)

                Text(isFullYinYang ? "Активен" : "Включить")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(isFullYinYang ? Color.black : Color.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(isFullYinYang ? Color.white : Color.white.opacity(0.14))
                    .clipShape(Capsule())
            }
            .padding(14)
            .background(
                LinearGradient(
                    colors: [Color.white.opacity(0.10), Color(hex: 0x0B0B0E).opacity(0.9)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(isFullYinYang ? 0.55 : 0.18), lineWidth: isFullYinYang ? 1.3 : 0.9)
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Theme Card

    private func themeCard(_ theme: YMAccentTheme) -> some View {
        let selected = settings.accentTheme == theme
        let accent = Color(hex: theme.colorHex)

        return Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.easeInOut(duration: 0.2)) {
                settings.accentTheme = theme
            }
        } label: {
            HStack(spacing: 10) {
                if theme.isDualTone {
                    yinYangBadge(size: 26)
                } else {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [accent, Color(hex: theme.secondaryColorHex)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 26, height: 26)
                        .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 0.8))
                }

                Text(theme.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.foreground)
                    .lineLimit(1)

                Spacer(minLength: 2)

                if selected {
                    Image(systemName: "checkmark")
                        .font(.caption2.bold())
                        .foregroundStyle(accent)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(settings.surfaceFill)
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .stroke(selected ? accent : settings.surfaceBorder, lineWidth: selected ? 1.3 : 0.8)
            )
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Background Presets & Photo Picker

    private var presetGrid: some View {
        LazyVGrid(columns: themeColumns, spacing: 10) {
            ForEach(AppBackgroundPreset.allCases) { preset in
                let selected = settings.backgroundPreset == preset
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    withAnimation(.easeInOut(duration: 0.25)) {
                        settings.backgroundPreset = preset
                    }
                } label: {
                    ZStack(alignment: .bottomLeading) {
                        LinearGradient(
                            colors: preset.previewColors.map { Color(hex: $0) },
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .frame(height: 64)

                        Color.black.opacity(0.28)

                        HStack {
                            Text(preset.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(settings.accentColor)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.bottom, 8)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(selected ? settings.accentColor : settings.surfaceBorder, lineWidth: selected ? 1.5 : 0.8)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var photoPickerSection: some View {
        let accent = settings.accentColor
        let accentFg = settings.accentForegroundColor
        let hasPhoto = settings.customBackgroundImage != nil
        let importing = isImportingPhoto

        return VStack(spacing: 10) {
            PhotosPicker(
                selection: $selectedPhotoItem,
                matching: .images,
                photoLibrary: .shared()
            ) {
                HStack(spacing: 10) {
                    if importing {
                        ProgressView().tint(accentFg)
                    } else {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.subheadline.weight(.semibold))
                    }
                    Text(hasPhoto ? "Заменить фото фона" : "Выбрать фото из галереи")
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(accentFg)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(accent)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
            .buttonStyle(.plain)

            if settings.customBackgroundImage != nil {
                Button(role: .destructive) {
                    settings.clearCustomBackgroundPhoto()
                    appState.showToast("Фото фона удалено")
                } label: {
                    Label("Убрать своё фото", systemImage: "trash")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.danger)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Theme.danger.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                Text("Выбери любую картинку - она автоматически сжимается, размывается и не нагружает память.")
                    .font(.caption)
                    .foregroundStyle(Theme.foregroundDim)
            }
        }
    }

    // MARK: - Blur & Dim Sliders

    private var blurAndDimControls: some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Размытие фона", systemImage: "drop.halffull")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.foreground)
                    Spacer()
                    Text("\(Int(settings.backgroundBlurRadius.rounded())) pt")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(settings.accentColor)
                }
                Slider(value: $settings.backgroundBlurRadius, in: 0...45, step: 1)
                    .tint(settings.accentColor)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Label("Затемнение", systemImage: "moon.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.foreground)
                    Spacer()
                    Text("\(Int((settings.backgroundDimOpacity * 100).rounded()))%")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(settings.accentColor)
                }
                Slider(value: $settings.backgroundDimOpacity, in: 0.20...0.90, step: 0.02)
                    .tint(settings.accentColor)
            }
        }
        .padding(14)
        .background(settings.surfaceFill)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(settings.surfaceBorder, lineWidth: 0.8)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func yinYangBadge(size: CGFloat) -> some View {
        Canvas { ctx, sz in
            let r = min(sz.width, sz.height) / 2
            let c = CGPoint(x: sz.width / 2, y: sz.height / 2)
            let full = CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)
            ctx.fill(Path(ellipseIn: full), with: .color(.white))

            var darkHalf = Path()
            darkHalf.addArc(center: c, radius: r, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
            darkHalf.addArc(center: CGPoint(x: c.x, y: c.y + r / 2), radius: r / 2, startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: false)
            darkHalf.addArc(center: CGPoint(x: c.x, y: c.y - r / 2), radius: r / 2, startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true)
            darkHalf.closeSubpath()
            ctx.fill(darkHalf, with: .color(Color(hex: 0x0A0A0D)))

            let dotR = r * 0.16
            ctx.fill(
                Path(ellipseIn: CGRect(x: c.x - dotR, y: c.y - r / 2 - dotR, width: dotR * 2, height: dotR * 2)),
                with: .color(Color(hex: 0x0A0A0D))
            )
            ctx.fill(
                Path(ellipseIn: CGRect(x: c.x - dotR, y: c.y + r / 2 - dotR, width: dotR * 2, height: dotR * 2)),
                with: .color(.white)
            )
            ctx.stroke(Path(ellipseIn: full), with: .color(Color.white.opacity(0.45)), lineWidth: 1)
        }
        .frame(width: size, height: size)
    }

    private func waveIcon(for style: YMWaveVisualStyle) -> String {
        switch style {
        case .orb: return "sparkles"
        case .yinYang: return "circle.lefthalf.filled"
        case .aurora: return "wind"
        case .bar: return "waveform"
        }
    }
}
