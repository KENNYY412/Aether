import SwiftUI

struct ArtistDetailView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var player: AudioPlayerService
    @EnvironmentObject private var settings: SettingsStore

    let artistId: String
    let initialName: String?
    @Binding var path: NavigationPath

    @State private var detail: YMArtistDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showPhotoViewer = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if isLoading {
                    ProgressView()
                        .tint(settings.accentColor)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                } else if let errorMessage {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(Theme.danger)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 40)
                } else if let detail {
                    VStack(spacing: 12) {
                        ZStack(alignment: .bottomTrailing) {
                            CachedAsyncImage(urlString: detail.coverURL, cornerRadius: 80, placeholderIcon: "person.fill")
                                .frame(width: 156, height: 156)
                                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)

                            if detail.coverImages.count > 1 {
                                Text("\(detail.coverImages.count) фото")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(Color.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.black.opacity(0.7))
                                    .overlay(Capsule().stroke(Color.white.opacity(0.2), lineWidth: 0.7))
                                    .clipShape(Capsule())
                                    .offset(x: -4, y: -4)
                            }
                        }
                        .contentShape(Circle())
                        .onTapGesture {
                            if !detail.coverImages.isEmpty || detail.coverURL != nil {
                                showPhotoViewer = true
                            }
                        }

                        Text(detail.name)
                            .font(.title2.bold())
                            .foregroundStyle(Theme.foreground)
                            .multilineTextAlignment(.center)

                        if let statsLine = statsString(for: detail) {
                            Text(statsLine)
                                .font(.caption)
                                .foregroundStyle(Theme.foregroundDim)
                        }

                        if !detail.genres.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(detail.genres.prefix(5), id: \.self) { genre in
                                        Text(genre)
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(Theme.foregroundDim)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 4)
                                            .background(Theme.surface2)
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                        }

                        HStack(spacing: 10) {
                            Button {
                                Task { await player.play(tracks: detail.popularTracks, startIndex: 0) }
                            } label: {
                                Label("Популярное", systemImage: "play.fill")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(settings.accentForegroundColor)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(settings.accentColor)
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
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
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
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(liked ? settings.accentColor : Theme.foreground)
                                    .frame(width: 46, height: 44)
                                    .background(Theme.surface2)
                                    .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }

                        if !detail.links.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(detail.links) { link in
                                        if let url = URL(string: link.href) {
                                            Link(destination: url) {
                                                HStack(spacing: 5) {
                                                    Image(systemName: iconForArtistLink(link))
                                                        .font(.caption2)
                                                    Text(labelForArtistLink(link))
                                                        .font(.caption.weight(.medium))
                                                }
                                                .foregroundStyle(Theme.foreground)
                                                .padding(.horizontal, 11)
                                                .padding(.vertical, 6)
                                                .background(Theme.surface)
                                                .overlay(Capsule().stroke(Theme.line, lineWidth: 0.9))
                                                .clipShape(Capsule())
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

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
                                    let countSuffix = (detail.tracksCount ?? 0) > 0 ? " (\(detail.tracksCount!))" : ""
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

                    if !detail.albums.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeaderView(title: "Альбомы")
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 14) {
                                ForEach(detail.albums.prefix(20)) { album in
                                    Button {
                                        path.append(AppRoute.album(album.id, album.title))
                                    } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            CachedAsyncImage(urlString: album.coverURL, cornerRadius: 10)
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
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(detail?.name ?? initialName ?? "Артист")
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $showPhotoViewer) {
            let photos: [String] = {
                if let imgs = detail?.coverImages, !imgs.isEmpty { return imgs }
                if let single = detail?.coverURL { return [single] }
                return []
            }()
            FullScreenImageViewer(imageURLs: photos, title: detail?.name)
        }
        .task {
            await load()
        }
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

    private func statsString(for artist: YMArtistDetail) -> String? {
        var parts: [String] = []
        if let listeners = artist.listeners, listeners > 0 {
            parts.append("\(YMTimeFormat.compactCount(listeners)) слушателей в месяц")
        }
        if let likes = artist.likes, likes > 0 {
            parts.append("\(YMTimeFormat.compactCount(likes)) лайков")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " - ")
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            detail = try await appState.api.artist(artistId: artistId)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
