import SwiftUI
import UIKit

struct CachedAsyncImage: View {
    let urlString: String?
    var cornerRadius: CGFloat = 8
    var placeholderIcon: String = "music.note"

    @State private var loadedImage: UIImage?
    @State private var loadedURL: String?

    private var displayImage: UIImage? {
        if loadedURL == urlString, let loadedImage {
            return loadedImage
        }
        return ImageCache.shared.memoryImage(for: urlString)
    }

    var body: some View {
        Theme.surface2
            .overlay {
                if let img = displayImage {
                    Image(uiImage: img)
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
                guard let urlString, !urlString.isEmpty else {
                    loadedImage = nil
                    loadedURL = nil
                    return
                }
                if let mem = ImageCache.shared.memoryImage(for: urlString) {
                    loadedImage = mem
                    loadedURL = urlString
                    return
                }
                loadedImage = nil
                loadedURL = urlString
                let img = await ImageCache.shared.image(for: urlString)
                if !Task.isCancelled && loadedURL == urlString {
                    loadedImage = img
                }
            }
    }
}
