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
            case .yinYang:
                yinYangStyle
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
        let needsSwiftUIAnimation = (style == .aurora || style == .bar)
        if active && needsSwiftUIAnimation {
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

    // MARK: - 1. Living OLED Audio Orb (60fps Metal Canvas with radial soundbars, ripples & plasma)

    private var orbStyle: some View {
        VStack(spacing: 12) {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isVisible)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let energy: Double = isWavePlaying ? 1.0 : (isLoading ? 0.65 : 0.22)
                let beat: Double = isWavePlaying
                    ? (0.5 + 0.5 * sin(t * 4.2) * 0.65 + 0.35 * sin(t * 7.8 + 0.7))
                    : (0.5 + 0.5 * sin(t * 1.4))

                ZStack {
                    Canvas { ctx, size in
                        let center = CGPoint(x: size.width / 2, y: size.height / 2)
                        let baseR: CGFloat = 58 + CGFloat(beat * 5.0 * energy)

                        // 1. Expanding ambient pulse ripples when wave is active
                        if isWavePlaying || isLoading {
                            for ring in 0..<2 {
                                let phase = (t * (isWavePlaying ? 0.42 : 0.28) + Double(ring) * 0.5).truncatingRemainder(dividingBy: 1.0)
                                let radius = baseR + CGFloat(phase * 46.0)
                                let alpha = (1.0 - phase) * (isWavePlaying ? 0.34 : 0.2)
                                let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                                ctx.stroke(
                                    Path(ellipseIn: rect),
                                    with: .color(accentColor.opacity(alpha)),
                                    lineWidth: CGFloat(2.0 - phase * 1.2)
                                )
                            }
                        }

                        // 2. Soft breathing outer aura
                        let auraR: CGFloat = 94 + CGFloat(beat * 8.0 * energy)
                        let auraRect = CGRect(x: center.x - auraR, y: center.y - auraR, width: auraR * 2, height: auraR * 2)
                        ctx.fill(
                            Path(ellipseIn: auraRect),
                            with: .radialGradient(
                                Gradient(colors: [
                                    accentColor.opacity(isWavePlaying ? 0.38 : 0.22),
                                    accentColor.opacity(isWavePlaying ? 0.12 : 0.05),
                                    Color.clear
                                ]),
                                center: center,
                                startRadius: 28,
                                endRadius: auraR
                            )
                        )

                        // 3. Radial 36-bar organic audio spectrum ring around the sphere
                        let barCount = 36
                        for i in 0..<barCount {
                            let angle = (Double(i) / Double(barCount)) * .pi * 2.0 + t * (isWavePlaying ? 0.32 : 0.08)
                            let wave1 = sin(Double(i) * 0.7 + t * 5.6)
                            let wave2 = cos(Double(i) * 1.3 - t * 3.9)
                            let wave3 = sin(Double(i) * 2.1 + t * 8.4)
                            let amp = max(0.0, (wave1 * 0.45 + wave2 * 0.35 + wave3 * 0.2 + 1.0) * 0.5)
                            let barLen: CGFloat = isWavePlaying
                                ? CGFloat(4.0 + amp * 17.0)
                                : (isLoading ? CGFloat(3.0 + amp * 8.0) : CGFloat(2.0 + amp * 3.0))

                            let innerR = baseR + 3
                            let outerR = innerR + barLen
                            let p1 = CGPoint(
                                x: center.x + CGFloat(cos(angle)) * innerR,
                                y: center.y + CGFloat(sin(angle)) * innerR
                            )
                            let p2 = CGPoint(
                                x: center.x + CGFloat(cos(angle)) * outerR,
                                y: center.y + CGFloat(sin(angle)) * outerR
                            )
                            var barPath = Path()
                            barPath.move(to: p1)
                            barPath.addLine(to: p2)
                            let barOpacity = isWavePlaying ? (0.32 + amp * 0.58) : 0.24
                            ctx.stroke(
                                barPath,
                                with: .color(accentColor.opacity(barOpacity)),
                                style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                            )
                        }

                        // 4. Orbiting ambient sparks
                        let sparkCount = 10
                        for i in 0..<sparkCount {
                            let speed = (i % 2 == 0 ? 1.0 : -0.8) * (isWavePlaying ? 0.55 : 0.18)
                            let angle = Double(i) * (.pi * 2.0 / Double(sparkCount)) + t * speed
                            let orbitR = baseR + CGFloat(14 + (i % 3) * 11) + CGFloat(sin(t * 2.2 + Double(i)) * 4.0)
                            let pt = CGPoint(
                                x: center.x + CGFloat(cos(angle)) * orbitR,
                                y: center.y + CGFloat(sin(angle)) * orbitR
                            )
                            let twinkle = 0.25 + 0.75 * abs(sin(t * 2.5 + Double(i) * 1.1))
                            let dotSize: CGFloat = (i % 3 == 0) ? 3.2 : 2.1
                            let dotRect = CGRect(x: pt.x - dotSize / 2, y: pt.y - dotSize / 2, width: dotSize, height: dotSize)
                            ctx.fill(
                                Path(ellipseIn: dotRect),
                                with: .color(Color.white.opacity(twinkle * (isWavePlaying ? 0.65 : 0.25)))
                            )
                        }

                        // 5. Core dark glass sphere with internal plasma lobes
                        let coreRect = CGRect(x: center.x - baseR, y: center.y - baseR, width: baseR * 2, height: baseR * 2)
                        ctx.fill(
                            Path(ellipseIn: coreRect),
                            with: .radialGradient(
                                Gradient(colors: [
                                    Color(hex: 0x16141F),
                                    Color(hex: 0x0A090F),
                                    accentColor.opacity(isWavePlaying ? 0.45 : 0.25)
                                ]),
                                center: center,
                                startRadius: 6,
                                endRadius: baseR
                            )
                        )

                        // Clipped plasma ribbons inside the sphere
                        var clipped = ctx
                        clipped.clip(to: Path(ellipseIn: coreRect))
                        for lobe in 0..<3 {
                            let a = t * (isWavePlaying ? 1.25 : 0.45) * (lobe == 1 ? -0.85 : 1.0) + Double(lobe) * 2.1
                            let ox = CGFloat(cos(a) * 20.0)
                            let oy = CGFloat(sin(a * 1.2) * 18.0)
                            let lobeR: CGFloat = (lobe == 0 ? 44 : 36) + CGFloat(beat * 6.0 * energy)
                            let lobeCenter = CGPoint(x: center.x + ox, y: center.y + oy)
                            let lobeRect = CGRect(x: lobeCenter.x - lobeR, y: lobeCenter.y - lobeR, width: lobeR * 2, height: lobeR * 2)
                            let lobeColor = (lobe == 2) ? Color.white : accentColor
                            clipped.fill(
                                Path(ellipseIn: lobeRect),
                                with: .radialGradient(
                                    Gradient(colors: [
                                        lobeColor.opacity(lobe == 2 ? 0.24 : (isWavePlaying ? 0.42 : 0.24)),
                                        Color.clear
                                    ]),
                                    center: lobeCenter,
                                    startRadius: 2,
                                    endRadius: lobeR
                                )
                            )
                        }

                        // Specular rim stroke
                        ctx.stroke(
                            Path(ellipseIn: coreRect),
                            with: .linearGradient(
                                Gradient(colors: [
                                    Color.white.opacity(0.5),
                                    accentColor.opacity(isWavePlaying ? 0.85 : 0.55),
                                    Color.white.opacity(0.14)
                                ]),
                                startPoint: CGPoint(x: coreRect.minX, y: coreRect.minY),
                                endPoint: CGPoint(x: coreRect.maxX, y: coreRect.maxY)
                            ),
                            lineWidth: 1.3
                        )
                    }
                    .frame(width: 214, height: 214)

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
                            .shadow(color: .black.opacity(0.55), radius: 8)
                    }
                }
            }
            .contentShape(Circle())
            .onTapGesture(perform: onPlayToggle)

            VStack(spacing: 4) {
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

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Theme.foregroundDim)
                    .lineLimit(1)
                    .padding(.horizontal, 16)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
    }

    // MARK: - 1B. Living Yin-Yang OLED Visualizer (60fps Metal Canvas)

    private var yinYangStyle: some View {
        VStack(spacing: 12) {
            TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isVisible)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate
                let energy: Double = isWavePlaying ? 1.0 : (isLoading ? 0.65 : 0.25)
                let beat: Double = isWavePlaying
                    ? (0.5 + 0.5 * sin(t * 4.0) * 0.65 + 0.35 * sin(t * 7.2 + 0.5))
                    : (0.5 + 0.5 * sin(t * 1.2))
                let rotation = t * (isWavePlaying ? 0.55 : 0.14)

                ZStack {
                    Canvas { ctx, size in
                        let center = CGPoint(x: size.width / 2, y: size.height / 2)
                        let baseR: CGFloat = 58 + CGFloat(beat * 4.5 * energy)

                        // 1. Expanding monochrome pulse rings
                        if isWavePlaying || isLoading {
                            for ring in 0..<2 {
                                let phase = (t * (isWavePlaying ? 0.38 : 0.24) + Double(ring) * 0.5).truncatingRemainder(dividingBy: 1.0)
                                let radius = baseR + CGFloat(phase * 44.0)
                                let alpha = (1.0 - phase) * (isWavePlaying ? 0.32 : 0.18)
                                let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                                ctx.stroke(
                                    Path(ellipseIn: rect),
                                    with: .color(Color.white.opacity(alpha)),
                                    lineWidth: CGFloat(1.8 - phase * 1.0)
                                )
                            }
                        }

                        // 2. Dual-polarity soft halo (silver-white glow)
                        let auraR: CGFloat = 94 + CGFloat(beat * 7.0 * energy)
                        let auraRect = CGRect(x: center.x - auraR, y: center.y - auraR, width: auraR * 2, height: auraR * 2)
                        ctx.fill(
                            Path(ellipseIn: auraRect),
                            with: .radialGradient(
                                Gradient(colors: [
                                    Color.white.opacity(isWavePlaying ? 0.24 : 0.13),
                                    Color.white.opacity(0.05),
                                    Color.clear
                                ]),
                                center: center,
                                startRadius: 30,
                                endRadius: auraR
                            )
                        )

                        // 3. Alternating light/dark radial spectrum bars around the rim
                        let barCount = 36
                        for i in 0..<barCount {
                            let angle = (Double(i) / Double(barCount)) * .pi * 2.0 + rotation * 0.4
                            let w1 = sin(Double(i) * 0.7 + t * 5.0)
                            let w2 = cos(Double(i) * 1.3 - t * 3.5)
                            let amp = max(0.0, (w1 * 0.55 + w2 * 0.45 + 1.0) * 0.5)
                            let barLen: CGFloat = isWavePlaying
                                ? CGFloat(4.0 + amp * 15.0)
                                : CGFloat(2.0 + amp * 4.0)
                            let innerR = baseR + 4
                            let outerR = innerR + barLen
                            var p = Path()
                            p.move(to: CGPoint(x: center.x + CGFloat(cos(angle)) * innerR, y: center.y + CGFloat(sin(angle)) * innerR))
                            p.addLine(to: CGPoint(x: center.x + CGFloat(cos(angle)) * outerR, y: center.y + CGFloat(sin(angle)) * outerR))
                            let isBrightHalf = cos(angle - rotation) >= 0
                            let col = isBrightHalf
                                ? Color.white.opacity(isWavePlaying ? (0.40 + amp * 0.55) : 0.28)
                                : Color(hex: 0x71717A).opacity(isWavePlaying ? (0.35 + amp * 0.40) : 0.20)
                            ctx.stroke(p, with: .color(col), style: StrokeStyle(lineWidth: 2.1, lineCap: .round))
                        }

                        // 4. Rotating Yin-Yang Taijitu sphere
                        var rotated = ctx
                        rotated.translateBy(x: center.x, y: center.y)
                        rotated.rotate(by: .radians(rotation))

                        let fullRect = CGRect(x: -baseR, y: -baseR, width: baseR * 2, height: baseR * 2)
                        rotated.fill(
                            Path(ellipseIn: fullRect),
                            with: .linearGradient(
                                Gradient(colors: [Color(hex: 0xFAFAFC), Color(hex: 0xD4D4D8)]),
                                startPoint: CGPoint(x: -baseR, y: -baseR),
                                endPoint: CGPoint(x: baseR, y: baseR)
                            )
                        )

                        // Dark Yin half
                        var yinPath = Path()
                        yinPath.addArc(center: .zero, radius: baseR, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
                        yinPath.addArc(center: CGPoint(x: 0, y: baseR / 2), radius: baseR / 2, startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: false)
                        yinPath.addArc(center: CGPoint(x: 0, y: -baseR / 2), radius: baseR / 2, startAngle: .degrees(90), endAngle: .degrees(-90), clockwise: true)
                        yinPath.closeSubpath()
                        rotated.fill(
                            yinPath,
                            with: .linearGradient(
                                Gradient(colors: [Color(hex: 0x111115), Color(hex: 0x050507)]),
                                startPoint: CGPoint(x: 0, y: -baseR),
                                endPoint: CGPoint(x: 0, y: baseR)
                            )
                        )

                        // Contrasting Yin & Yang eyes
                        let eyeR = baseR * 0.145
                        rotated.fill(
                            Path(ellipseIn: CGRect(x: -eyeR, y: -baseR / 2 - eyeR, width: eyeR * 2, height: eyeR * 2)),
                            with: .color(Color(hex: 0x08080B))
                        )
                        rotated.fill(
                            Path(ellipseIn: CGRect(x: -eyeR, y: baseR / 2 - eyeR, width: eyeR * 2, height: eyeR * 2)),
                            with: .color(Color(hex: 0xFAFAFC))
                        )

                        // Crisp luminous rim
                        rotated.stroke(
                            Path(ellipseIn: fullRect),
                            with: .color(Color.white.opacity(isWavePlaying ? 0.72 : 0.42)),
                            lineWidth: 1.5
                        )
                    }
                    .frame(width: 214, height: 214)

                    // Center frosted glass Play/Pause button so icon stays legible over both black and white halves
                    ZStack {
                        Circle()
                            .fill(Color.black.opacity(0.58))
                            .frame(width: 52, height: 52)
                            .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1))
                        if isLoading {
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(1.0)
                        } else {
                            Image(systemName: isWavePlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundStyle(Color.white)
                                .offset(x: isWavePlaying ? 0 : 1.5)
                        }
                    }
                }
            }
            .contentShape(Circle())
            .onTapGesture(perform: onPlayToggle)

            VStack(spacing: 4) {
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

                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(Theme.foregroundDim)
                    .lineLimit(1)
                    .padding(.horizontal, 16)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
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
