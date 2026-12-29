import SwiftUI

struct LikedAlbumsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @Binding var path: NavigationPath

    var body: some View {
        ScrollView {
            if appState.isLoadingLibrary && appState.likedAlbums.isEmpty {
                ProgressView()
                    .tint(settings.accentColor)
                    .padding(.top, 56)
            } else if appState.likedAlbums.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "square.stack")
                        .font(.largeTitle)
                        .foregroundStyle(Theme.foregroundFaint)
                    Text("Нет любимых альбомов")
                        .font(.headline)
                        .foregroundStyle(Theme.foreground)
                    Text("Ставьте лайк на странице любого альбома, чтобы он появился здесь.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
                .padding(.horizontal, 24)
            } else {
                let cols = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
                LazyVGrid(columns: cols, spacing: 16) {
                    ForEach(appState.likedAlbums) { album in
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
                                if let artists = album.artistNames, !artists.isEmpty {
                                    Text(artists)
                                        .font(.caption)
                                        .foregroundStyle(Theme.foregroundDim)
                                        .lineLimit(1)
                                } else if let year = album.year, year > 0 {
                                    Text(String(year))
                                        .font(.caption)
                                        .foregroundStyle(Theme.foregroundDim)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Любимые альбомы")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await appState.refreshLibrary()
        }
    }
}

struct LikedArtistsView: View {
    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var settings: SettingsStore
    @Binding var path: NavigationPath

    var body: some View {
        ScrollView {
            if appState.isLoadingLibrary && appState.likedArtists.isEmpty {
                ProgressView()
                    .tint(settings.accentColor)
                    .padding(.top, 56)
            } else if appState.likedArtists.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "person.2")
                        .font(.largeTitle)
                        .foregroundStyle(Theme.foregroundFaint)
                    Text("Нет любимых артистов")
                        .font(.headline)
                        .foregroundStyle(Theme.foreground)
                    Text("Нажимайте сердечко на странице артиста, чтобы подписаться.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
                .padding(.horizontal, 24)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(appState.likedArtists) { artist in
                        Button {
                            path.append(AppRoute.artist(artist.id, artist.name))
                        } label: {
                            HStack(spacing: 12) {
                                CachedAsyncImage(urlString: artist.coverURL, cornerRadius: 26, placeholderIcon: "person.fill")
                                    .frame(width: 52, height: 52)
                                Text(artist.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Theme.foreground)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundStyle(Theme.foregroundFaint)
                            }
                            .padding(10)
                            .background(Theme.surface)
                            .overlay(
                                RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous)
                                    .stroke(Theme.line, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radiusMedium, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 28)
            }
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Любимые артисты")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await appState.refreshLibrary()
        }
    }
}
