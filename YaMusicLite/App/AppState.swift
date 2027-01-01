import Combine
import Foundation
import UIKit
import WebKit
import WidgetKit

enum MainTab: Hashable {
    case home
    case explore
    case search
    case library
}

struct BatchDownloadProgress: Equatable {
    let label: String
    let completed: Int
    let total: Int
}

struct LikedBackfillProgress: Equatable {
    let loaded: Int
    let total: Int
}

enum AppRoute: Hashable {
    case likedTracks
    case playlists
    case downloads
    case likedAlbums
    case likedArtists
    case stats
    case playlist(YMPlaylist)
    case externalPlaylist(YMExternalPlaylist)
    case album(String, String?)
    case artist(String, String?)
    case artistTracks(String, String)
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var isAuthenticated: Bool = false
    @Published var isCheckingSession: Bool = true
    @Published var profile: YMUserProfile?
    @Published var authError: String?

    @Published var selectedTab: MainTab = .home
    @Published var showFullPlayer: Bool = false
    @Published var showSettings: Bool = false
    @Published var showOnboarding: Bool = false
    var pendingShowOnboarding: Bool = false
    var pendingShowSettings: Bool = false
    @Published var pendingRouteByTab: [MainTab: AppRoute] = [:]
    @Published var trackForPlaylistSheet: YMTrack?
    @Published var pendingExternalSearchQuery: String?
    @Published var tabResetCounts: [MainTab: Int] = [
        .home: 0,
        .explore: 0,
        .search: 0,
        .library: 0
    ]

    func resetTab(_ tab: MainTab) {
        tabResetCounts[tab, default: 0] += 1
    }

    // Library state
    @Published var likedTrackIDs: Set<String> = []
    @Published var dislikedTrackIDs: Set<String> = []
    @Published var likedAlbumIDs: Set<String> = []
    @Published var likedArtistIDs: Set<String> = []
    @Published var censorBypassTrackIDs: Set<String> = []
    @Published var likedTracks: [YMTrack] = [] {
        didSet { likedTracksVersion &+= 1 }
    }
    @Published var likedTracksVersion: UInt64 = 0
    @Published var likedExternalTracks: [YMTrack] = []
    @Published var downloadedTracks: [YMTrack] = []
    @Published var downloadedTrackIDs: Set<String> = [] {
        didSet { downloadedTracksVersion &+= 1 }
    }
    @Published var downloadedTracksVersion: UInt64 = 0
    @Published var downloadingTrackIDs: Set<String> = []
    @Published var batchDownloadProgress: BatchDownloadProgress?
    @Published var likedBackfillProgress: LikedBackfillProgress?
    @Published var likedAlbums: [YMAlbumBrief] = []
    @Published var likedArtists: [YMArtist] = []
    @Published var playlists: [YMPlaylist] = []
    @Published var isLoadingLibrary: Bool = false

    private var likedBackfillTask: Task<Void, Never>?
    private var batchDownloadTask: Task<Void, Never>?
    private var batchDownloadGeneration: UInt64 = 0
    private var chartGeneration: UInt64 = 0

    var visiblePlaylists: [YMPlaylist] {
        playlists.filter { !settings.hiddenPlaylistIDs.contains($0.id) }
    }

    var hiddenPlaylists: [YMPlaylist] {
        playlists.filter { settings.hiddenPlaylistIDs.contains($0.id) }
    }

    // Home / Wave state
    @Published var stationInfo: YMStationInfo?
    @Published var wheelItems: [YMWheelItem] = []
    @Published var stations: [YMStationBrief] = []
    @Published var isLoadingHome: Bool = false

    // Explore (New Releases & Trends) state
    @Published var newReleases: [YMNewRelease] = []
    @Published var chartTracks: [YMChartTrackItem] = []
    @Published var chartRegion: YMChartRegion = .russia
    @Published var isLoadingExplore: Bool = false
    @Published var exploreError: String?

    // Toast notification
    @Published var toastMessage: String?
    private var toastTask: Task<Void, Never>?
    private var widgetSyncTask: Task<Void, Never>?
    private var lastSyncedWidgetArtworkTrackId: String?
    private var lastSyncedWidgetFingerprint: String?
    private var pendingDeepLinkURL: URL?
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
        let savedExternalLikes = PersistenceStore.loadLikedExternalTracks()
        let cachedLikedTracks = PersistenceStore.loadLikedTracksCache()
        let cachedPlaylists = PersistenceStore.loadPlaylistsCache()
        let cachedAlbums = PersistenceStore.loadLikedAlbumsCache()
        let cachedArtists = PersistenceStore.loadLikedArtistsCache()
        let savedDownloads = PersistenceStore.loadDownloadedTracks()

