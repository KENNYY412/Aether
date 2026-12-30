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
                            if case .minutes = player.sleepTimerOption, let endDate = player.sleepTimerEndDate {
                                HStack(spacing: 4) {
                                    Text("Осталось")
                                    Text(endDate, style: .timer)
                                        .monospacedDigit()
                                }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.foreground)
                            } else {
                                Text(player.sleepTimerOption == .endOfTrack ? "Пауза в конце трека" : "Выключен")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.foreground)
                            }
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
