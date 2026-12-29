import SwiftUI

struct MiniPlayerBar: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService

    private var progressFraction: Double {
        guard player.duration > 0 else { return 0 }
        return min(1, max(0, player.currentTime / player.duration))
    }

    var body: some View {
        if let track = player.currentTrack {
            ZStack(alignment: .leading) {
                // Base dark glass capsule
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(hex: 0x16161A))

                // Dynamic progress fill tinted with the track artwork's dominant color
                GeometryReader { geo in
                    let fillWidth = geo.size.width * progressFraction
                    ZStack(alignment: .leading) {
                        LinearGradient(
                            colors: [
                                player.dominantColor.opacity(0.62),
                                player.dominantColor.opacity(0.36)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: fillWidth)

                        // Subtle bright leading edge glow
                        if fillWidth > 4 {
                            Rectangle()
                                .fill(player.dominantColor.opacity(0.85))
                                .frame(width: 2)
                                .offset(x: max(0, fillWidth - 2))
                        }
                    }
                    .animation(.linear(duration: 0.25), value: progressFraction)
                }
                .allowsHitTesting(false)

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
        }
    }
}
