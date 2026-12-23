import AppKit
import AVFoundation
import SmolModules

extension Thumbnailer {
    /// A frame from near the start; from ffmpeg for files macOS can't play.
    static func video(_ url: URL, duration: Double?, size: CGFloat) async -> NSImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: size, height: size)
        let time = CMTime(seconds: min(3, (duration ?? 0) * 0.1), preferredTimescale: 600)
        if let image = try? await generator.image(at: time).image {
            return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        }
        return FFmpeg.locate()?.frame(of: url, duration: duration, maxSize: Int(size)).flatMap(NSImage.init(data:))
    }
}
