import SwiftUI
import UIKit

struct FullScreenImageViewer: View {
    let imageURLs: [String]
    var title: String? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var selectedIndex: Int = 0
    @State private var dragOffsetY: CGFloat = 0
    @State private var isZoomed: Bool = false

    var body: some View {
        ZStack {
            Color.black
                .opacity(max(0.35, 1.0 - Double(abs(dragOffsetY)) / 420.0))
                .ignoresSafeArea()

            if imageURLs.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "photo")
                        .font(.largeTitle)
                        .foregroundStyle(Theme.foregroundFaint)
                    Text("Изображение недоступно")
                        .font(.subheadline)
                        .foregroundStyle(Theme.foregroundDim)
                }
            } else {
                TabView(selection: $selectedIndex) {
                    ForEach(Array(imageURLs.enumerated()), id: \.offset) { idx, urlStr in
                        ZoomableCoverPage(urlString: urlStr, isZoomed: $isZoomed)
                            .tag(idx)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: imageURLs.count > 1 ? .automatic : .never))
                .onChange(of: selectedIndex) { _ in
                    isZoomed = false
                }
                .offset(y: dragOffsetY)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 20)
                        .onChanged { value in
                            guard !isZoomed else { return }
                            let dx = abs(value.translation.width)
                            let dy = abs(value.translation.height)
                            if dy > dx * 1.4 {
                                dragOffsetY = value.translation.height
                            }
                        }
                        .onEnded { value in
                            guard !isZoomed else {
                                dragOffsetY = 0
                                return
                            }
                            let dx = abs(value.translation.width)
                            let dy = abs(value.translation.height)
                            if dy > dx * 1.2 && (dy > 100 || abs(value.predictedEndTranslation.height) > 220) {
                                dismiss()
                            } else if dragOffsetY != 0 {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                                    dragOffsetY = 0
                                }
                            }
                        }
                )
            }

            // Top overlay bar
            VStack {
                HStack {
                    if let title, !title.isEmpty {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.white)
                            .lineLimit(1)
                    }
                    Spacer()
                    if imageURLs.count > 1 {
                        Text("\(selectedIndex + 1) / \(imageURLs.count)")
                            .font(.caption.monospacedDigit().weight(.semibold))
                            .foregroundStyle(Color.white.opacity(0.85))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Capsule())
                    }
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Color.white)
                            .frame(width: 34, height: 34)
                            .background(Color.white.opacity(0.16))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)

                Spacer()
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct ZoomableCoverPage: View {
    let urlString: String
    @Binding var isZoomed: Bool

    @State private var image: UIImage?
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var panOffset: CGSize = .zero
    @State private var lastPanOffset: CGSize = .zero

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .scaleEffect(scale)
                    .offset(panOffset)
                    .gesture(
                        MagnificationGesture()
                            .onChanged { val in
                                scale = max(1.0, min(4.0, lastScale * val))
                                isZoomed = scale > 1.05
                            }
                            .onEnded { _ in
                                lastScale = scale
                                if scale < 1.05 {
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                                        scale = 1.0
                                        lastScale = 1.0
                                        panOffset = .zero
                                        lastPanOffset = .zero
                                        isZoomed = false
                                    }
                                }
                            }
                    )
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 8)
                            .onChanged { val in
                                guard scale > 1.05 else { return }
                                panOffset = CGSize(
                                    width: lastPanOffset.width + val.translation.width,
                                    height: lastPanOffset.height + val.translation.height
                                )
                            }
                            .onEnded { _ in
                                guard scale > 1.05 else { return }
                                lastPanOffset = panOffset
                            }
                    )
                    .onTapGesture(count: 2) {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                            if scale > 1.1 {
                                scale = 1.0
                                lastScale = 1.0
                                panOffset = .zero
                                lastPanOffset = .zero
                                isZoomed = false
                            } else {
                                scale = 2.2
                                lastScale = 2.2
                                isZoomed = true
                            }
                        }
                    }
                    .padding(12)
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: urlString) {
            if let mem = ImageCache.shared.memoryImage(for: urlString) {
                image = mem
                return
            }
            image = await ImageCache.shared.image(for: urlString)
        }
    }
}
