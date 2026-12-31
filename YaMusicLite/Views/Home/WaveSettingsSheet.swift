import SwiftUI

struct WaveSettingsSheet: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    @State private var selectedMood: String
    @State private var selectedDiversity: String
    @State private var selectedLanguage: String
    @State private var isSaving = false

    private var moodOptions: [YMStationOption] {
        appState.stationInfo?.moods ?? YMStationInfo.defaultMoodOptions
    }

    private var diversityOptions: [YMStationOption] {
        appState.stationInfo?.diversities ?? YMStationInfo.defaultDiversityOptions
    }

    private var languageOptions: [YMStationOption] {
        appState.stationInfo?.languages ?? YMStationInfo.defaultLanguageOptions
    }

    init(info: YMStationInfo?) {
        _selectedMood = State(initialValue: info?.moodEnergy ?? "all")
        _selectedDiversity = State(initialValue: info?.diversity ?? "default")
        _selectedLanguage = State(initialValue: info?.language ?? "any")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    optionGroup(title: "Настроение", options: moodOptions, selection: $selectedMood)
                    optionGroup(title: "Характер потока", options: diversityOptions, selection: $selectedDiversity)
                    optionGroup(title: "Язык", options: languageOptions, selection: $selectedLanguage)

                    let isListeningToMyWave = player.isWave && player.stationId == YandexAPIClient.defaultStation && player.isPlaying
                    let shouldStartWave = !isListeningToMyWave
                    Button {
                        Task {
                            isSaving = true
                            let ok = await appState.updateWaveSettings(
                                moodEnergy: selectedMood,
                                diversity: selectedDiversity,
                                language: selectedLanguage
                            )
                            isSaving = false
                            if ok {
                                dismiss()
                                if shouldStartWave {
                                    await player.startWave(
                                        station: YandexAPIClient.defaultStation,
                                        name: "Моя волна"
                                    )
                                }
                            }
                        }
                    } label: {
                        HStack {
                            if isSaving {
                                ProgressView().tint(settings.accentForegroundColor)
                            } else {
                                Text(shouldStartWave ? "Применить и запустить" : "Применить к Моей волне")
                                    .font(.headline)
                            }
                        }
                        .foregroundStyle(settings.accentForegroundColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(settings.accentColor)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                    }
                    .disabled(isSaving)
                    .padding(.top, 8)
                }
                .padding(20)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Настройка волны")
            .navigationBarTitleDisplayMode(.inline)
            .overlay(alignment: .top) {
                ToastOverlayView(message: appState.toastMessage)
                    .animation(.easeInOut(duration: 0.22), value: appState.toastMessage)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(settings.accentColor)
    }

    private func optionGroup(title: String, options: [YMStationOption], selection: Binding<String>) -> some View {
        let columns = [
            GridItem(.flexible(), spacing: 8),
            GridItem(.flexible(), spacing: 8)
        ]

        return VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.foregroundDim)

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(options) { opt in
                    let isSelected = selection.wrappedValue == opt.value
                    Button {
                        selection.wrappedValue = opt.value
                    } label: {
                        Text(opt.name)
                            .font(.subheadline.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? settings.accentForegroundColor : Theme.foreground)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .padding(.horizontal, 10)
                            .background(isSelected ? settings.accentColor : Theme.surface2)
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous)
                                    .stroke(isSelected ? Color.clear : Theme.line, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}
