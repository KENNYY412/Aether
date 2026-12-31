import SwiftUI

struct QueueSheetView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    private var upcomingEntries: [(uid: String, index: Int, track: YMTrack)] {
        let start = player.currentIndex + 1
        guard start >= 0, start < player.queue.count else { return [] }
        var counts: [String: Int] = [:]
        return (start..<player.queue.count).map { idx in
            let t = player.queue[idx]
            let occ = counts[t.id, default: 0]
            counts[t.id] = occ + 1
            return (uid: "\(t.id)#\(occ)", index: idx, track: t)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let current = player.currentTrack {
                    Section("Сейчас играет") {
                        HStack(spacing: 12) {
                            CachedAsyncImage(urlString: current.coverURL, cornerRadius: 8)
                                .frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(Theme.styledTrackTitle(current.title, primary: settings.accentColor, muted: settings.accentColor.opacity(0.6)))
                                    .font(.subheadline.weight(.semibold))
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

                Section {
                    if upcomingEntries.isEmpty {
                        Text(player.isWave ? "Новые треки волны подгрузятся автоматически" : "Дальше треков нет")
                            .font(.subheadline)
                            .foregroundStyle(Theme.foregroundDim)
                            .listRowBackground(Theme.surface)
                    } else {
                        let baseOffset = player.currentIndex + 1
                        ForEach(upcomingEntries, id: \.uid) { entry in
                            Button {
                                Task { await player.jumpToQueueIndex(entry.index) }
                            } label: {
                                HStack(spacing: 12) {
                                    CachedAsyncImage(urlString: entry.track.coverURL, cornerRadius: 6)
                                        .frame(width: 38, height: 38)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(Theme.styledTrackTitle(entry.track.title, primary: Theme.foreground, muted: Theme.foregroundFaint))
                                            .font(.subheadline)
                                            .lineLimit(1)
                                        Text(entry.track.artistNames)
                                            .font(.caption)
                                            .foregroundStyle(Theme.foregroundDim)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(entry.track.formattedDuration)
                                        .font(.caption.monospacedDigit())
                                        .foregroundStyle(Theme.foregroundFaint)
                                }
                            }
                            .listRowBackground(Theme.surface)
                        }
                        .onDelete { offsets in
                            let shifted = IndexSet(offsets.map { $0 + baseOffset })
                            player.removeFromQueue(at: shifted)
                        }
                        .onMove { source, destination in
                            let shiftedSource = IndexSet(source.map { $0 + baseOffset })
                            player.moveQueueItems(from: shiftedSource, to: destination + baseOffset)
                        }
                    }
                } header: {
                    HStack {
                        Text("Далее (\(upcomingEntries.count))")
                        Spacer()
                        if !upcomingEntries.isEmpty {
                            Button("Очистить") {
                                player.clearUpcomingQueue()
                                appState.showToast("Очередь очищена")
                            }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(settings.accentColor)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Очередь")
            .navigationBarTitleDisplayMode(.inline)
            .overlay(alignment: .top) {
                ToastOverlayView(message: appState.toastMessage)
                    .animation(.easeInOut(duration: 0.22), value: appState.toastMessage)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
                if !upcomingEntries.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        EditButton()
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(settings.accentColor)
    }
}
