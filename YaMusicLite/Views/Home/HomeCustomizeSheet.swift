import SwiftUI

struct HomeCustomizeSheet: View {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach($settings.homeWidgets) { $widget in
                        HStack(spacing: 12) {
                            Image(systemName: widget.kind.iconName)
                                .font(.body)
                                .foregroundStyle(widget.isEnabled ? settings.accentColor : Theme.foregroundFaint)
                                .frame(width: 24)

                            Toggle(widget.kind.title, isOn: $widget.isEnabled)
                                .tint(settings.accentColor)
                                .foregroundStyle(Theme.foreground)
                        }
                        .listRowBackground(Theme.surface)
                    }
                    .onMove { source, destination in
                        settings.moveHomeWidgets(from: source, to: destination)
                    }
                } header: {
                    Text("Виджеты на Главной")
                } footer: {
                    Text("Включайте и отключайте блоки или нажмите «Править», чтобы изменить их порядок.")
                        .foregroundStyle(Theme.foregroundFaint)
                }

                Section("Стиль Моей волны") {
                    Picker("Визуализация", selection: $settings.waveVisualStyle) {
                        ForEach(YMWaveVisualStyle.allCases) { style in
                            Text(style.title).tag(style)
                        }
                    }
                    .foregroundStyle(Theme.foreground)
                    .listRowBackground(Theme.surface)
                }

                Section {
                    Button("Сбросить по умолчанию") {
                        settings.resetHomeWidgets()
                    }
                    .foregroundStyle(settings.accentColor)
                    .listRowBackground(Theme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("Главный экран")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Готово") { dismiss() }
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
