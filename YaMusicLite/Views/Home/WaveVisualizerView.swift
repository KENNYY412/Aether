import SwiftUI

struct WaveVisualizerView: View {
    let style: YMWaveVisualStyle
    let accentColor: Color
    let accentForegroundColor: Color
    let activeTitle: String
    let subtitle: String
    let isWavePlaying: Bool
    let isLoading: Bool
    let isVisible: Bool
    let onPlayToggle: () -> Void
    let onOpenSettings: () -> Void

    @State private var pulse = false
    @State private var drift = false

    var body: some View {
        Group {
            switch style {
            case .orb:
                orbStyle
            case .aurora:
                auroraStyle
            case .bar:
                barStyle
            }
        }
        .onAppear {
            updateAnimationState(active: isVisible)
        }
        .onChange(of: isVisible) { visible in
            updateAnimationState(active: visible)
        }
    }

    private func updateAnimationState(active: Bool) {
        if active {
            withAnimation(.easeInOut(duration: 3.4).repeatForever(autoreverses: true)) {
                pulse = true
            }
            withAnimation(.easeInOut(duration: 5.2).repeatForever(autoreverses: true)) {
                drift = true
            }
        } else {
            withAnimation(.linear(duration: 0.15)) {
                pulse = false
                drift = false
            }
        }
    }

    // MARK: - 1. Soor OLED Glowing Orb (Screenshot #5)

    private var orbStyle: some View {
        VStack(spacing: 14) {
            ZStack {
                // Soft outer ambient halo
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                accentColor.opacity(isWavePlaying ? 0.34 : 0.22),
                                accentColor.opacity(0.08),
                                Color.clear
                            ],
                            center: .center,
                            startRadius: 24,
                            endRadius: 96
                        )
                    )
                    .frame(width: 192, height: 192)
                    .scaleEffect(pulse ? (isWavePlaying ? 1.09 : 1.03) : 0.96)

                // Swirling organic energy lobes inside the sphere
                ZStack {
                    Ellipse()
                        .fill(accentColor.opacity(0.28))
                        .frame(width: 112, height: 68)
                        .rotationEffect(.degrees(drift ? 36 : -24))
                        .blur(radius: 14)

                    Ellipse()
                        .fill(Color.white.opacity(0.22))
                        .frame(width: 96, height: 54)
                        .rotationEffect(.degrees(drift ? -48 : 30))
                        .blur(radius: 12)

                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color.black.opacity(0.85),
                                    Color.black.opacity(0.45),
                                    accentColor.opacity(0.32)
                                ],
                                center: .center,
                                startRadius: 8,
                                endRadius: 62
                            )
                        )
                        .frame(width: 118, height: 118)
                }
                .drawingGroup()
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .stroke(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(0.45),
                                    accentColor.opacity(0.55),
                                    Color.white.opacity(0.12)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 1.2
                        )
                )
                .shadow(color: accentColor.opacity(0.35), radius: 22, y: 4)

                // Center Play / Pause Icon
                if isLoading {
                    ProgressView()
                        .tint(.white)
                        .scaleEffect(1.15)
                } else {
                    Image(systemName: isWavePlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 32, weight: .bold))
                        .foregroundStyle(Color.white)
                        .offset(x: isWavePlaying ? 0 : 2.5)
                        .shadow(color: .black.opacity(0.5), radius: 8)
                }
            }
            .contentShape(Circle())
            .onTapGesture(perform: onPlayToggle)

            HStack(spacing: 8) {
                Text(activeTitle)
                    .font(.title3.bold())
                    .foregroundStyle(Theme.foreground)

                Button(action: onOpenSettings) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.foregroundDim)
                        .padding(7)
                        .background(Theme.surface2)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    // MARK: - 2. Mashiro Wide Aurora Flow (Screenshot #6)

    private var auroraStyle: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(hex: 0x0E0E12))

            // Flowing aurora wave ribbons
            ZStack {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [accentColor.opacity(0.45), Color.white.opacity(0.18), accentColor.opacity(0.12)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 280, height: 64)
                    .rotationEffect(.degrees(drift ? -9 : 7))
                    .offset(x: drift ? 28 : -28, y: -12)
                    .blur(radius: 26)

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.16), accentColor.opacity(0.42), Color.clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 250, height: 52)
                    .rotationEffect(.degrees(drift ? 11 : -8))
                    .offset(x: drift ? -24 : 24, y: 18)
                    .blur(radius: 22)
            }
            .scaleEffect(pulse ? 1.05 : 0.97)
            .drawingGroup()

            VStack(spacing: 12) {
                HStack {
                    Spacer()
                    Button(action: onOpenSettings) {
                        HStack(spacing: 5) {
                            Image(systemName: "slider.horizontal.3")
                            Text("Настроить")
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.foreground)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(Color.black.opacity(0.35))
                        .overlay(Capsule().stroke(Color.white.opacity(0.12), lineWidth: 0.8))
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button(action: onPlayToggle) {
                    HStack(spacing: 10) {
                        if isLoading {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: isWavePlaying ? "pause.fill" : "play.fill")
                                .font(.title2.bold())
                                .foregroundStyle(Color.white)
                        }
                        Text(activeTitle)
                            .font(.title2.bold())
                            .foregroundStyle(Color.white)
                    }
                }
                .buttonStyle(.plain)

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Theme.foregroundDim)
                    .lineLimit(1)
            }
            .padding(18)
        }
        .frame(height: 158)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(Color.white.opacity(0.09), lineWidth: 1)
        )
    }

    // MARK: - 3. Compact Wave Bar (Screenshot #7)

    private var barStyle: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(hex: 0x121216))

            HStack {
                Spacer()
                Ellipse()
                    .fill(accentColor.opacity(0.32))
                    .frame(width: 160, height: 56)
                    .blur(radius: 22)
                    .offset(x: drift ? -10 : 12)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(activeTitle)
                        .font(.headline.bold())
                        .foregroundStyle(Theme.foreground)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.foregroundDim)
                        .lineLimit(1)
                }

                Spacer()

                Button(action: onOpenSettings) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                        .frame(width: 34, height: 34)
                        .background(Color.white.opacity(0.07))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                Button(action: onPlayToggle) {
                    ZStack {
                        Circle()
                            .fill(accentColor)
                            .frame(width: 42, height: 42)
                        if isLoading {
                            ProgressView().tint(accentForegroundColor)
                        } else {
                            Image(systemName: isWavePlaying ? "pause.fill" : "play.fill")
                                .font(.subheadline.bold())
                                .foregroundStyle(accentForegroundColor)
                                .offset(x: isWavePlaying ? 0 : 1)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}
