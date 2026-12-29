import SwiftUI
import UIKit

struct CachedAsyncImage: View {
    let urlString: String?
    var cornerRadius: CGFloat = 8
    var placeholderIcon: String = "music.note"

    @State private var loadedImage: UIImage?
    @State private var loadedURL: String?

    var body: some View {
        Theme.surface2
            .overlay {
                if let loadedImage {
                    Image(uiImage: loadedImage)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: placeholderIcon)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.foregroundFaint)
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: urlString) {
            guard urlString != loadedURL else { return }
            loadedImage = nil
            loadedURL = urlString
            guard let urlString, !urlString.isEmpty else { return }
            let img = await ImageCache.shared.image(for: urlString)
            if !Task.isCancelled && loadedURL == urlString {
                loadedImage = img
            }
        }
    }
}
