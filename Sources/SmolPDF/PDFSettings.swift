import Foundation
import SmolCore

/// Compresses PDFs with the engine in Sources/SmolPDFEngine.
public struct PDFSettings: CompressionSettings {
    /// Allow lossy image changes: JPEG re-encoding and downsampling. When false, images are only
    /// stored more efficiently, without changing a single pixel (lossless).
    public var compressImages: Bool
    /// JPEG quality, 0 (smallest) ... 1 (best).
    public var imageQuality: Double
    /// Downsample images above this resolution (in DPI). `nil` keeps the original resolution.
    public var maxResolution: Int?
    /// Store black-and-white scans as 1-bit images (sharper and much smaller than gray JPEGs).
    public var monochromeScans: Bool

    public var grayscale: Bool
    public var removeMetadata: Bool
    /// Private application data (such as Illustrator's editing data) and page thumbnails.
    public var removeEditingData: Bool
    public var removeAnnotations: Bool
    public var removeBookmarks: Bool
    public var removeAttachments: Bool
    public var removeJavaScript: Bool

    public init(
        compressImages: Bool = true,
        imageQuality: Double = 0.6,
        maxResolution: Int? = 150,
        monochromeScans: Bool = false,
        grayscale: Bool = false,
        removeMetadata: Bool = false,
        removeEditingData: Bool = false,
        removeAnnotations: Bool = false,
        removeBookmarks: Bool = false,
        removeAttachments: Bool = false,
        removeJavaScript: Bool = false
    ) {
        self.compressImages = compressImages
        self.imageQuality = imageQuality
        self.maxResolution = maxResolution
        self.monochromeScans = monochromeScans
        self.grayscale = grayscale
        self.removeMetadata = removeMetadata
        self.removeEditingData = removeEditingData
        self.removeAnnotations = removeAnnotations
        self.removeBookmarks = removeBookmarks
        self.removeAttachments = removeAttachments
        self.removeJavaScript = removeJavaScript
    }

    /// Settings added later are missing from saved ones and take their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = PDFSettings()
        compressImages = try c.decodeIfPresent(Bool.self, forKey: .compressImages) ?? defaults.compressImages
        imageQuality = try c.decodeIfPresent(Double.self, forKey: .imageQuality) ?? defaults.imageQuality
        maxResolution = try c.decodeIfPresent(Int.self, forKey: .maxResolution)
        monochromeScans = try c.decodeIfPresent(Bool.self, forKey: .monochromeScans) ?? defaults.monochromeScans
        grayscale = try c.decodeIfPresent(Bool.self, forKey: .grayscale) ?? defaults.grayscale
        removeMetadata = try c.decodeIfPresent(Bool.self, forKey: .removeMetadata) ?? defaults.removeMetadata
        removeEditingData = try c.decodeIfPresent(Bool.self, forKey: .removeEditingData) ?? defaults.removeEditingData
        removeAnnotations = try c.decodeIfPresent(Bool.self, forKey: .removeAnnotations) ?? defaults.removeAnnotations
        removeBookmarks = try c.decodeIfPresent(Bool.self, forKey: .removeBookmarks) ?? defaults.removeBookmarks
        removeAttachments = try c.decodeIfPresent(Bool.self, forKey: .removeAttachments) ?? defaults.removeAttachments
        removeJavaScript = try c.decodeIfPresent(Bool.self, forKey: .removeJavaScript) ?? defaults.removeJavaScript
    }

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
