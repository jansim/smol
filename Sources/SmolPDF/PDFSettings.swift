import Foundation
import SmolCore

/// Compresses PDFs with the engine in Sources/SmolPDFEngine.
public struct PDFSettings: CompressionSettings {
    /// Allow lossy image changes: JPEG re-encoding and downsampling. When false, images are only
    /// stored more efficiently, without changing a single pixel (lossless).
    public var compressImages = true
    /// JPEG quality, 0 (smallest) ... 1 (best).
    public var imageQuality = 0.6
    /// Downsample images above this resolution (in DPI). `nil` keeps the original resolution.
    public var maxResolution: Int? = 150
    /// Store black-and-white scans as 1-bit images (sharper and much smaller than gray JPEGs).
    public var monochromeScans = false

    public var grayscale = false
    public var removeMetadata = false
    /// Private application data (such as Illustrator's editing data) and page thumbnails.
    public var removeEditingData = false
    public var removeAnnotations = false
    public var removeBookmarks = false
    public var removeAttachments = false
    public var removeJavaScript = false

    /// E.g. "150 dpi · JPEG 60%".
    public var summary: String {
        var parts: [String] = []
        if compressImages {
            parts.append(maxResolution.map { "\($0) dpi" } ?? "Original resolution")
            parts.append("JPEG \(Int((imageQuality * 100).rounded()))%")
        } else {
            parts.append("Lossless")
        }
        if grayscale { parts.append("Grayscale") }
        if removeMetadata { parts.append("No metadata") }
        return parts.joined(separator: " · ")
    }

    public var shortSummary: String {
        guard compressImages else { return "Pixels unchanged" }
        let quality = "JPEG \(Int((imageQuality * 100).rounded()))%"
        return maxResolution.map { "\($0) dpi · \(quality)" } ?? quality
    }

    public static func preset(_ level: CompressionLevel) -> PDFSettings {
        switch level {
        case .lossless:
            PDFSettings(compressImages: false, imageQuality: 1, maxResolution: nil)
        case .low:
            PDFSettings(imageQuality: 0.8, maxResolution: 300)
        case .medium:
            PDFSettings(imageQuality: 0.6, maxResolution: 150, removeEditingData: true)
        case .high:
            PDFSettings(
                imageQuality: 0.4, maxResolution: 110, monochromeScans: true, removeMetadata: true, removeEditingData: true
            )
        case .maximum:
            PDFSettings(
                imageQuality: 0.2, maxResolution: 72, monochromeScans: true, removeMetadata: true, removeEditingData: true
            )
        }
    }
}
