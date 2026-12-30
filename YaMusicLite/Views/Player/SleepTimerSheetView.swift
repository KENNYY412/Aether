import SwiftUI

struct SleepTimerSheetView: View {
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    @State private var customMinutes: Int = 20
    @State private var customMinutesText: String = "20"

    private var parsedCustomMinutes: Int {
        let digits = customMinutesText.filter(\.isNumber)
        if let val = Int(digits), val > 0 {
            return min(480, max(1, val))
        }
        return customMinutes
    }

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

                Section("Своё время (минуты)") {
                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            TextField("Минуты", text: $customMinutesText)
                                .keyboardType(.numberPad)
                                .font(.title3.weight(.bold).monospacedDigit())
                                .foregroundStyle(Theme.foreground)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .frame(width: 92)
                                .background(Theme.surface2)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .onChange(of: customMinutesText) { newValue in
                                    var digits = String(newValue.filter(\.isNumber).prefix(3))
                                    while digits.count > 1 && digits.hasPrefix("0") {
                                        digits.removeFirst()
                                    }
                                    if digits == "0" {
                                        digits = ""
                                    }
                                    if let val = Int(digits), val > 480 {
                                        digits = "480"
                                        customMinutes = 480
                                    } else if let val = Int(digits), val >= 1 {
                                        customMinutes = val
                                    }
                                    if digits != newValue {
                                        customMinutesText = digits
                                    }
                                }

                            Text("мин")
                                .font(.subheadline)
                                .foregroundStyle(Theme.foregroundDim)

                            Spacer()

                            Stepper("", value: Binding(
                                get: { customMinutes },
                                set: { nextVal in
                                    let clamped = min(480, max(1, nextVal))
                                    customMinutes = clamped
                                    customMinutesText = "\(clamped)"
                                }
                            ), in: 1...480, step: 5)
                            .labelsHidden()
                        }

                        Button {
                            let mins = parsedCustomMinutes
                            player.setSleepTimer(.minutes(mins))
                            dismiss()
                        } label: {
                            let mins = parsedCustomMinutes
                            Text("Установить на \(mins) \(YMTimeFormat.plural(mins, one: "минуту", few: "минуты", many: "минут"))")
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(settings.accentForegroundColor)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(settings.accentColor)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Theme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Таймер сна")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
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
