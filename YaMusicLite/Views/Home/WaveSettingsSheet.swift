import SwiftUI

struct WaveSettingsSheet: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedMood: String
    @State private var selectedDiversity: String
    @State private var selectedLanguage: String
    @State private var isSaving = false

    private let moodOptions: [YMStationOption]
    private let diversityOptions: [YMStationOption]
    private let languageOptions: [YMStationOption]

    init(info: YMStationInfo?) {
        self.moodOptions = info?.moods ?? YMStationInfo.defaultMoodOptions
        self.diversityOptions = info?.diversities ?? YMStationInfo.defaultDiversityOptions
        self.languageOptions = info?.languages ?? YMStationInfo.defaultLanguageOptions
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

                    Button {
                        Task {
                            isSaving = true
                            await appState.updateWaveSettings(
                                moodEnergy: selectedMood,
                                diversity: selectedDiversity,
                                language: selectedLanguage
                            )
                            isSaving = false
                            dismiss()
                        }
                    } label: {
                        HStack {
                            if isSaving {
                                ProgressView().tint(.black)
                            } else {
                                Text("Применить к Моей волне")
                                    .font(.headline)
                            }
                        }
                        .foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Theme.accent)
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
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }

    private func optionGroup(title: String, options: [YMStationOption], selection: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.foregroundDim)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                ForEach(options) { opt in
                    let isSelected = selection.wrappedValue == opt.value
                    Button {
                        selection.wrappedValue = opt.value
                    } label: {
                        Text(opt.name)
                            .font(.subheadline.weight(isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? Color.black : Theme.foreground)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .padding(.horizontal, 10)
                            .background(isSelected ? Theme.accent : Theme.surface2)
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
