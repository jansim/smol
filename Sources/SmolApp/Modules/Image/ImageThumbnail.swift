import AppKit
import ImageIO

extension Thumbnailer {
    static func image(_ url: URL, size: CGFloat) -> NSImage? {
        picture(url, maxSize: Int(size)).map { NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height)) }
    }

    /// The image as it's shown, i.e. turned as its orientation says, at most `maxSize` pixels wide and high.
    static func picture(_ url: URL, maxSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, CGImageSourceGetPrimaryImageIndex(source), [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSize,
        ] as CFDictionary)
    }
}
