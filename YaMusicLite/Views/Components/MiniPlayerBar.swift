import SwiftUI
import UIKit

struct MiniPlayerBar: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService

    @State private var dragOffset: CGFloat = 0

    var body: some View {
        if let track = player.currentTrack {
            ZStack(alignment: .leading) {
                // Base dark glass capsule
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(hex: 0x16161A))

                // Isolated high-frequency progress fill tinted with cover art's dominant color
                MiniPlayerProgressOverlay(
                    progress: player.progress,
                    dominantColor: player.dominantColor
                )

                // Content row (clean Soor / OLED pill layout)
                HStack(spacing: 11) {
                    CachedAsyncImage(urlString: track.coverURL, cornerRadius: 8)
                        .frame(width: 40, height: 40)
                        .shadow(color: .black.opacity(0.35), radius: 4, y: 2)

                    HStack(spacing: 5) {
                        Text(track.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.foreground)
                            .lineLimit(1)
                            .layoutPriority(1)

                        Text("·")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Theme.foregroundDim)

                        Text(track.artistNames)
                            .font(.subheadline)
                            .foregroundStyle(Theme.foreground.opacity(0.72))
                            .lineLimit(1)
                    }

                    Spacer(minLength: 6)

                    if player.currentStreamInfo?.isCensorReplaced == true {
                        Text("18+")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Theme.censorForeground)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Theme.censorBackground)
                            .clipShape(Capsule())
                            .fixedSize()
                    }

                    Button {
                        player.togglePlayPause()
                    } label: {
                        if player.isLoadingTrack {
                            ProgressView()
                                .tint(.white)
                                .frame(width: 34, height: 34)
                        } else {
                            Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundStyle(Color.white)
                                .frame(width: 34, height: 34)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .offset(x: dragOffset)
            }
            .frame(height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(Color.white.opacity(0.11), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.55), radius: 14, y: 6)
            .contentShape(Rectangle())
            .onTapGesture {
                appState.showFullPlayer = true
            }
            .gesture(
                DragGesture(minimumDistance: 18, coordinateSpace: .local)
                    .onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        dragOffset = max(-52, min(52, value.translation.width * 0.45))
                    }
                    .onEnded { value in
                        let dx = value.translation.width
                        let dy = value.translation.height
                        let predicted = value.predictedEndTranslation.width
                        if abs(dx) > abs(dy) && (abs(dx) > 40 || abs(predicted) > 90) {
                            let feedback = UIImpactFeedbackGenerator(style: .medium)
                            feedback.impactOccurred()
                            if dx < 0 {
                                // Swipe left -> next track
                                Task { await player.next(autoFinished: false) }
                            } else {
                                // Swipe right -> previous track
                                Task { await player.previous(forceTrackSwitch: true) }
                            }
                        }
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                            dragOffset = 0
                        }
                    }
            )
        }
    }
}

private struct MiniPlayerProgressOverlay: View {
    @ObservedObject var progress: PlaybackProgress
    let dominantColor: Color

    private var fraction: Double {
        guard progress.duration > 0 else { return 0 }
        return min(1, max(0, progress.currentTime / progress.duration))
    }

    var body: some View {
        GeometryReader { geo in
            let fillWidth = geo.size.width * fraction
            ZStack(alignment: .leading) {
                LinearGradient(
                    colors: [
                        dominantColor.opacity(0.62),
                        dominantColor.opacity(0.36)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(width: fillWidth)

                if fillWidth > 4 {
                    Rectangle()
                        .fill(dominantColor.opacity(0.85))
                        .frame(width: 2)
                        .offset(x: max(0, fillWidth - 2))
                }
            }
            .animation(.linear(duration: 0.25), value: fraction)
        }
        .allowsHitTesting(false)
    }
}
