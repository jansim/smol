import Foundation
import SmolCore
#if canImport(ImageIO)
import ImageIO
#endif

extension ImageSettings {
    public static let kind = MediaKind.image
    /// Each image uses one core; more at once would take a lot of memory.
    public static let concurrentFiles = max(1, min(4, ProcessInfo.processInfo.activeProcessorCount))

    /// Formats that can only be read (TIFF, BMP, WebP) are converted.
    public static let fileExtensions: Set<String> = [
        "jpg", "jpeg", "jpe", "png", "heic", "heif", "tif", "tiff", "bmp", "webp",
    ]
    public static let contentTypes = [
        "public.jpeg", "public.png", "public.heic", "public.heif", "public.tiff", "com.microsoft.bmp", "org.webmproject.webp",
    ]

    public static func inspect(_ url: URL, password: String?) throws -> MediaInfo {
        #if canImport(ImageIO)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { throw CompressionError.cannotOpen(.image) }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let size = orientation >= 5 ? (height, width) : (width, height)
        let format = Self.formatName(CGImageSourceGetType(source) as String? ?? "", url)
        var info = MediaInfo(summary: "\(size.0)×\(size.1) · \(format)", detail: "\(size.0)×\(size.1)")
        info.width = size.0
        info.height = size.1
        info.hasTransparency = properties[kCGImagePropertyHasAlpha] as? Bool ?? false
        return info
        #else
        return MediaInfo(summary: Self.formatName("", url))
        #endif
    }

    private static func formatName(_ type: String, _ url: URL) -> String {
        switch type {
        case "public.jpeg": "JPEG"
        case "public.png": "PNG"
        case "public.heic", "public.heif": "HEIC"
        case "public.tiff": "TIFF"
        case "com.microsoft.bmp": "BMP"
        case "org.webmproject.webp": "WebP"
        default: url.pathExtension.uppercased()
        }
    }

    // MARK: Compressing

    /// The format an image is written in. Transparency rules out JPEG.
    func outputFormat(for input: URL, hasTransparency: Bool) -> ImageFormat {
        let own = ImageFormat(fileExtension: input.pathExtension)
        guard recompress else { return own ?? .png }
        let wanted = format ?? own ?? .jpeg
        return wanted == .jpeg && hasTransparency && own != .jpeg ? .png : wanted
    }

    public func outputExtension(for input: URL, info: MediaInfo?) -> String {
        let format = outputFormat(for: input, hasTransparency: info?.hasTransparency ?? false)
        // ".jpeg" and ".JPG" are fine as they are.
        return ImageFormat(fileExtension: input.pathExtension) == format ? input.pathExtension : format.fileExtension
    }

    public func encode(_ job: EncodingJob) throws -> String? {
        guard var data = try? Data(contentsOf: job.input, options: .mappedIfSafe) else { throw CompressionError.cannotOpen(.image) }
        guard let format = ImageFormat(fileExtension: job.output.pathExtension) else {
            throw CompressionError.unsupported("Images can’t be written as \(job.output.pathExtension.uppercased()).")
        }
        // What a file really is counts, whatever its extension says.
        let own = ImageFormat(of: data)
        if own != format, format != .heic { data = try ImageConverter.convert(data, to: format) }
        let compressed = try format.codec.compress(data, settings: self, progress: job.progress)
        do {
            try compressed.write(to: job.output)
        } catch {
            throw CompressionError.writeFailed
        }
        return "\(own?.title ?? job.input.pathExtension.uppercased()) → \(format.title)"
    }
}
