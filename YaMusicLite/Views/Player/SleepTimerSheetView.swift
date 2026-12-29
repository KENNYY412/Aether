import SwiftUI

struct SleepTimerSheetView: View {
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if player.sleepTimerOption != .off {
                    Section {
                        HStack {
                            Image(systemName: "moon.zzz.fill")
                                .foregroundStyle(settings.accentColor)
                            Text(statusText)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.foreground)
                            Spacer()
                            Button("Сбросить") {
                                player.cancelSleepTimer()
                                dismiss()
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.danger)
                        }
                        .listRowBackground(Theme.surface2)
                    }
                }

                Section("Остановить воспроизведение") {
                    timerRow("Через 15 минут", option: .minutes(15))
                    timerRow("Через 30 минут", option: .minutes(30))
                    timerRow("Через 60 минут", option: .minutes(60))
                    timerRow("В конце текущего трека", option: .endOfTrack)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Таймер сна")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
        .preferredColorScheme(.dark)
        .tint(settings.accentColor)
    }

    private var statusText: String {
        switch player.sleepTimerOption {
        case .off:
            return "Выключен"
        case .endOfTrack:
            return "Пауза в конце трека"
        case .minutes:
            let mins = player.sleepTimerRemainingSeconds / 60
            let secs = player.sleepTimerRemainingSeconds % 60
            return String(format: "Осталось %02d:%02d", mins, secs)
        }
    }

    private func timerRow(_ title: String, option: SleepTimerOption) -> some View {
        let isSelected = isMatching(option)
        return Button {
            player.setSleepTimer(option)
            dismiss()
        } label: {
            HStack {
                Text(title)
                    .foregroundStyle(Theme.foreground)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(settings.accentColor)
                }
            }
        }
        .listRowBackground(Theme.surface)
    }

    private func isMatching(_ option: SleepTimerOption) -> Bool {
        switch (player.sleepTimerOption, option) {
        case (.endOfTrack, .endOfTrack): return true
        case (.minutes(let a), .minutes(let b)): return a == b
        default: return false
        }
    }
}