        self.likedExternalTracks = savedExternalLikes
        self.downloadedTracks = savedDownloads
        self.downloadedTrackIDs = Set(savedDownloads.map { $0.baseId })
        self.playlists = cachedPlaylists
        self.likedAlbums = cachedAlbums
        self.likedAlbumIDs = Set(cachedAlbums.map { $0.id })
        self.likedArtists = cachedArtists
        self.likedArtistIDs = Set(cachedArtists.map { $0.id })

        var initialSeen = Set<String>()
        var initialLiked: [YMTrack] = []
        for t in savedExternalLikes where initialSeen.insert(t.baseId).inserted {
            initialLiked.append(t)
        }
        for t in cachedLikedTracks where initialSeen.insert(t.baseId).inserted {
            initialLiked.append(t)
        }
        self.likedTracks = initialLiked
        self.likedTrackIDs = initialSeen

        self.player.onDislikeAITrack = { [weak self] track in
            await self?.dislikeTrack(track, skipIfCurrent: false)
        }
        self.player.onToggleLikeCurrentTrack = { [weak self] track in
            await self?.toggleLike(track)
        }
        self.player.isTrackLikedProvider = { [weak self] track in
            self?.isLiked(track) ?? false
        }
        self.player.onWidgetStateChanged = { [weak self] artwork in
            self?.scheduleWidgetSync(artworkImage: artwork)
        }

        // Register in-process iOS 17+ Widget AppIntent bridge
        AetherPlaybackBridge.shared.handler = { [weak self] rawCommand in
            guard let self else { return }
            await self.handleWidgetCommand(rawCommand)
        }

        // Keep widget accent colors synced whenever theme changes
        self.settings.$accentTheme
            .dropFirst()
            .sink { [weak self] _ in
                self?.scheduleWidgetSync()
            }
            .store(in: &cancellables)

        // Forward player error messages to toast
        self.player.$errorMessage
            .compactMap { $0 }
            .sink { [weak self] msg in
                self?.showToast(msg)
            }
            .store(in: &cancellables)

