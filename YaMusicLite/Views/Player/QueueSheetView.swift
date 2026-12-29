import SwiftUI

struct QueueSheetView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let current = player.currentTrack {
                    Section("Сейчас играет") {
                        HStack(spacing: 12) {
                            CachedAsyncImage(urlString: current.coverURL, cornerRadius: 8)
                                .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(current.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(settings.accentColor)
                                    .lineLimit(1)
                                Text(current.artistNames)
                                    .font(.caption)
                                    .foregroundStyle(Theme.foregroundDim)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: player.isPlaying ? "waveform" : "pause.fill")
                                .foregroundStyle(settings.accentColor)
                        }
                        .listRowBackground(Theme.surface)
                    }
                }

                Section("Очередь (\(player.queue.count))") {
                    ForEach(Array(player.queue.enumerated()), id: \.offset) { idx, track in
                        let isCurrent = idx == player.currentIndex
                        Button {
                            Task { await player.jumpToQueueIndex(idx) }
                        } label: {
                            HStack(spacing: 12) {
                                CachedAsyncImage(urlString: track.coverURL, cornerRadius: 6)
                                    .frame(width: 38, height: 38)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(track.title)
                                        .font(.subheadline.weight(isCurrent ? .bold : .regular))
                                        .foregroundStyle(isCurrent ? settings.accentColor : Theme.foreground)
                                        .lineLimit(1)
                                    Text(track.artistNames)
                                        .font(.caption)
                                        .foregroundStyle(Theme.foregroundDim)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(track.formattedDuration)
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Theme.foregroundFaint)
                            }
                        }
                        .listRowBackground(isCurrent ? Theme.surface2 : Theme.surface)
                    }
                    .onDelete { offsets in
                        player.removeFromQueue(at: offsets)
                    }
                    .onMove { source, destination in
                        player.moveQueueItems(from: source, to: destination)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Очередь")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    EditButton()
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(settings.accentColor)
    }
}
