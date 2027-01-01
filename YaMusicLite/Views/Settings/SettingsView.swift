import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    @State private var geniusTokenInput = ""
    @State private var audioCacheBytes: UInt64 = 0
    @State private var imageCacheBytes: UInt64 = 0
    @State private var downloadsBytes: UInt64 = 0
    @State private var showLogoutConfirm = false
    @State private var showClearDownloadsConfirm = false
    @State private var showClearGeniusConfirm = false
    @State private var showAutoDownloadExistingAlert = false
    @State private var showCustomizeHome = false
    @State private var showRecapShareSheet = false
    @State private var isClearingCache = false

    var body: some View {
        NavigationStack {
            List {
                    // Account Section
                    Section("Аккаунт") {
                        HStack(spacing: 14) {
                            CachedAsyncImage(urlString: appState.profile?.avatarURL, cornerRadius: 26, placeholderIcon: "person.fill")
                                .frame(width: 52, height: 52)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(appState.profile?.displayName ?? "Пользователь")
                                    .font(.headline)
                                    .foregroundStyle(Theme.foreground)

                                if appState.profile?.hasPlus == true {
                                    Text("Плюс")
                                        .font(.caption2.weight(.bold))
                                        .foregroundStyle(settings.accentForegroundColor)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(settings.accentColor)
                                        .clipShape(Capsule())
                                }
                            }
                            if let login = appState.profile?.login, !login.isEmpty {
                                Text(login)
                                    .font(.caption)
                                    .foregroundStyle(Theme.foregroundDim)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Theme.surface)

                    Button(role: .destructive) {
                        showLogoutConfirm = true
                    } label: {
                        Label("Выйти или сменить токен", systemImage: "rectangle.portrait.and.arrow.right")
                            .foregroundStyle(Theme.danger)
                    }
                    .listRowBackground(Theme.surface)
                }

                // Appearance & Personalization
                Section("Оформление и Главная") {
                    NavigationLink {
                        AppearanceSettingsView()
                            .environmentObject(appState)
                            .environmentObject(player)
                            .environmentObject(settings)
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [settings.accentColor, Color(hex: settings.accentTheme.secondaryColorHex)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 30, height: 30)
                                Image(systemName: settings.accentTheme.isDualTone ? "circle.lefthalf.filled" : "paintpalette.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(settings.accentForegroundColor)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Стили, Инь и Янь, фон и размытие")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.foreground)
                                Text("\(settings.accentTheme.title) · \(settings.backgroundMode.title)")
                                    .font(.caption)
                                    .foregroundStyle(Theme.foregroundDim)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowBackground(settings.surfaceFill)

                    Toggle(isOn: $settings.showPlayerMiniLyrics) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Мини-текст в плеере")
                                .foregroundStyle(Theme.foreground)
                            Text("Скрытая карточка строк при прокрутке плеера вниз")
                                .font(.caption)
                                .foregroundStyle(Theme.foregroundDim)
                        }
                    }
                    .tint(settings.accentColor)
                    .listRowBackground(settings.surfaceFill)

                    Button {
                        showCustomizeHome = true
                    } label: {
                        HStack {
                            Label("Настроить виджеты Главной", systemImage: "square.grid.2x2")
                                .foregroundStyle(Theme.foreground)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(Theme.foregroundFaint)
                        }
                    }
                    .listRowBackground(settings.surfaceFill)
                }

                // Playback & Audio Quality
                Section("Звук и воспроизведение") {
                    Picker("Качество потока", selection: $settings.audioQuality) {
                        ForEach(YMAudioQuality.allCases) { quality in
                            Text(quality.title).tag(quality)
                        }
                    }
                    .foregroundStyle(Theme.foreground)
                    .listRowBackground(Theme.surface)

                    Picker("Скорость воспроизведения", selection: Binding(
                        get: { settings.playbackSpeed },
                        set: { player.applyPlaybackSpeed($0) }
                    )) {
                        ForEach(SettingsStore.speedOptions, id: \.self) { speed in
                            Text(String(format: "%.2gx", speed)).tag(speed)
                        }
                    }
                    .foregroundStyle(Theme.foreground)
                    .listRowBackground(Theme.surface)

                    Picker("Кроссфейд между треками", selection: $settings.crossfadeSeconds) {
                        ForEach(SettingsStore.crossfadeOptions, id: \.self) { sec in
                            Text(sec == 0 ? "Выкл" : "\(Int(sec)) сек").tag(sec)
                        }
                    }
                    .foregroundStyle(Theme.foreground)
                    .listRowBackground(Theme.surface)

                    Toggle(isOn: $settings.preloadNextTrack) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Предзагрузка следующего трека")
                                .foregroundStyle(Theme.foreground)
                            Text("Готовит следующий трек заранее для мгновенного перехода")
                                .font(.caption)
                                .foregroundStyle(Theme.foregroundDim)
                        }
                    }
                    .tint(settings.accentColor)
                    .listRowBackground(Theme.surface)

                    Toggle(isOn: $settings.smartShuffleEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Умный шаффл (без повторов)")
                                .foregroundStyle(Theme.foreground)
                            Text("Помнит последние 180 треков и прокручивает весь плейлист целиком без зацикливания")
                                .font(.caption)
                                .foregroundStyle(Theme.foregroundDim)
                        }
                    }
                    .tint(settings.accentColor)
                    .listRowBackground(Theme.surface)
                }

                // Smart Audio Features (Censor Bypass & AI Filter)
                Section {
                    Toggle(isOn: $settings.censorBypassEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Обход цензуры")
                                .foregroundStyle(Theme.foreground)
                            Text("Автоматически включать версии без цензуры, если доступны")
                                .font(.caption)
                                .foregroundStyle(Theme.foregroundDim)
                        }
                    }
                    .tint(settings.accentColor)
                    .listRowBackground(Theme.surface)

                    Picker("Фильтр ИИ-треков", selection: $settings.aiTrackAction) {
                        ForEach(YMAITrackAction.allCases) { action in
                            Text(action.title).tag(action)
                        }
                    }
                    .foregroundStyle(Theme.foreground)
                    .listRowBackground(Theme.surface)
                } header: {
                    Text("Умные функции")
                }

                // Cache & Offline Downloads Section
                Section("Кеш и загрузки") {
                    Toggle(isOn: $settings.autoDownloadLikedTracks) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Автоскачивать любимые треки")
                                .foregroundStyle(Theme.foreground)
                            Text("Новые лайкнутые треки будут сами сохраняться на iPhone для офлайна")
                                .font(.caption)
                                .foregroundStyle(Theme.foregroundDim)
                        }
                    }
                    .tint(settings.accentColor)
                    .onChange(of: settings.autoDownloadLikedTracks) { enabled in
                        if enabled {
                            let missingCount = appState.likedTracks.filter { ($0.available || $0.isExternal) && !appState.isDownloaded($0) }.count
                            if missingCount > 0 {
                                showAutoDownloadExistingAlert = true
                            }
                        }
                    }
                    .listRowBackground(Theme.surface)

                    Toggle("Кешировать аудио на диск", isOn: $settings.audioCacheEnabled)
                        .tint(settings.accentColor)
                        .foregroundStyle(Theme.foreground)
                        .listRowBackground(Theme.surface)

                    Picker("Лимит аудиокеша", selection: $settings.cacheLimitMB) {
                        ForEach(SettingsStore.cacheLimitOptions, id: \.self) { mb in
                            Text("\(mb) МБ").tag(mb)
                        }
                    }
                    .foregroundStyle(Theme.foreground)
                    .listRowBackground(Theme.surface)

                    HStack {
                        Text("Временный кеш")
                            .foregroundStyle(Theme.foreground)
                        Spacer()
                        Text(formattedCacheUsage)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(Theme.foregroundDim)
                    }
                    .listRowBackground(Theme.surface)

                    Button {
                        Task { await clearAllCaches() }
                    } label: {
                        HStack {
                            Label("Очистить временный кеш", systemImage: "trash")
                                .foregroundStyle(settings.accentColor)
                            Spacer()
                            if isClearingCache {
                                ProgressView().tint(settings.accentColor)
                            }
                        }
                    }
                    .disabled(isClearingCache)
                    .listRowBackground(Theme.surface)

                    HStack {
                        Text("Скачано на iPhone (\(appState.downloadedTracks.count))")
                            .foregroundStyle(Theme.foreground)
                        Spacer()
                        Text(formattedDownloadsUsage)
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(Theme.foregroundDim)
                    }
                    .listRowBackground(Theme.surface)

                    if downloadsBytes > 0 || !appState.downloadedTracks.isEmpty {
                        Button(role: .destructive) {
                            showClearDownloadsConfirm = true
                        } label: {
                            Label("Удалить все скачанные треки", systemImage: "trash.fill")
                                .foregroundStyle(Theme.danger)
                        }
                        .listRowBackground(Theme.surface)
                    }
                }

                // Genius API Section
                Section {
                    Toggle("Показывать разборы и аннотации", isOn: $settings.showGeniusAnnotations)
                        .tint(settings.accentColor)
                        .foregroundStyle(Theme.foreground)
                        .listRowBackground(Theme.surface)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Токен доступа")
                                .font(.subheadline)
                                .foregroundStyle(Theme.foreground)
                            Spacer()
                            if settings.hasGeniusToken {
                                Text("Сохранён \(settings.geniusTokenHint ?? "")")
                                    .font(.caption.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(Theme.success)
                            } else {
                                Text("Не задан")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.foregroundFaint)
                            }
                        }

                        HStack(spacing: 8) {
                            SecureField(
                                settings.hasGeniusToken ? "Вставь новый токен для замены..." : "Вставь токен Genius...",
                                text: $geniusTokenInput
                            )
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .font(.callout.monospaced())
                            .onSubmit {
                                commitGeniusTokenIfEntered()
                            }

                            Button {
                                if let pasted = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !pasted.isEmpty {
                                    geniusTokenInput = pasted
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                } else {
                                    appState.showToast("Буфер обмена пуст")
                                }
                            } label: {
                                Image(systemName: "doc.on.clipboard")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(settings.accentColor)
                                    .frame(width: 32, height: 32)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Вставить из буфера")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Theme.surface2)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                        if !geniusTokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button {
                                commitGeniusTokenIfEntered()
                            } label: {
                                Text("Сохранить токен")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(settings.accentForegroundColor)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(settings.accentColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(Theme.surface)

                    if let geniusPortalURL = URL(string: "https://genius.com/api-clients") {
                        Link(destination: geniusPortalURL) {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.up.right.square")
                                    .font(.subheadline.weight(.semibold))
                                Text("Получить токен на genius.com/api-clients")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .opacity(0.7)
                            }
                            .foregroundStyle(settings.accentColor)
                        }
                        .listRowBackground(Theme.surface)
                    }

                    if settings.hasGeniusToken {
                        Button(role: .destructive) {
                            showClearGeniusConfirm = true
                        } label: {
                            Label("Удалить токен Genius", systemImage: "trash")
                                .foregroundStyle(Theme.danger)
                        }
                        .listRowBackground(Theme.surface)
                    }
                } header: {
                    Text("Genius API")
                } footer: {
                    Text("Зайди на genius.com/api-clients -> создай API Client -> нажми «Generate Access Token» -> скопируй и вставь сюда. Токен хранится только на твоём iPhone.")
                        .foregroundStyle(Theme.foregroundFaint)
                }

                Section {
                    Button {
                        showRecapShareSheet = true
                    } label: {
                        HStack {
                            Label("Итоги месяца и Share Card", systemImage: "sparkles.rectangle.stack")
                                .foregroundStyle(Theme.foreground)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(Theme.foregroundFaint)
                        }
                    }
                    .listRowBackground(Theme.surface)

                    Button {
                        appState.pendingShowOnboarding = true
                        dismiss()
                    } label: {
                        HStack {
                            Label("Показать обучение", systemImage: "sparkles")
                                .foregroundStyle(Theme.foreground)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption)
                                .foregroundStyle(Theme.foregroundFaint)
                        }
                    }
                    .listRowBackground(Theme.surface)

                    HStack {
                        Text("Aether")
                            .foregroundStyle(Theme.foregroundDim)
                        Spacer()
                        Text("v1.0.0 (iOS 16+)")
                            .foregroundStyle(Theme.foregroundFaint)
                    }
                    .listRowBackground(Theme.surface)
                }
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .aetherBackground()
            .navigationTitle("Настройки")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        commitGeniusTokenIfEntered()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .task {
                await refreshCacheSizes()
            }
            .overlay(alignment: .top) {
                ToastOverlayView(message: appState.toastMessage)
                    .animation(.easeInOut(duration: 0.22), value: appState.toastMessage)
            }
            .sheet(isPresented: $showCustomizeHome) {
                HomeCustomizeSheet()
                    .environmentObject(settings)
            }
            .sheet(isPresented: $showRecapShareSheet) {
                RecapShareCardSheet(initialMonthKey: ListeningStatsStore.shared.availableMonthKeys.first)
                    .environmentObject(appState)
                    .environmentObject(settings)
            }
            .alert("Выйти из аккаунта?", isPresented: $showLogoutConfirm) {
                Button("Отмена", role: .cancel) {}
                Button("Выйти", role: .destructive) {
                    Task { await appState.logout() }
                }
            } message: {
                Text("Ты выйдешь из аккаунта, а воспроизведение будет остановлено.")
            }
            .alert("Удалить токен Genius?", isPresented: $showClearGeniusConfirm) {
                Button("Отмена", role: .cancel) {}
                Button("Удалить", role: .destructive) {
                    settings.clearGeniusToken()
                    Task { await GeniusAPIService.shared.clearCache() }
                    appState.showToast("Токен Genius удалён")
                }
            } message: {
                Text("Разборы строчек с Genius перестанут загружаться, пока не вставишь токен заново.")
            }
            .alert("Удалить все загрузки?", isPresented: $showClearDownloadsConfirm) {
                Button("Отмена", role: .cancel) {}
                Button("Удалить", role: .destructive) {
                    Task {
                        await appState.clearAllDownloads()
                        await refreshCacheSizes()
                        appState.showToast("Все загрузки удалены")
                    }
                }
            } message: {
                Text("Все скачанные офлайн-треки будут удалены с iPhone.")
            }
            .alert("Скачать уже лайкнутые треки?", isPresented: $showAutoDownloadExistingAlert) {
                Button("Только новые", role: .cancel) {}
                Button("Скачать все") {
                    let missing = appState.likedTracks.filter { ($0.available || $0.isExternal) && !appState.isDownloaded($0) }
                    appState.startBatchDownload(missing, label: "Мне нравится")
                    appState.showToast("Загрузка \(missing.count) \(YMTimeFormat.plural(missing.count, one: "трек", few: "трека", many: "треков")) запущена")
                }
            } message: {
                let missingCount = appState.likedTracks.filter { ($0.available || $0.isExternal) && !appState.isDownloaded($0) }.count
                Text("Сейчас не скачано \(missingCount) \(YMTimeFormat.plural(missingCount, one: "трек", few: "трека", many: "треков")). Скачать их сейчас или сохранять только новые лайки?")
            }
        }
    }

    private var formattedCacheUsage: String {
        let total = audioCacheBytes + imageCacheBytes
        let mb = Double(total) / (1024.0 * 1024.0)
        return String(format: "%.1f МБ", mb)
    }

    private var formattedDownloadsUsage: String {
        let mb = Double(downloadsBytes) / (1024.0 * 1024.0)
        return String(format: "%.1f МБ", mb)
    }

    private func commitGeniusTokenIfEntered() {
        let cleaned = geniusTokenInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        settings.saveGeniusToken(cleaned)
        geniusTokenInput = ""
        Task { await GeniusAPIService.shared.clearCache() }
        appState.showToast("Токен Genius сохранён")
    }

    private func refreshCacheSizes() async {
        audioCacheBytes = await AudioDiskCache.shared.totalSizeBytes()
        imageCacheBytes = await ImageCache.shared.totalDiskSizeBytes()
        downloadsBytes = await AudioDiskCache.shared.downloadsSizeBytes()
    }

    private func clearAllCaches() async {
        isClearingCache = true
        await AudioDiskCache.shared.clear()
        await ImageCache.shared.clear()
        await player.clearStreamCache()
        await CensorBypassService.shared.clearCache()
        await GeniusAPIService.shared.clearCache()
        await appState.loadCensorBypassList()
        await refreshCacheSizes()
        isClearingCache = false
        appState.showToast("Кеш очищен")
    }
}