        // Sync restored session state to Home Screen Widget immediately
        scheduleWidgetSync()
    }

    // MARK: - Auth Lifecycle

    func bootstrap() async {
        guard let token = KeychainStore.load(.yandexOAuthToken), !token.isEmpty else {
            isAuthenticated = false
            isCheckingSession = false
            return
        }

        await api.updateToken(token)

        // If we already have a cached profile & offline library on disk, open UI immediately (zero dead-Wi-Fi stall!)
        if profile != nil {
            isAuthenticated = true
            isCheckingSession = false
            await replayPendingDeepLinkIfAny()
        } else {
            isCheckingSession = true
        }

        do {
            let userProfile = try await api.accountStatus()
            guard await api.currentToken() == token else { return }
            profile = userProfile
            PersistenceStore.saveProfile(userProfile)
            isAuthenticated = true
            isCheckingSession = false
            authError = nil
            await loadInitialData()
            await replayPendingDeepLinkIfAny()
            await consumePendingWidgetActionIfAny()
            scheduleWidgetSync()
        } catch YMAPIError.unauthorized {
            guard await api.currentToken() == token else { return }
            player.stopAndClear()
            KeychainStore.delete(.yandexOAuthToken)
            PersistenceStore.clearProfile()
            showFullPlayer = false
            showSettings = false
            showOnboarding = false
            pendingShowOnboarding = false
            pendingShowSettings = false
            trackForPlaylistSheet = nil
            isAuthenticated = false
            isCheckingSession = false
            authError = "Сессия истекла. Войди снова."
        } catch {
            guard await api.currentToken() == token else { return }
            // Keep token & offline cache if offline so user doesn't lose login on bad network.
            isAuthenticated = true
            isCheckingSession = false
            await loadCensorBypassList()
            await replayPendingDeepLinkIfAny()
            await consumePendingWidgetActionIfAny()
            scheduleWidgetSync()
            showToast("Офлайн-режим")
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
            authError = error.localizedDescription
        }
    }

    func logout() async {
        player.stopAndClear(clearUserHistory: true)
        likedBackfillTask?.cancel()
        likedBackfillProgress = nil
        batchDownloadTask?.cancel()
        batchDownloadProgress = nil
        KeychainStore.delete(.yandexOAuthToken)
        PersistenceStore.clearProfile()
        PersistenceStore.clearLibraryCaches()
        PersistenceStore.clearLikedExternalTracks()
        PersistenceStore.clearWaveHistory()
        ListeningStatsStore.shared.reset()
        UserDefaults.standard.removeObject(forKey: "aether_search_history_v1")
        settings.hiddenPlaylistIDs.removeAll()
        await api.updateToken("")

        // Clear WebView OAuth cookies so switching accounts actually prompts for login
        let dataStore = WKWebsiteDataStore.default()
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await dataStore.removeData(ofTypes: types, modifiedSince: .distantPast)

        profile = nil
        likedTrackIDs = []
        dislikedTrackIDs = []
        likedAlbumIDs = []
        likedArtistIDs = []
        likedTracks = []
        likedExternalTracks = []
        likedAlbums = []
        likedArtists = []
        playlists = []
        stationInfo = nil
        wheelItems = []
        stations = []
        newReleases = []
        chartTracks = []
        exploreError = nil
        showFullPlayer = false
        showSettings = false
        showOnboarding = false
        pendingShowOnboarding = false
        pendingShowSettings = false
        isAuthenticated = false
        selectedTab = .home
        lastSyncedWidgetArtworkTrackId = nil
        lastSyncedWidgetFingerprint = nil
        pendingDeepLinkURL = nil
        WidgetSharedStore.saveSnapshot(.placeholder)
        WidgetSharedStore.saveArtworkImage(nil)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Data Loading

    func loadInitialData() async {
        async let homeTask: Void = refreshHome()
        async let libTask: Void = refreshLibrary()
        async let exploreTask: Void = refreshExplore()
        async let censorTask: Void = loadCensorBypassList()
        _ = await (homeTask, libTask, exploreTask, censorTask)
    }

    func refreshExplore(region: YMChartRegion? = nil) async {
        if isLoadingExplore && region == nil { return }
        let targetRegion = region ?? chartRegion
        chartRegion = targetRegion
        chartGeneration &+= 1
        let myChartGen = chartGeneration
        isLoadingExplore = true
        exploreError = nil
        defer {
            if myChartGen == chartGeneration {
                isLoadingExplore = false
            }
        }

        async let releasesReq: [YMNewRelease]? = try? api.newReleases()
        async let chartReq: [YMChartTrackItem]? = try? api.chart(region: targetRegion)

        let (releases, chart) = await (releasesReq, chartReq)
        if let releases, !releases.isEmpty {
            self.newReleases = releases
        }
        if myChartGen == chartGeneration, let chart, !chart.isEmpty {
            self.chartTracks = chart
        }
        if self.newReleases.isEmpty && self.chartTracks.isEmpty {
            self.exploreError = "Не удалось загрузить новинки и тренды. Проверь интернет."
        }
    }

    func switchChartRegion(_ region: YMChartRegion) async {
        chartRegion = region
        chartGeneration &+= 1
        let myChartGen = chartGeneration
        isLoadingExplore = true
        defer {
            if myChartGen == chartGeneration {
                isLoadingExplore = false
            }
        }
        if let chart = try? await api.chart(region: region), !chart.isEmpty {
            guard myChartGen == chartGeneration else { return }
            self.chartTracks = chart
        } else if myChartGen == chartGeneration {
            showToast("Не удалось загрузить чарт")
        }
    }

    func loadCensorBypassList() async {
        let ids = await CensorBypassService.shared.allTrackIDs()
        censorBypassTrackIDs = ids
    }

    func hasUncensoredVersion(_ track: YMTrack) -> Bool {
        guard settings.censorBypassEnabled else { return false }
        return censorBypassTrackIDs.contains(track.baseId) || censorBypassTrackIDs.contains(track.id)
    }

    func reportCensoredTrack(_ track: YMTrack) async {
        guard !track.isExternal else { return }
        if censorBypassTrackIDs.contains(track.baseId) || censorBypassTrackIDs.contains(track.id) {
            showToast("Этот трек уже есть в базе обхода цензуры")
            return
        }
        let outcome = await CensorBypassService.shared.reportCensoredTrack(trackId: track.id)
        switch outcome {
        case .sent:
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            showToast("Спасибо! Трек отправлен в базу FckCensor")
        case .alreadyReported:
            showToast("Ты уже сообщал о цензуре в этом треке")
        case .failed:
            showToast("Не удалось отправить заявку, проверь интернет")
        }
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
        async let albumsReq = try? api.likedAlbums(uid: uid)
        async let artistsReq = try? api.likedArtists(uid: uid)

        let (lIds, dIds, pls, albs, arts) = await (likedIdsReq, dislikedIdsReq, playlistsReq, albumsReq, artistsReq)
        let localExt = likedExternalTracks.isEmpty
            ? PersistenceStore.loadLikedExternalTracks()
            : likedExternalTracks
        likedExternalTracks = localExt
        let extIds = Set(localExt.map { $0.id })

        if let lIds {
            likedTrackIDs = Set(lIds).union(extIds)
            if let loadedTracks = try? await api.tracks(ids: Array(lIds.prefix(300))) {
                var seen = Set<String>()
                var merged: [YMTrack] = []
                for t in localExt where seen.insert(t.baseId).inserted {
                    merged.append(t)
                }
                for t in loadedTracks where seen.insert(t.baseId).inserted {
                    merged.append(t)
                }
                likedTracks = merged
                PersistenceStore.saveLikedTracksCache(loadedTracks)

                // Backfill remaining liked tracks beyond 300 in background batches so filter & shuffle cover 100%
                likedBackfillTask?.cancel()
                if lIds.count > 300 {
                    let remainingIds = Array(lIds.dropFirst(300))
                    let totalCount = lIds.count
                    likedBackfillProgress = LikedBackfillProgress(loaded: loadedTracks.count, total: totalCount)
                    likedBackfillTask = Task { [weak self] in
                        guard let self else { return }
                        var allYandex = loadedTracks
                        var seenIds = Set(self.likedTracks.map { $0.baseId })
                        for start in stride(from: 0, to: remainingIds.count, by: 300) {
                            if Task.isCancelled { return }
                            let end = min(start + 300, remainingIds.count)
                            let batchIds = Array(remainingIds[start..<end])
                            if let batch = try? await self.api.tracks(ids: batchIds), !batch.isEmpty {
                                if Task.isCancelled { return }
                                var appended: [YMTrack] = []
                                for t in batch where self.likedTrackIDs.contains(t.baseId) && seenIds.insert(t.baseId).inserted {
                                    appended.append(t)
                                    allYandex.append(t)
                                }
                                if !appended.isEmpty {
                                    self.likedTracks.append(contentsOf: appended)
                                }
                                self.likedBackfillProgress = LikedBackfillProgress(
                                    loaded: min(totalCount, allYandex.count),
                                    total: totalCount
                                )
                            }
                        }
                        if !Task.isCancelled {
                            self.likedBackfillProgress = nil
                            PersistenceStore.saveLikedTracksCache(allYandex)
                        }
                    }
                } else {
                    likedBackfillProgress = nil
                }
            } else if likedTracks.isEmpty && !localExt.isEmpty {
                likedTracks = localExt
            }
        } else if !localExt.isEmpty {
            likedTrackIDs.formUnion(extIds)
            if likedTracks.isEmpty {
                likedTracks = localExt
            }
        }
        if let dIds {
            dislikedTrackIDs = Set(dIds)
        }
        if let pls {
            playlists = pls
            PersistenceStore.savePlaylistsCache(pls)
        }
        if let albs {
            likedAlbums = albs
            likedAlbumIDs = Set(albs.map { $0.id })
            PersistenceStore.saveLikedAlbumsCache(albs)
        }
        if let arts {
            likedArtists = arts
            likedArtistIDs = Set(arts.map { $0.id })
            PersistenceStore.saveLikedArtistsCache(arts)
        }
        player.refreshRemoteLikeState()
    }

    // MARK: - Playlist CRUD

    @discardableResult
    func createPlaylist(title: String) async -> YMPlaylist? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showToast("Введи название плейлиста")
            return nil
        }
        guard let uid = profile?.uid, uid > 0 else {
            showToast("Нет данных профиля")
            return nil
        }
        do {
            let created = try await api.createPlaylist(uid: uid, title: trimmed)
            playlists.insert(created, at: 0)
            PersistenceStore.savePlaylistsCache(playlists)
            showToast("Плейлист «\(created.title)» создан")
            return created
        } catch {
            showToast(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    func renamePlaylist(_ playlist: YMPlaylist, to newTitle: String) async -> YMPlaylist? {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showToast("Название не может быть пустым")
            return nil
        }
        guard let uid = profile?.uid, uid > 0 else { return nil }
        do {
            let updated = try await api.renamePlaylist(uid: uid, kind: playlist.kind, title: trimmed)
            if let idx = playlists.firstIndex(where: { $0.id == playlist.id }) {
                let merged = YMPlaylist(
                    kind: playlist.kind,
                    ownerUid: playlist.ownerUid,
                    title: updated.title,
                    trackCount: max(playlist.trackCount, updated.trackCount),
                    coverURL: updated.coverURL ?? playlist.coverURL,
                    ownerName: updated.ownerName ?? playlist.ownerName
                )
                playlists[idx] = merged
                PersistenceStore.savePlaylistsCache(playlists)
                showToast("Переименовано в «\(merged.title)»")
                return merged
            }
            return updated
        } catch {
            showToast(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    func deletePlaylist(_ playlist: YMPlaylist) async -> Bool {
        guard let uid = profile?.uid, uid > 0 else { return false }
        do {
            try await api.deletePlaylist(uid: uid, kind: playlist.kind)
            playlists.removeAll { $0.id == playlist.id }
            settings.hiddenPlaylistIDs.remove(playlist.id)
            PersistenceStore.savePlaylistsCache(playlists)
            showToast("Плейлист удалён")
            return true
        } catch {
            showToast(error.localizedDescription)
            return false
        }
    }

    func removeTrackFromPlaylist(_ playlist: YMPlaylist, at index: Int) async -> Bool {
        guard let uid = profile?.uid, uid > 0 else { return false }
        do {
            try await api.playlistRemoveTrack(uid: uid, kind: playlist.kind, at: index)
            if let idx = playlists.firstIndex(where: { $0.id == playlist.id }) {
                let old = playlists[idx]
                playlists[idx] = YMPlaylist(
                    kind: old.kind,
                    ownerUid: old.ownerUid,
                    title: old.title,
                    trackCount: max(0, old.trackCount - 1),
                    coverURL: old.coverURL,
                    ownerName: old.ownerName
                )
                PersistenceStore.savePlaylistsCache(playlists)
            }
            showToast("Трек убран из плейлиста")
            return true
        } catch {
            showToast(error.localizedDescription)
            return false
        }
    }

    func incrementPlaylistTrackCount(kind: Int64) {
        if let idx = playlists.firstIndex(where: { $0.kind == kind && $0.ownerUid == profile?.uid }) {
            let old = playlists[idx]
            playlists[idx] = YMPlaylist(
                kind: old.kind,
                ownerUid: old.ownerUid,
                title: old.title,
                trackCount: old.trackCount + 1,
                coverURL: old.coverURL,
                ownerName: old.ownerName
            )
            PersistenceStore.savePlaylistsCache(playlists)
        }
    }

    // MARK: - Permanent Offline Downloads

    func isDownloaded(_ track: YMTrack) -> Bool {
        downloadedTrackIDs.contains(track.baseId)
    }

    func isDownloading(_ track: YMTrack) -> Bool {
        downloadingTrackIDs.contains(track.baseId)
    }

    func toggleDownload(_ track: YMTrack) async {
        let key = track.baseId
        if downloadedTrackIDs.contains(key) {
            await AudioDiskCache.shared.removeDownload(trackId: track.id)
            downloadedTrackIDs.remove(key)
            downloadedTracks.removeAll { $0.baseId == key }
            PersistenceStore.saveDownloadedTracks(downloadedTracks)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showToast("Загрузка удалена")
            return
        }

        guard !downloadingTrackIDs.contains(key) else { return }
        downloadingTrackIDs.insert(key)
        showToast("Скачиваем «\(track.title)»...")
        defer { downloadingTrackIDs.remove(key) }

        do {
            try await player.downloadTrackForOffline(track)
            downloadedTrackIDs.insert(key)
            downloadedTracks.removeAll { $0.baseId == key }
            downloadedTracks.insert(track, at: 0)
            PersistenceStore.saveDownloadedTracks(downloadedTracks)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            showToast("Сохранено на iPhone")
        } catch {
            showToast(error.localizedDescription)
        }
    }

    func downloadBatch(_ tracks: [YMTrack], label: String) async {
        startBatchDownload(tracks, label: label)
    }

    func startBatchDownload(_ tracks: [YMTrack], label: String) {
        let pending = tracks.filter { ($0.available || $0.isExternal) && !isDownloaded($0) && !isDownloading($0) }
        guard !pending.isEmpty else {
            showToast("Все доступные треки уже скачаны")
            return
        }

        batchDownloadTask?.cancel()
        batchDownloadGeneration &+= 1
        let myBatchGen = batchDownloadGeneration
        let total = pending.count
        batchDownloadProgress = BatchDownloadProgress(label: label, completed: 0, total: total)

        batchDownloadTask = Task { [weak self] in
            guard let self else { return }
            var saved = 0
            var processed = 0
            for track in pending {
                if Task.isCancelled || self.batchDownloadGeneration != myBatchGen { break }
                let key = track.baseId
                self.downloadingTrackIDs.insert(key)
                do {
                    try await self.player.downloadTrackForOffline(track)
                    // Always register an already-written file so it never becomes an orphan on disk
                    self.downloadedTrackIDs.insert(key)
                    self.downloadedTracks.removeAll { $0.baseId == key }
                    self.downloadedTracks.insert(track, at: 0)
                    PersistenceStore.saveDownloadedTracks(self.downloadedTracks)
                    saved += 1
                } catch {
                    // Continue with remaining tracks
                }
                if self.batchDownloadGeneration == myBatchGen {
                    self.downloadingTrackIDs.remove(key)
                }
                processed += 1
                if !Task.isCancelled && self.batchDownloadGeneration == myBatchGen {
                    self.batchDownloadProgress = BatchDownloadProgress(label: label, completed: processed, total: total)
                }
            }
            PersistenceStore.saveDownloadedTracks(self.downloadedTracks)
            if !Task.isCancelled && self.batchDownloadGeneration == myBatchGen {
                self.batchDownloadProgress = nil
                self.showToast("Скачано \(saved) из \(total)")
            }
        }
    }

    func cancelBatchDownload() {
        batchDownloadTask?.cancel()
        batchDownloadTask = nil
        batchDownloadProgress = nil
        PersistenceStore.saveDownloadedTracks(downloadedTracks)
        showToast("Загрузка остановлена")
    }

    func clearAllDownloads() async {
        batchDownloadTask?.cancel()
        batchDownloadTask = nil
        batchDownloadProgress = nil
        await AudioDiskCache.shared.clearDownloads()
        downloadedTrackIDs.removeAll()
        downloadedTracks.removeAll()
        PersistenceStore.clearDownloadedTracks()
    }

    func searchExternalFromUnavailable(_ track: YMTrack) {
        let query = "\(track.artistNames) \(track.title)".trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        showFullPlayer = false
        selectedTab = .search
        pendingExternalSearchQuery = query
    }

    // MARK: - Album & Artist Likes

    func isAlbumLiked(_ albumId: String) -> Bool {
        likedAlbumIDs.contains(albumId)
    }

    func isArtistLiked(_ artistId: String) -> Bool {
        likedArtistIDs.contains(artistId)
    }

    func toggleAlbumLike(_ album: YMAlbumBrief) async {
        guard let uid = profile?.uid, uid > 0 else {
            showToast("Нет данных профиля")
            return
        }
        let currentlyLiked = isAlbumLiked(album.id)
        let prevAlbums = likedAlbums

        if currentlyLiked {
            likedAlbumIDs.remove(album.id)
            likedAlbums.removeAll { $0.id == album.id }
        } else {
            likedAlbumIDs.insert(album.id)
            if !likedAlbums.contains(where: { $0.id == album.id }) {
                likedAlbums.insert(album, at: 0)
            }
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        do {
            try await api.setAlbumLike(uid: uid, albumId: album.id, remove: currentlyLiked)
            PersistenceStore.saveLikedAlbumsCache(likedAlbums)
            showToast(currentlyLiked ? "Альбом убран из любимых" : "Альбом добавлен в медиатеку")
        } catch {
            if currentlyLiked { likedAlbumIDs.insert(album.id) } else { likedAlbumIDs.remove(album.id) }
            likedAlbums = prevAlbums
            showToast("Не удалось обновить лайк альбома")
        }
    }

    func toggleArtistLike(_ artist: YMArtist) async {
        guard let uid = profile?.uid, uid > 0 else {
            showToast("Нет данных профиля")
            return
        }
        let currentlyLiked = isArtistLiked(artist.id)
        let prevArtists = likedArtists

        if currentlyLiked {
            likedArtistIDs.remove(artist.id)
            likedArtists.removeAll { $0.id == artist.id }
        } else {
            likedArtistIDs.insert(artist.id)
            if !likedArtists.contains(where: { $0.id == artist.id }) {
                likedArtists.insert(artist, at: 0)
            }
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        do {
            try await api.setArtistLike(uid: uid, artistId: artist.id, remove: currentlyLiked)
            PersistenceStore.saveLikedArtistsCache(likedArtists)
            showToast(currentlyLiked ? "Отписка от артиста" : "Артист добавлен в медиатеку")
        } catch {
            if currentlyLiked { likedArtistIDs.insert(artist.id) } else { likedArtistIDs.remove(artist.id) }
            likedArtists = prevArtists
            showToast("Не удалось обновить подписку на артиста")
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
            if player.isWave && player.stationId == YandexAPIClient.defaultStation {
                if player.isPlaying {
                    await player.startWave(station: YandexAPIClient.defaultStation, name: "Моя волна")
                } else {
                    player.markWaveSettingsDirty()
                }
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
        if track.isExternal {
            return likedTrackIDs.contains(track.id)
        }
        return likedTrackIDs.contains(track.baseId) || likedTrackIDs.contains(track.id)
    }

    func isDisliked(_ track: YMTrack) -> Bool {
        if track.isExternal {
            return dislikedTrackIDs.contains(track.id)
        }
        return dislikedTrackIDs.contains(track.baseId) || dislikedTrackIDs.contains(track.id)
    }

    func toggleLike(_ track: YMTrack) async {
        if track.isExternal {
            let currentlyLiked = isLiked(track)
            if currentlyLiked {
                likedTrackIDs.remove(track.id)
                likedExternalTracks.removeAll { $0.id == track.id }
                likedTracks.removeAll { $0.id == track.id }
                showToast("Убрано из избранного")
            } else {
                likedTrackIDs.insert(track.id)
                likedExternalTracks.removeAll { $0.id == track.id }
                likedExternalTracks.insert(track, at: 0)
                if !likedTracks.contains(where: { $0.id == track.id }) {
                    likedTracks.insert(track, at: 0)
                }
                showToast("Добавлено в избранное")
                if settings.autoDownloadLikedTracks && !isDownloaded(track) {
                    Task { await self.autoDownloadSingleTrack(track) }
                }
            }
            PersistenceStore.saveLikedExternalTracks(likedExternalTracks)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            player.refreshRemoteLikeState()
            scheduleWidgetSync()
            return
        }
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
        player.refreshRemoteLikeState()
        scheduleWidgetSync()

        do {
            try await api.setLike(uid: uid, trackId: idKey, dislike: false, remove: currentlyLiked)
            PersistenceStore.saveLikedTracksCache(likedTracks.filter { !$0.isExternal })
            if !currentlyLiked && player.isWave && player.currentTrack?.id == track.id {
                await api.sendWaveFeedback(
                    station: player.stationId,
                    sessionId: player.currentWaveSessionId,
                    type: "like",
                    trackId: player.wireTrackId(for: track),
                    batchId: player.currentWaveBatchId
                )
            }
            if !currentlyLiked && settings.autoDownloadLikedTracks && !isDownloaded(track) {
                Task { await self.autoDownloadSingleTrack(track) }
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
            player.refreshRemoteLikeState()
            showToast("Не удалось обновить лайк")
        }
    }

    func dislikeTrack(_ track: YMTrack, skipIfCurrent: Bool = true) async {
        if track.isExternal {
            showToast("Дизлайки не поддерживаются для внешних треков")
            return
        }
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
            PersistenceStore.saveLikedTracksCache(likedTracks.filter { !$0.isExternal })
            player.refreshRemoteLikeState()
            if !currentlyDisliked {
                if player.isWave && player.currentTrack?.id == track.id {
                    await api.sendWaveFeedback(
                        station: player.stationId,
                        sessionId: player.currentWaveSessionId,
                        type: "dislike",
                        trackId: player.wireTrackId(for: track),
                        batchId: player.currentWaveBatchId
                    )
                }
                showToast("Трек добавлен в дизлайки")
                if skipIfCurrent && player.currentTrack?.id == track.id {
                    await player.next(autoFinished: false, skipWaveFeedback: true)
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

    private func autoDownloadSingleTrack(_ track: YMTrack) async {
        let key = track.baseId
        guard !downloadedTrackIDs.contains(key), !downloadingTrackIDs.contains(key) else { return }
        downloadingTrackIDs.insert(key)
        defer { downloadingTrackIDs.remove(key) }
        do {
            try await player.downloadTrackForOffline(track)
            downloadedTrackIDs.insert(key)
            downloadedTracks.removeAll { $0.baseId == key }
            downloadedTracks.insert(track, at: 0)
            PersistenceStore.saveDownloadedTracks(downloadedTracks)
        } catch {
            // Silent background auto-download failure
        }
    }

    // MARK: - Home Screen Widget Sync & Deep Links

    private func buildWidgetSnapshotAndFingerprint() -> (snapshot: WidgetPlaybackSnapshot, fingerprint: String) {
        let track = player.currentTrack
        let liked = track.map { isLiked($0) } ?? false
        let recents = player.recentTracks.prefix(3).map {
            WidgetRecentTrack(id: $0.id, title: $0.title, artist: $0.artistNames)
        }
        let snap = WidgetPlaybackSnapshot(
            trackId: track?.id,
            title: track?.title ?? (player.isWave ? player.stationName : "Моя волна"),
            artist: track?.artistNames ?? "Нажми, чтобы включить музыку",
            isPlaying: player.isPlaying,
            isWave: player.isWave,
            stationName: player.stationName,
            isLiked: liked,
            accentHex: settings.accentTheme.colorHex,
            accentDarkForeground: settings.accentTheme.usesDarkForeground,
            isYinYang: settings.accentTheme.isDualTone,
            updatedAt: Date(),
            recentTracks: recents
        )
        let recentKey = recents.map(\.id).joined(separator: ",")
        let fp = "\(snap.trackId ?? "")|\(snap.title)|\(snap.artist)|\(snap.isPlaying)|\(snap.isWave)|\(snap.stationName)|\(snap.isLiked)|\(snap.accentHex)|\(snap.isYinYang)|\(recentKey)"
        return (snap, fp)
    }

    func scheduleWidgetSync(artworkImage: UIImage? = nil) {
        let (snapshot, fingerprint) = buildWidgetSnapshotAndFingerprint()
        let trackId = player.currentTrack?.id
        let needsArtworkWrite = (artworkImage != nil && trackId != lastSyncedWidgetArtworkTrackId)
            || (trackId != lastSyncedWidgetArtworkTrackId)
        // Skip redundant WidgetCenter reloads (e.g. seek / playbackSpeed / duration drift) to preserve daily widget budget
        if fingerprint == lastSyncedWidgetFingerprint && !needsArtworkWrite {
            return
        }

        let coverURL = player.currentTrack?.coverURL

        widgetSyncTask?.cancel()
        widgetSyncTask = Task {
            try? await Task.sleep(nanoseconds: 220_000_000)
            guard !Task.isCancelled else { return }

            var imgToSave = artworkImage
            if imgToSave == nil && needsArtworkWrite, let coverURL {
                imgToSave = await ImageCache.shared.image(for: coverURL)
            }
            guard !Task.isCancelled else { return }

            let writeArtwork = needsArtworkWrite && (imgToSave != nil || coverURL == nil)
            await Task.detached(priority: .utility) {
                WidgetSharedStore.saveSnapshot(snapshot)
                if writeArtwork {
                    WidgetSharedStore.saveArtworkImage(imgToSave)
                }
            }.value

            guard !Task.isCancelled else { return }
            self.lastSyncedWidgetFingerprint = fingerprint
            if writeArtwork {
                self.lastSyncedWidgetArtworkTrackId = trackId
            }
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    func handleWidgetCommand(_ rawCommand: String) async {
        // Support headless background AudioPlaybackIntent execution even before UI bootstrap() ran
        if !isAuthenticated {
            if let token = KeychainStore.load(.yandexOAuthToken), !token.isEmpty {
                await api.updateToken(token)
            } else {
                return
            }
        }
        switch rawCommand.lowercased() {
        case "playpause":
            if player.currentTrack != nil {
                player.togglePlayPause()
            } else {
                await player.startWave(station: YandexAPIClient.defaultStation, name: "Моя волна")
            }
        case "next":
            if player.currentTrack != nil {
                await player.next(autoFinished: false)
            }
        case "prev":
            if player.currentTrack != nil {
                await player.previous(forceTrackSwitch: true)
            }
        case "like":
            if let track = player.currentTrack {
                await toggleLike(track)
            }
        case "wave":
            await player.startWave(station: YandexAPIClient.defaultStation, name: "Моя волна")
        default:
            break
        }
        await syncWidgetImmediately()
    }

    func syncWidgetImmediately() async {
        widgetSyncTask?.cancel()
        let (snapshot, fingerprint) = buildWidgetSnapshotAndFingerprint()
        let trackId = player.currentTrack?.id
        let needsArtworkWrite = trackId != lastSyncedWidgetArtworkTrackId
        let coverURL = player.currentTrack?.coverURL

        var imgToSave: UIImage? = nil
        if needsArtworkWrite, let coverURL {
            imgToSave = await ImageCache.shared.image(for: coverURL)
        }
        let writeArtwork = needsArtworkWrite && (imgToSave != nil || coverURL == nil)
        await Task.detached(priority: .utility) {
            WidgetSharedStore.saveSnapshot(snapshot)
            if writeArtwork {
                WidgetSharedStore.saveArtworkImage(imgToSave)
            }
        }.value

        lastSyncedWidgetFingerprint = fingerprint
        if writeArtwork {
            lastSyncedWidgetArtworkTrackId = trackId
        }
        WidgetCenter.shared.reloadAllTimelines()
    }

    func consumePendingWidgetActionIfAny() async {
        if let pending = WidgetSharedStore.consumePendingAction(maxAgeSeconds: 15) {
            await handleWidgetCommand(pending)
        }
    }

    private func replayPendingDeepLinkIfAny() async {
        guard let pending = pendingDeepLinkURL else { return }
        pendingDeepLinkURL = nil
        await handleDeepLink(pending)
    }

    func handleDeepLink(_ url: URL) async {
        guard url.scheme?.lowercased() == "aether" else { return }
        // Queue deep link if app is still cold-bootstrapping auth
        if !isAuthenticated {
            if let token = KeychainStore.load(.yandexOAuthToken), !token.isEmpty {
                pendingDeepLinkURL = url
            }
            return
        }

        let host = (url.host ?? "").lowercased()
        switch host {
        case "playpause", "next", "prev", "like", "wave":
            await handleWidgetCommand(host)
        case "player":
            if player.currentTrack != nil {
                showSettings = false
                showFullPlayer = true
            }
        case "explore":
            showSettings = false
            showFullPlayer = false
            selectedTab = .explore
            resetTab(.explore)
        case "liked":
            showSettings = false
            showFullPlayer = false
            selectedTab = .library
            resetTab(.library)
        case "play":
            showSettings = false
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let trackId = comps.queryItems?.first(where: { $0.name == "id" })?.value,
               !trackId.isEmpty {
                if let idx = player.recentTracks.firstIndex(where: { $0.id == trackId || $0.baseId == trackId }) {
                    await player.play(tracks: player.recentTracks, startIndex: idx)
                    showFullPlayer = true
                } else if let idx = likedTracks.firstIndex(where: { $0.id == trackId || $0.baseId == trackId }) {
                    await player.play(tracks: likedTracks, startIndex: idx)
                    showFullPlayer = true
                } else if !trackId.hasPrefix("sc:") && !trackId.hasPrefix("yt:"),
                          let fetched = try? await api.track(trackId: trackId) {
                    await player.play(tracks: [fetched], startIndex: 0)
                    showFullPlayer = true
                } else {
                    showToast("Трек не найден в истории")
                }
            }
        default:
            break
        }
    }

    // MARK: - Cross-screen Navigation

    func navigateFromPlayer(to route: AppRoute) {
        showFullPlayer = false
        let targetTab = selectedTab
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
            self?.pendingRouteByTab[targetTab] = route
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
