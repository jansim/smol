import AppKit
import SwiftUI

/// The original and the compressed image, zoomed in on the same spot.
struct ImageComparison: View {
    let item: MediaItem
    let windowSize: CGSize
    @State private var images: ImagePair?

    var body: some View {
        PictureComparison(item: item, windowSize: windowSize, source: images) { EmptyView() }
            .modifier(ComparisonKeys())
            .task {
                guard images == nil, let result = item.result else { return }
                images = await ImagePair.load(result.originalURL, result.outputURL)
            }
    }
}

@MainActor
private final class ImagePair: PictureSource {
    let original = CALayer(), compressed = CALayer()
    /// Dark and light parts of transparent images both stand out from it.
    let backdrop = NSColor(white: 0.62, alpha: 1)
    private let picture: CGImage?

    /// The largest layer contents every Mac's graphics can show.
    nonisolated private static let maxSize = 8192

    private init(_ original: CGImage?, _ compressed: CGImage?) {
        picture = original
        for (layer, image) in [(self.original, original), (self.compressed, compressed)] {
            layer.contents = image
            layer.contentsGravity = .resize
            layer.minificationFilter = .trilinear
        }
    }

    static func load(_ original: URL, _ compressed: URL) async -> ImagePair {
        async let first = read(original)
        async let second = read(compressed)
        return await ImagePair(first, second)
    }

    nonisolated private static func read(_ url: URL) async -> CGImage? { Thumbnailer.picture(url, maxSize: maxSize) }

    func newPicture() -> Any? { picture }
}
