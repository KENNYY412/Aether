import SwiftUI

struct StatsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject private var stats = ListeningStatsStore.shared
    @Binding var path: NavigationPath

    @State private var showResetConfirm = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                // Summary metrics
                HStack(spacing: 10) {
                    metricCard(
                        title: "Прослушано",
                        value: formattedDuration(stats.snapshot.totalSeconds),
                        icon: "clock.fill"
                    )
                    metricCard(
                        title: "Треков",
                        value: "\(stats.snapshot.totalPlays)",
                        icon: "music.note"
                    )
                    metricCard(
                        title: "Артистов",
                        value: "\(stats.playedArtistsCount)",
                        icon: "person.2.fill"
                    )
                }

                if stats.topTracks.isEmpty && stats.topArtists.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.system(size: 40))
                            .foregroundStyle(Theme.foregroundFaint)
                        Text("Статистика пока пуста")
                            .font(.headline)
                            .foregroundStyle(Theme.foreground)
                        Text("Слушай треки в Aether - здесь автоматически соберутся твои топы артистов, треков и время прослушивания.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.foregroundDim)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .padding(.horizontal, 16)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous))
                } else {
                    // Top Artists
                    let topArtists = Array(stats.topArtists.prefix(12))
                    if !topArtists.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeaderView(title: "Топ артистов")
                            let maxPlays = max(1, topArtists.first?.plays ?? 1)
                            VStack(spacing: 8) {
                                ForEach(Array(topArtists.enumerated()), id: \.element.id) { idx, artist in
                                    Button {
                                        if !artist.id.isEmpty {
                                            path.append(AppRoute.artist(artist.id, artist.name))
                                        } else {
                                            path.append(AppRoute.artist("ext_sc:\(artist.name.lowercased())", artist.name))
                                        }
                                    } label: {
                                        HStack(spacing: 12) {
                                            Text("\(idx + 1)")
                                                .font(.caption.bold().monospacedDigit())
                                                .foregroundStyle(idx < 3 ? settings.accentColor : Theme.foregroundFaint)
                                                .frame(width: 22)

                                            CachedAsyncImage(urlString: artist.coverURL, cornerRadius: 22, placeholderIcon: "person.fill")
                                                .frame(width: 44, height: 44)

                                            VStack(alignment: .leading, spacing: 5) {
                                                HStack {
                                                    Text(artist.name)
                                                        .font(.subheadline.weight(.semibold))
                                                        .foregroundStyle(Theme.foreground)
                                                        .lineLimit(1)
                                                    Spacer()
                                                    Text("\(artist.plays) · \(formattedDuration(artist.totalSeconds))")
                                                        .font(.caption.monospacedDigit())
                                                        .foregroundStyle(Theme.foregroundDim)
                                                }

                                                GeometryReader { geo in
                                                    let ratio = CGFloat(artist.plays) / CGFloat(maxPlays)
                                                    ZStack(alignment: .leading) {
                                                        Capsule().fill(Color.white.opacity(0.08))
                                                        Capsule()
                                                            .fill(settings.accentColor)
                                                            .frame(width: max(6, geo.size.width * ratio))
                                                    }
                                                }
                                                .frame(height: 4)
                                            }
                                        }
                                        .padding(10)
                                        .background(Theme.surface)
                                        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // Top Tracks
                    let topTracks = Array(stats.topTracks.prefix(20))
                    if !topTracks.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeaderView(title: "Топ треков")
                            let maxPlays = max(1, topTracks.first?.plays ?? 1)
                            VStack(spacing: 8) {
                                ForEach(Array(topTracks.enumerated()), id: \.element.id) { idx, item in
                                    Button {
                                        Task { await playTopTrack(at: idx, in: topTracks) }
                                    } label: {
                                        HStack(spacing: 12) {
                                            Text("\(idx + 1)")
                                                .font(.caption.bold().monospacedDigit())
                                                .foregroundStyle(idx < 3 ? settings.accentColor : Theme.foregroundFaint)
                                                .frame(width: 22)

                                            CachedAsyncImage(urlString: item.coverURL, cornerRadius: 8)
                                                .frame(width: 44, height: 44)

                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(item.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundStyle(Theme.foreground)
                                                    .lineLimit(1)
                                                Text(item.artistNames)
                                                    .font(.caption)
                                                    .foregroundStyle(Theme.foregroundDim)
                                                    .lineLimit(1)

                                                GeometryReader { geo in
                                                    let ratio = CGFloat(item.plays) / CGFloat(maxPlays)
                                                    ZStack(alignment: .leading) {
                                                        Capsule().fill(Color.white.opacity(0.08))
                                                        Capsule()
                                                            .fill(settings.accentColor.opacity(0.85))
                                                            .frame(width: max(6, geo.size.width * ratio))
                                                    }
                                                }
                                                .frame(height: 3.5)
                                            }

                                            Spacer(minLength: 6)

                                            VStack(alignment: .trailing, spacing: 2) {
                                                Text("\(item.plays)×")
                                                    .font(.subheadline.bold().monospacedDigit())
                                                    .foregroundStyle(Theme.foreground)
                                                Text(formattedDuration(item.totalSeconds))
                                                    .font(.caption2.monospacedDigit())
                                                    .foregroundStyle(Theme.foregroundFaint)
                                            }
                                        }
                                        .padding(10)
                                        .background(Theme.surface)
                                        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .aetherBackground()
        .navigationTitle("Статистика")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if stats.snapshot.totalPlays > 0 || stats.snapshot.totalSeconds >= 5 {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(role: .destructive) {
                        showResetConfirm = true
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(Theme.danger)
                    }
                }
            }
        }
        .alert("Сбросить статистику?", isPresented: $showResetConfirm) {
            Button("Отмена", role: .cancel) {}
            Button("Сбросить", role: .destructive) {
                stats.reset()
                appState.showToast("Статистика очищена")
            }
        } message: {
            Text("Вся локальная история прослушиваний и топы будут обнулены.")
        }
    }

    private func metricCard(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundStyle(settings.accentColor)
            Text(value)
                .font(.headline.bold().monospacedDigit())
                .foregroundStyle(Theme.foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(title)
                .font(.caption2)
                .foregroundStyle(Theme.foregroundDim)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous)
                .stroke(Theme.line, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
    }

    private func formattedDuration(_ seconds: Double) -> String {
        let totalMinutes = Int(seconds / 60)
        if totalMinutes >= 60 {
            let h = totalMinutes / 60
            let m = totalMinutes % 60
            return "\(h)ч \(m)м"
        }
        if totalMinutes >= 1 {
            return "\(totalMinutes) мин"
        }
        return "\(Int(seconds)) сек"
    }

    private func playTopTrack(at index: Int, in list: [TrackPlayStat]) async {
        guard index >= 0, index < list.count else { return }
        var resolved: [YMTrack] = []
        var missingYandexIDs: [String] = []
        var localMap: [String: YMTrack] = [:]

        for t in appState.likedTracks { localMap[t.baseId] = t; localMap[t.id] = t }
        for t in appState.downloadedTracks { localMap[t.baseId] = t; localMap[t.id] = t }

        for stat in list {
            if localMap[stat.id] == nil && !stat.id.hasPrefix("sc:") && !stat.id.hasPrefix("yt:") {
                missingYandexIDs.append(stat.id)
            }
        }
        if !missingYandexIDs.isEmpty, let fetched = try? await appState.api.tracks(ids: missingYandexIDs) {
            for t in fetched {
                localMap[t.baseId] = t
                localMap[t.id] = t
            }
        }

        var targetPlayIndex = 0
        let targetStatId = list[index].id
        for stat in list {
            let track: YMTrack?
            if let found = localMap[stat.id] {
                track = found
            } else if stat.id.hasPrefix("sc:") || stat.id.hasPrefix("yt:") {
                let prefix = stat.id.hasPrefix("yt:") ? "ext_yt:" : "ext_sc:"
                track = YMTrack(
                    id: stat.id,
                    title: stat.title,
                    artists: [YMArtist(id: "\(prefix)\(stat.artistNames.lowercased())", name: stat.artistNames, coverURL: nil)],
                    albumId: nil,
                    albumTitle: stat.id.hasPrefix("yt:") ? "YouTube" : "SoundCloud",
                    coverURL: stat.coverURL,
                    coverURLLarge: stat.coverURL,
                    durationMs: nil,
                    available: true
                )
            } else {
                track = nil
            }
            if let track {
                if stat.id == targetStatId {
                    targetPlayIndex = resolved.count
                }
                resolved.append(track)
            }
        }

        guard !resolved.isEmpty else {
            appState.showToast("Не удалось загрузить трек")
            return
        }
        await appState.player.play(tracks: resolved, startIndex: targetPlayIndex)
    }
}
