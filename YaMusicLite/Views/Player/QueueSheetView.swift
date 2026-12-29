import SwiftUI

struct QueueSheetView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    private var upcomingIndices: [Int] {
        guard player.currentIndex + 1 < player.queue.count else { return [] }
        return Array((player.currentIndex + 1)..<player.queue.count)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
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
                            .id("currentQueueItem")
                            .listRowBackground(Theme.surface)
                        }
                    }

                    Section {
                        if player.queue.isEmpty {
                            Text("Очередь пуста")
                                .font(.subheadline)
                                .foregroundStyle(Theme.foregroundDim)
                                .listRowBackground(Theme.surface)
                        } else {
                            ForEach(Array(player.queue.enumerated()), id: \.offset) { idx, track in
                                let isCurrent = idx == player.currentIndex
                                let isPlayed = idx < player.currentIndex
                                Button {
                                    Task { await player.jumpToQueueIndex(idx) }
                                } label: {
                                    HStack(spacing: 12) {
                                        CachedAsyncImage(urlString: track.coverURL, cornerRadius: 6)
                                            .frame(width: 38, height: 38)
                                            .opacity(isPlayed ? 0.55 : 1)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(track.title)
                                                .font(.subheadline.weight(isCurrent ? .bold : .regular))
                                                .foregroundStyle(
                                                    isCurrent
                                                        ? settings.accentColor
                                                        : (isPlayed ? Theme.foregroundDim : Theme.foreground)
                                                )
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
                                .id(idx)
                                .deleteDisabled(isCurrent)
                                .listRowBackground(isCurrent ? Theme.surface2 : Theme.surface)
                            }
                            .onDelete { offsets in
                                player.removeFromQueue(at: offsets)
                            }
                            .onMove { source, destination in
                                player.moveQueueItems(from: source, to: destination)
                            }
                        }
                    } header: {
                        HStack {
                            Text("Далее (\(upcomingIndices.count)) · Всего \(player.queue.count)")
                            Spacer()
                            if !upcomingIndices.isEmpty {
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
                .onAppear {
                    if player.currentIndex < player.queue.count {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                            withAnimation(.easeOut(duration: 0.2)) {
                                proxy.scrollTo(player.currentIndex, anchor: .center)
                            }
                        }
                    }
                }
            }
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
                ToolbarItem(placement: .navigationBarTrailing) {
                    EditButton()
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(settings.accentColor)
    }
}
