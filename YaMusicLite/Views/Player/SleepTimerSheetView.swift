import SwiftUI

struct SleepTimerSheetView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    @State private var customMinutes: Int = 20
    @State private var customMinutesText: String = "20"
    @FocusState private var isMinutesFocused: Bool

    private var parsedCustomMinutes: Int? {
        let digits = customMinutesText.filter(\.isNumber)
        guard let val = Int(digits), val > 0 else { return nil }
        return min(480, max(1, val))
    }

    var body: some View {
        NavigationStack {
            List {
                if player.sleepTimerOption != .off {
                    Section {
                        HStack {
                            Image(systemName: "moon.zzz.fill")
                                .foregroundStyle(settings.accentColor)
                            if case .minutes = player.sleepTimerOption, let endDate = player.sleepTimerEndDate, endDate > Date() {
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
                                appState.showToast("Таймер сна сброшен")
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
                                .focused($isMinutesFocused)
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
                            guard let mins = parsedCustomMinutes else { return }
                            isMinutesFocused = false
                            player.setSleepTimer(.minutes(mins))
                            appState.showToast("Таймер сна: \(mins) мин")
                            dismiss()
                        } label: {
                            Group {
                                if let mins = parsedCustomMinutes {
                                    Text("Установить на \(mins) \(YMTimeFormat.plural(mins, one: "минуту", few: "минуты", many: "минут"))")
                                } else {
                                    Text("Введи количество минут")
                                }
                            }
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(parsedCustomMinutes != nil ? settings.accentForegroundColor : Theme.foregroundDim)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(parsedCustomMinutes != nil ? settings.accentColor : Theme.surface2)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                        }
                        .disabled(parsedCustomMinutes == nil)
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
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Готово") {
                        isMinutesFocused = false
                    }
                    .fontWeight(.semibold)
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
            switch option {
            case .endOfTrack:
                appState.showToast("Пауза в конце трека")
            case .minutes(let mins):
                appState.showToast("Таймер сна: \(mins) мин")
            case .off:
                break
            }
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
