import Combine
import Foundation
import UIKit
import WebKit

enum MainTab: Hashable {
    case home
    case search
    case library
    case settings
}

enum AppRoute: Hashable {
    case likedTracks
    case playlist(YMPlaylist)
    case album(String, String?)
    case artist(String, String?)
    case artistTracks(String, String)
}

@MainActor
final class AppState: ObservableObject {
    @Published var isAuthenticated: Bool = false
    @Published var isCheckingSession: Bool = true
    @Published var profile: YMUserProfile?
    @Published var authError: String?

    @Published var selectedTab: MainTab = .home
    @Published var showFullPlayer: Bool = false
    @Published var pendingRoute: AppRoute?

    // Library state
    @Published var likedTrackIDs: Set<String> = []
    @Published var dislikedTrackIDs: Set<String> = []
    @Published var censorBypassTrackIDs: Set<String> = []
    @Published var likedTracks: [YMTrack] = []
    @Published var playlists: [YMPlaylist] = []
    @Published var isLoadingLibrary: Bool = false

    // Home / Wave state
    @Published var stationInfo: YMStationInfo?
    @Published var wheelItems: [YMWheelItem] = []
    @Published var stations: [YMStationBrief] = []
    @Published var isLoadingHome: Bool = false

    // Toast notification
    @Published var toastMessage: String?
    private var toastTask: Task<Void, Never>?
    private var waveUpdateGeneration: UInt64 = 0

    let api: YandexAPIClient
    let lyricsService = YandexLyricsService()
    let settings: SettingsStore
    let player: AudioPlayerService

    private var cancellables: Set<AnyCancellable> = []

    init() {
        let storedToken = KeychainStore.load(.yandexOAuthToken) ?? ""
        self.api = YandexAPIClient(token: storedToken)
        self.settings = SettingsStore.shared
        self.player = AudioPlayerService(api: api, settings: settings)
        self.profile = PersistenceStore.loadProfile()

        self.player.onDislikeAITrack = { [weak self] track in
            await self?.dislikeTrack(track, skipIfCurrent: false)
        }

        // Forward player error messages to toast
        self.player.$errorMessage
            .compactMap { $0 }
            .sink { [weak self] msg in
                self?.showToast(msg)
            }
            .store(in: &cancellables)
    }

    // MARK: - Auth Lifecycle

    func bootstrap() async {
        isCheckingSession = true
        defer { isCheckingSession = false }

        guard let token = KeychainStore.load(.yandexOAuthToken), !token.isEmpty else {
            isAuthenticated = false
            return
        }

        await api.updateToken(token)
        do {
            let userProfile = try await api.accountStatus()
            profile = userProfile
            PersistenceStore.saveProfile(userProfile)
            isAuthenticated = true
            authError = nil
            await loadInitialData()
        } catch YMAPIError.unauthorized {
            KeychainStore.delete(.yandexOAuthToken)
            PersistenceStore.clearProfile()
            isAuthenticated = false
            authError = "Сессия истекла. Войдите снова."
        } catch {
            // Keep token if offline so user doesn't lose login on bad network.
            isAuthenticated = true
            await loadCensorBypassList()
            showToast("Офлайн-режим: \(error.localizedDescription)")
        }
    }

    func signIn(withToken rawToken: String) async {
        let cleaned = rawToken
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "OAuth ", with: "")
        guard !cleaned.isEmpty else {
            authError = "Введите OAuth-токен."
            return
        }

        isCheckingSession = true
        authError = nil
        await api.updateToken(cleaned)

