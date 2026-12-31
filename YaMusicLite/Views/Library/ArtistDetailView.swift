import SwiftUI

struct ArtistDetailView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.openURL) private var openURL

    let artistId: String
    let initialName: String?
    @Binding var path: NavigationPath

    @State private var detail: YMArtistDetail?
    @State private var externalTracks: [YMTrack] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showPhotoViewer = false
    @State private var showAboutSheet = false

    private var isExternalArtist: Bool {
        let trimmed = artistId.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || !trimmed.allSatisfy(\.isNumber)
    }

    private var resolvedArtistName: String {
        let raw = (initialName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty { return raw }
        if artistId.hasPrefix("ext_sc:") { return String(artistId.dropFirst(7)) }
        if artistId.hasPrefix("ext_yt:") { return String(artistId.dropFirst(7)) }
        return "Исполнитель"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if isLoading {
                    ProgressView()
                        .tint(settings.accentColor)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else if isExternalArtist {
                    externalArtistContent
                } else if let errorMessage {
                    VStack(spacing: 12) {
                        Text(errorMessage)
                            .font(.subheadline)
                            .foregroundStyle(Theme.danger)
                            .multilineTextAlignment(.center)
                        Button("Повторить") {
                            Task { await load() }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(settings.accentColor)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                } else if let detail {
                    // Mashiro-inspired Rich Artist Header Card
                    artistHeader(detail)

                    // Popular Tracks + "Показать все"
                    if !detail.popularTracks.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeaderView(
                                title: "Популярные треки",
                                actionTitle: "Показать все",
                                action: {
                                    path.append(AppRoute.artistTracks(detail.id, detail.name))
                                }
                            )
                            LazyVStack(spacing: 2) {
                                ForEach(Array(detail.popularTracks.prefix(10).enumerated()), id: \.offset) { idx, track in
                                    TrackRowView(
                                        track: track,
                                        onTap: {
                                            Task { await player.play(tracks: detail.popularTracks, startIndex: idx) }
                                        },
                                        onOpenArtist: { artist in
                                            if artist.id != detail.id {
                                                path.append(AppRoute.artist(artist.id, artist.name))
                                            }
                                        },
                                        onOpenAlbum: { albumId, title in
                                            path.append(AppRoute.album(albumId, title))
                                        }
                                    )
                                }
                            }

                            Button {
                                path.append(AppRoute.artistTracks(detail.id, detail.name))
                            } label: {
                                HStack(spacing: 6) {
                                    let countSuffix = (detail.tracksCount ?? 0) > 0
                                        ? " (\(YMTimeFormat.spacedNumber(detail.tracksCount!)))"
                                        : ""
                                    Text("Показать все треки\(countSuffix)")
                                        .font(.subheadline.weight(.semibold))
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                }
                                .foregroundStyle(settings.accentColor)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Theme.surface)
                                .overlay(
                                    RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous)
                                        .stroke(Theme.line, lineWidth: 1)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: Theme.radiusSmall, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 4)
                        }
                    }

                    // Albums & Releases Grid
                    if !detail.albums.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            let albTitle = (detail.albumsCount ?? 0) > 0
                                ? "Альбомы и релизы (\(YMTimeFormat.spacedNumber(detail.albumsCount!)))"
                                : "Альбомы и релизы"
                            SectionHeaderView(title: albTitle)
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                                ForEach(detail.albums.prefix(24)) { album in
                                    Button {
                                        path.append(AppRoute.album(album.id, album.title))
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            CachedAsyncImage(urlString: album.coverURL, cornerRadius: 12)
                                                .aspectRatio(1, contentMode: .fit)
                                            Text(album.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(Theme.foreground)
                                                .lineLimit(1)
                                            if let year = album.year, year > 0 {
                                                Text(String(year))
                                                    .font(.caption)
                                                    .foregroundStyle(Theme.foregroundDim)
                                            }
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // Similar Artists Shelf
                    if !detail.similarArtists.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeaderView(title: "Похожие артисты")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(detail.similarArtists) { sim in
                                        Button {
                                            path.append(AppRoute.artist(sim.id, sim.name))
                                        } label: {
                                            VStack(spacing: 7) {
                                                CachedAsyncImage(urlString: sim.coverURL, cornerRadius: 42, placeholderIcon: "person.fill")
                                                    .frame(width: 84, height: 84)
                                                Text(sim.name)
                                                    .font(.caption.weight(.medium))
                                                    .foregroundStyle(Theme.foreground)
                                                    .lineLimit(1)
                                                    .frame(width: 88)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 28)
        }
        .refreshable {
            await load()
        }
        .aetherBackground()
        .navigationTitle(detail?.name ?? initialName ?? "Артист")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let detail {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Menu {
                        if !detail.popularTracks.isEmpty {
                            Button {
                                player.addToQueue(tracks: detail.popularTracks)
                                appState.showToast("Популярные треки добавлены в очередь")
                            } label: {
                                Label("Популярное в очередь", systemImage: "text.append")
                            }
                        }

                        Button {
                            path.append(AppRoute.artistTracks(detail.id, detail.name))
                        } label: {
                            Label("Все треки артиста", systemImage: "music.note.list")
                        }

                        if !detail.coverImages.isEmpty || detail.coverURL != nil {
                            Button {
                                showPhotoViewer = true
                            } label: {
                                Label(
                                    detail.coverImages.count > 1
                                        ? "Все фото артиста (\(detail.coverImages.count))"
                                        : "Открыть фото",
                                    systemImage: "photo.on.rectangle"
                                )
                            }
                        }

                        Button {
                            showAboutSheet = true
                        } label: {
                            Label("Подробнее об артисте", systemImage: "info.circle")
                        }

                        if let shareURL = URL(string: "https://music.yandex.ru/artist/\(detail.id)") {
                            ShareLink(item: shareURL) {
                                Label("Поделиться", systemImage: "square.and.arrow.up")
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(settings.accentColor)
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showPhotoViewer) {
            let photos: [String] = {
                if let imgs = detail?.coverImages, !imgs.isEmpty { return imgs }
                if let single = detail?.coverURL { return [single] }
                return []
            }()
            FullScreenImageViewer(imageURLs: photos, title: detail?.name)
        }
        .sheet(isPresented: $showAboutSheet) {
            if let detail {
                ArtistAboutSheet(detail: detail)
                    .environmentObject(settings)
            }
        }
        .task {
            await load()
        }
    }

    // MARK: - Rich Mashiro-Style Artist Header

    private func artistHeader(_ detail: YMArtistDetail) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                // Rounded-square artist photo with "N фото" badge (like mashiro)
                ZStack(alignment: .bottomTrailing) {
                    CachedAsyncImage(urlString: detail.coverURL, cornerRadius: 18, placeholderIcon: "person.fill")
                        .frame(width: 118, height: 118)
                        .shadow(color: .black.opacity(0.45), radius: 12, y: 5)

                    if detail.coverImages.count > 1 {
                        Text("\(detail.coverImages.count) фото")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.black.opacity(0.72))
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .padding(6)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .onTapGesture {
                    if !detail.coverImages.isEmpty || detail.coverURL != nil {
                        showPhotoViewer = true
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    // Eyebrow: Артист · rusrap / rap / reggaeton
                    Text(eyebrowLine(for: detail))
                        .font(.caption)
                        .foregroundStyle(Theme.foregroundDim)
                        .lineLimit(2)

                    Text(detail.name)
                        .font(.title2.bold())
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(2)

                    // Exact spaced metrics: listeners, likes, tracks, albums
                    let metrics = fullMetricsString(for: detail)
                    if !metrics.isEmpty {
                        Text(metrics)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Theme.foreground.opacity(0.82))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            // Primary action row: Слушать, Перемешать, Волна, Лайк
            HStack(spacing: 8) {
                Button {
                    Task { await player.play(tracks: detail.popularTracks, startIndex: 0) }
                } label: {
                    Label("Слушать", systemImage: "play.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(settings.accentForegroundColor)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(settings.accentColor)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(detail.popularTracks.isEmpty)

                Button {
                    Task { await player.playShuffled(tracks: detail.popularTracks) }
                } label: {
                    Image(systemName: "shuffle")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.foreground)
                        .frame(width: 44, height: 42)
                        .background(Theme.surface2)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(detail.popularTracks.isEmpty)

                Button {
                    Task {
                        await player.startWave(
                            station: "artist:\(detail.id)",
                            name: "Волна: \(detail.name)"
                        )
                    }
                } label: {
                    Label("Волна", systemImage: "waveform")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.foreground)
                        .padding(.horizontal, 14)
                        .frame(height: 42)
                        .background(Theme.surface2)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                }
                .buttonStyle(.plain)

                let liked = appState.isArtistLiked(detail.id)
                Button {
                    let artistModel = YMArtist(id: detail.id, name: detail.name, coverURL: detail.coverURL)
                    Task { await appState.toggleArtistLike(artistModel) }
                } label: {
                    Image(systemName: liked ? "heart.fill" : "heart")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(liked ? settings.accentColor : Theme.foreground)
                        .frame(width: 44, height: 42)
                        .background(Theme.surface2)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            // Secondary mashiro chips: "Ссылки и соцсети (N)" + "Подробнее"
            HStack(spacing: 8) {
                if !detail.links.isEmpty {
                    Menu {
                        ForEach(detail.links) { link in
                            if let url = URL(string: link.href) {
                                Button {
                                    openURL(url)
                                } label: {
                                    Label(labelForArtistLink(link), systemImage: iconForArtistLink(link))
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text("Ссылки и соцсети")
                                .font(.caption.weight(.semibold))
                            Text("\(detail.links.count)")
                                .font(.caption2.bold().monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.white.opacity(0.1))
                                .clipShape(Capsule())
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(Theme.foreground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(Theme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Theme.line, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }

                Button {
                    showAboutSheet = true
                } label: {
                    Text("Подробнее")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Theme.foreground)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Theme.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(Theme.line, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                Spacer()
            }

            // Release labels footer line (exactly like mashiro's "Лейблы релизов: ...")
            if !detail.labels.isEmpty {
                Text("Лейблы релизов: \(detail.labels.prefix(5).joined(separator: ", "))")
                    .font(.caption)
                    .foregroundStyle(Theme.foregroundDim)
                    .lineLimit(2)
            }
        }
        .padding(.top, 8)
    }

    private func eyebrowLine(for artist: YMArtistDetail) -> String {
        if artist.genres.isEmpty { return "Артист" }
        return "Артист · \(artist.genres.prefix(4).joined(separator: " / "))"
    }

    private func fullMetricsString(for artist: YMArtistDetail) -> String {
        var parts: [String] = []
        if let listeners = artist.listeners, listeners > 0 {
            parts.append("\(YMTimeFormat.plural(listeners, "слушатель", "слушателя", "слушателей")) в месяц")
        }
        if let likes = artist.likes, likes > 0 {
            parts.append(YMTimeFormat.plural(likes, "лайк", "лайка", "лайков"))
        }
        if let tracks = artist.tracksCount, tracks > 0 {
            parts.append(YMTimeFormat.plural(tracks, "трек", "трека", "треков"))
        }
        if let albums = artist.albumsCount, albums > 0 {
            parts.append(YMTimeFormat.plural(albums, "альбом", "альбома", "альбомов"))
        }
        return parts.joined(separator: " · ")
    }

    private func iconForArtistLink(_ link: YMArtistLink) -> String {
        let lower = (link.socialNetwork ?? link.href).lowercased()
        if lower.contains("youtube") || lower.contains("youtu.be") { return "play.rectangle.fill" }
        if lower.contains("telegram") || lower.contains("t.me") { return "paperplane.fill" }
        if lower.contains("vk") { return "bubble.left.and.bubble.right.fill" }
        if lower.contains("wiki") { return "book.fill" }
        return "link"
    }

    private func labelForArtistLink(_ link: YMArtistLink) -> String {
        let lower = (link.socialNetwork ?? link.title).lowercased()
        if lower.contains("vk") { return "VK" }
        if lower.contains("telegram") { return "Telegram" }
        if lower.contains("youtube") { return "YouTube" }
        if lower.contains("tiktok") { return "TikTok" }
        if lower.contains("twitter") || lower == "x" { return "X" }
        if lower.contains("wikipedia") { return "Википедия" }
        return link.title
    }

    @ViewBuilder
    private var externalArtistContent: some View {
        let artistName = resolvedArtistName
        let avatarURL = externalTracks.first(where: { $0.coverURLLarge != nil || $0.coverURL != nil })?.coverURLLarge
            ?? externalTracks.first?.coverURL
        let scURL = URL(string: "https://soundcloud.com/search/people?q=\(YMURLHelper.encodeQueryComponent(artistName))")

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                CachedAsyncImage(urlString: avatarURL, cornerRadius: 18, placeholderIcon: "music.mic")
                    .frame(width: 96, height: 96)

                VStack(alignment: .leading, spacing: 6) {
                    Text(artistId.hasPrefix("ext_yt:") ? "Внешний артист · YouTube" : "Внешний артист · SoundCloud / YT")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(settings.accentColor)
                        .lineLimit(1)

                    Text(artistName)
                        .font(.title2.bold())
                        .foregroundStyle(Theme.foreground)
                        .lineLimit(2)

                    Text(externalTracks.isEmpty
                         ? "Профиль вне каталога Яндекса"
                         : "Найдено \(externalTracks.count) \(YMTimeFormat.plural(externalTracks.count, one: "трек", few: "трека", many: "треков"))")
                        .font(.caption)
                        .foregroundStyle(Theme.foregroundDim)
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 10) {
                if !externalTracks.isEmpty {
                    Button {
                        Task { await player.play(tracks: externalTracks, startIndex: 0) }
                    } label: {
                        Label("Слушать", systemImage: "play.fill")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(settings.accentForegroundColor)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(settings.accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Button {
                        Task { await player.playShuffled(tracks: externalTracks) }
                    } label: {
                        Image(systemName: "shuffle")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.foreground)
                            .frame(width: 44, height: 42)
                            .background(Theme.surface2)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                if let scURL {
                    Button {
                        openURL(scURL)
                    } label: {
                        Label("SoundCloud", systemImage: "arrow.up.right.square")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.foreground)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(Theme.surface2)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(Theme.surface)
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous)
                .stroke(Theme.line, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous))

        if externalTracks.isEmpty {
            VStack(spacing: 12) {
                Image(systemName: "person.crop.circle.badge.questionmark")
                    .font(.system(size: 38))
                    .foregroundStyle(Theme.foregroundFaint)
                Text("Треки артиста не загрузились")
                    .font(.headline)
                    .foregroundStyle(Theme.foreground)
                Text("Карточка недоступна в основном каталоге. Можно открыть поиск по артисту в SoundCloud или попробовать снова.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.foregroundDim)
                    .multilineTextAlignment(.center)
                Button {
                    Task { await load() }
                } label: {
                    Text("Попробовать снова")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(settings.accentForegroundColor)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(settings.accentColor)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
            .padding(.horizontal, 16)
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusLarge, style: .continuous))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                SectionHeaderView(title: "Треки на SoundCloud и YouTube")
                LazyVStack(spacing: 2) {
                    ForEach(Array(externalTracks.enumerated()), id: \.element.id) { idx, track in
                        TrackRowView(
                            track: track,
                            onTap: {
                                Task { await player.play(tracks: externalTracks, startIndex: idx) }
                            }
                        )
                    }
                }
            }
        }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        if isExternalArtist {
            let query = resolvedArtistName
            if !query.isEmpty && query != "Исполнитель" {
                let fetched = await ExternalAudioService.shared.searchArtistTracks(artistName: query)
                // Also include any liked external tracks by this exact artist so saved songs always appear
                let likedByArtist = appState.likedExternalTracks.filter {
                    ExternalAudioService.matchesExternalArtist(track: $0, targetArtist: query)
                }
                externalTracks = ExternalAudioService.dedupeArtistTracks(likedByArtist + fetched)
            } else {
                externalTracks = []
            }
            isLoading = false
            return
        }
        do {
            detail = try await appState.api.artist(artistId: artistId)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

// MARK: - Artist "Подробнее" Sheet

private struct ArtistAboutSheet: View {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    let detail: YMArtistDetail

    var body: some View {
        NavigationStack {
            List {
                Section("Статистика") {
                    if let listeners = detail.listeners, listeners > 0 {
                        statRow("Слушателей в месяц", value: YMTimeFormat.spacedNumber(listeners))
                    }
                    if let delta = detail.listenersDelta, delta != 0 {
                        let sign = delta > 0 ? "+" : ""
                        statRow(
                            "Изменение за месяц",
                            value: "\(sign)\(YMTimeFormat.spacedNumber(delta))",
                            valueColor: delta > 0 ? Theme.success : Theme.danger
                        )
                    }
                    if let likes = detail.likes, likes > 0 {
                        statRow("Лайков", value: YMTimeFormat.spacedNumber(likes))
                    }
                    if let tracks = detail.tracksCount, tracks > 0 {
                        statRow("Треков", value: YMTimeFormat.spacedNumber(tracks))
                    }
                    if let albums = detail.albumsCount, albums > 0 {
                        statRow("Альбомов и релизов", value: YMTimeFormat.spacedNumber(albums))
                    }
                }

                if !detail.genres.isEmpty {
                    Section("Жанры") {
                        Text(detail.genres.joined(separator: " / "))
                            .font(.subheadline)
                            .foregroundStyle(Theme.foreground)
                            .listRowBackground(Theme.surface)
                    }
                }

                if !detail.labels.isEmpty {
                    Section("Лейблы релизов") {
                        Text(detail.labels.joined(separator: ", "))
                            .font(.subheadline)
                            .foregroundStyle(Theme.foreground)
                            .listRowBackground(Theme.surface)
                    }
                }

                if let desc = detail.description, !desc.isEmpty {
                    Section("Описание") {
                        Text(desc)
                            .font(.subheadline)
                            .foregroundStyle(Theme.foreground)
                            .listRowBackground(Theme.surface)
                    }
                }

                if !detail.links.isEmpty {
                    Section("Ссылки и соцсети") {
                        ForEach(detail.links) { link in
                            if let url = URL(string: link.href) {
                                Link(destination: url) {
                                    HStack {
                                        Text(link.title)
                                            .foregroundStyle(Theme.foreground)
                                        Spacer()
                                        Image(systemName: "arrow.up.right")
                                            .font(.caption)
                                            .foregroundStyle(settings.accentColor)
                                    }
                                }
                                .listRowBackground(Theme.surface)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle(detail.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .tint(settings.accentColor)
    }

    private func statRow(_ label: String, value: String, valueColor: Color = Theme.foreground) -> some View {
        HStack {
            Text(label)
                .foregroundStyle(Theme.foregroundDim)
            Spacer()
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(valueColor)
        }
        .listRowBackground(Theme.surface)
    }
}
