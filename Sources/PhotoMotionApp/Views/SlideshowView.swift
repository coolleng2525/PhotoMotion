import SwiftUI

/// The animated canvas shared by the main window and the desktop-level
/// wallpaper windows: cross-fade transition + Ken Burns motion per photo.
struct SlideshowView: View {
    @ObservedObject var model: SlideshowModel
    /// Wallpaper windows hide all chrome (no title/counter overlay).
    var inWallpaper: Bool = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let item = model.current,
               let image = PhotoLoader.shared.image(for: item) {
                PhotoCanvasView(item: item, image: image, model: model)
                    .id(item.id)
                    .transition(.opacity)
            } else if inWallpaper {
                // No photo yet: calm gradient so the desktop isn't jarring.
                LinearGradient(
                    colors: [Color(red: 0.10, green: 0.14, blue: 0.30), Color(red: 0.35, green: 0.20, blue: 0.38)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                .ignoresSafeArea()
            }
        }
        .animation(.easeInOut(duration: 0.9), value: model.currentIndex)
        .overlay(alignment: .bottomLeading) {
            if !inWallpaper, let item = model.current, !model.photos.isEmpty {
                HStack(spacing: 8) {
                    Text(item.title)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    if let credit = item.credit, !credit.isEmpty {
                        Text(credit)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Text("\(model.currentIndex + 1) / \(model.photos.count)")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(14)
            }
        }
    }
}

private struct PhotoCanvasView: View {
    let item: PhotoItem
    let image: PlatformImage
    @ObservedObject var model: SlideshowModel
    @State private var progress: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let spec = model.motionSpec()
            let scale = spec.scale(at: progress)
            let offset = spec.offset(at: progress, size: geo.size)
            Image(platformImage: image)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: model.fillScreen ? .fill : .fit)
                .frame(width: geo.size.width, height: geo.size.height)
                .scaleEffect(scale)
                .offset(offset)
                .clipped()
        }
        .onAppear { restartMotion() }
        .onChange(of: model.isPlaying) { _, playing in
            if playing { restartMotion() }
        }
        .onChange(of: model.effect) { _, _ in restartMotion() }
    }

    private func restartMotion() {
        // Paused: settle halfway (a gentle still frame instead of an edge).
        guard model.isPlaying else {
            withAnimation(.easeInOut(duration: 0.4)) { progress = 0.5 }
            return
        }
        progress = 0
        let duration = max(model.intervalSeconds, 1)
        withAnimation(.easeInOut(duration: duration)) { progress = 1 }
    }
}