        do {
            let userProfile = try await api.accountStatus()
            KeychainStore.save(cleaned, for: .yandexOAuthToken)
            PersistenceStore.saveProfile(userProfile)
            profile = userProfile
            isAuthenticated = true
            isCheckingSession = false
            await loadInitialData()
        } catch {
            await api.updateToken("")
            isCheckingSession = false
            authError = error.localizedDescription
        }
    }

    func logout() async {
        player.stopAndClear()
        KeychainStore.delete(.yandexOAuthToken)
        PersistenceStore.clearProfile()
        await api.updateToken("")

        // Clear WebView OAuth cookies so switching accounts actually prompts for login
        let dataStore = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await dataStore.removeData(ofTypes: types, modifiedSince: .distantPast)

        profile = nil
        likedTrackIDs = []
        dislikedTrackIDs = []
        likedTracks = []
        playlists = []
        stationInfo = nil
        wheelItems = []
        stations = []
        showFullPlayer = false
        isAuthenticated = false
        selectedTab = .home
    }

    // MARK: - Data Loading

    func loadInitialData() async {
        async let homeTask: Void = refreshHome()
        async let libTask: Void = refreshLibrary()
        async let censorTask: Void = loadCensorBypassList()
        _ = await (homeTask, libTask, censorTask)
    }

    func loadCensorBypassList() async {
        let ids = await CensorBypassService.shared.allTrackIDs()
        censorBypassTrackIDs = ids
    }

    func hasUncensoredVersion(_ track: YMTrack) -> Bool {
        guard settings.censorBypassEnabled else { return false }
        return censorBypassTrackIDs.contains(track.baseId) || censorBypassTrackIDs.contains(track.id)
    }

    func refreshHome() async {
        isLoadingHome = true
        defer { isLoadingHome = false }

        async let infoResult = try? api.stationInfo()
        async let wheelResult = try? api.wheel()
        async let stationsResult = try? api.stations()

        let (info, wheel, st) = await (infoResult, wheelResult, stationsResult)
        if let info { self.stationInfo = info }
        if let wheel { self.wheelItems = wheel }
        if let st { self.stations = st }
    }

    func refreshLibrary() async {
        if profile == nil || profile?.uid == 0 {
            if let freshProfile = try? await api.accountStatus() {
                profile = freshProfile
                PersistenceStore.saveProfile(freshProfile)
            }
        }
        guard let uid = profile?.uid, uid > 0 else { return }
        isLoadingLibrary = true
        defer { isLoadingLibrary = false }

        async let likedIdsReq = try? api.likedTrackIDs(uid: uid)
        async let dislikedIdsReq = try? api.dislikedTrackIDs(uid: uid)
        async let playlistsReq = try? api.playlists(uid: uid)

        let (lIds, dIds, pls) = await (likedIdsReq, dislikedIdsReq, playlistsReq)
        if let lIds {
            likedTrackIDs = Set(lIds)
            if let loadedTracks = try? await api.tracks(ids: Array(lIds.prefix(300))) {
                likedTracks = loadedTracks
            }
        }
        if let dIds {
            dislikedTrackIDs = Set(dIds)
        }
        if let pls {
            playlists = pls
        }
    }

    @discardableResult
    func updateWaveSettings(moodEnergy: String?, diversity: String?, language: String?) async -> Bool {
        waveUpdateGeneration &+= 1
        let gen = waveUpdateGeneration

        do {
            try await api.setStationSettings(
                station: YandexAPIClient.defaultStation,
                language: language,
                moodEnergy: moodEnergy,
                diversity: diversity
            )
            guard gen == waveUpdateGeneration else { return true }
            if let updated = try? await api.stationInfo() {
                stationInfo = updated
            }
            showToast("Настройки волны обновлены")
            if player.isWave && player.isPlaying && player.stationId == YandexAPIClient.defaultStation {
                await player.startWave(station: YandexAPIClient.defaultStation, name: "Моя волна")
            }
            return true
        } catch {
            guard gen == waveUpdateGeneration else { return false }
            showToast("Не удалось обновить настройки волны")
            return false
        }
    }

    // MARK: - Likes & Dislikes

    func isLiked(_ track: YMTrack) -> Bool {
        likedTrackIDs.contains(track.baseId) || likedTrackIDs.contains(track.id)
    }

    func isDisliked(_ track: YMTrack) -> Bool {
        dislikedTrackIDs.contains(track.baseId) || dislikedTrackIDs.contains(track.id)
    }

    func toggleLike(_ track: YMTrack) async {
        guard let uid = profile?.uid, uid > 0 else {
            showToast("Нет данных профиля")
            return
        }
        let currentlyLiked = isLiked(track)
        let idKey = track.baseId
        let previousLikedTracks = likedTracks
        let previousDisliked = dislikedTrackIDs.contains(idKey)

        // Optimistic update
        if currentlyLiked {
            likedTrackIDs.remove(idKey)
            likedTrackIDs.remove(track.id)
            likedTracks.removeAll { $0.baseId == idKey }
        } else {
            likedTrackIDs.insert(idKey)
            dislikedTrackIDs.remove(idKey)
            if !likedTracks.contains(where: { $0.baseId == idKey }) {
                likedTracks.insert(track, at: 0)
            }
        }

        let feedback = UIImpactFeedbackGenerator(style: .light)
        feedback.impactOccurred()

        do {
            try await api.setLike(uid: uid, trackId: idKey, dislike: false, remove: currentlyLiked)
            if !currentlyLiked && player.isWave {
                await api.sendWaveFeedback(station: player.stationId, type: "like", trackId: track.id)
            }
        } catch {
            // Full rollback on failure
            if currentlyLiked {
                likedTrackIDs.insert(idKey)
            } else {
                likedTrackIDs.remove(idKey)
            }
            if previousDisliked {
                dislikedTrackIDs.insert(idKey)
            }
            likedTracks = previousLikedTracks
            showToast("Не удалось обновить лайк")
        }
    }

    func dislikeTrack(_ track: YMTrack, skipIfCurrent: Bool = true) async {
        guard let uid = profile?.uid, uid > 0 else { return }
        let idKey = track.baseId
        let currentlyDisliked = isDisliked(track)
        let previouslyLiked = isLiked(track)
        let previousLikedTracks = likedTracks

        if currentlyDisliked {
            dislikedTrackIDs.remove(idKey)
        } else {
            dislikedTrackIDs.insert(idKey)
            likedTrackIDs.remove(idKey)
            likedTracks.removeAll { $0.baseId == idKey }
        }

        do {
            try await api.setLike(uid: uid, trackId: idKey, dislike: true, remove: currentlyDisliked)
            if !currentlyDisliked {
                if player.isWave {
                    await api.sendWaveFeedback(station: player.stationId, type: "dislike", trackId: track.id)
                }
                showToast("Трек добавлен в дизлайки")
                if skipIfCurrent && player.currentTrack?.id == track.id {
                    await player.next(autoFinished: false)
                }
            }
        } catch {
            // Rollback on failure
            if currentlyDisliked {
                dislikedTrackIDs.insert(idKey)
            } else {
                dislikedTrackIDs.remove(idKey)
            }
            if previouslyLiked {
                likedTrackIDs.insert(idKey)
            }
            likedTracks = previousLikedTracks
            showToast("Не удалось поставить дизлайк")
        }
    }

    // MARK: - Cross-screen Navigation

    func navigateFromPlayer(to route: AppRoute) {
        showFullPlayer = false
        selectedTab = .home
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            self?.pendingRoute = route
        }
    }

    // MARK: - Toast

    func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_800_000_000)
            guard !Task.isCancelled else { return }
            self?.toastMessage = nil
        }
    }
}
