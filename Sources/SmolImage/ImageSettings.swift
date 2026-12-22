import Foundation
import SmolCore

/// The formats images can be written in. Each has a codec (see Sources/SmolImage/Formats).
public enum ImageFormat: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case jpeg, png, heic

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .jpeg: "JPEG"
        case .png: "PNG"
        case .heic: "HEIC"
        }
    }

    public var fileExtension: String {
        switch self {
        case .jpeg: "jpg"
        case .png: "png"
        case .heic: "heic"
        }
    }

    public init?(fileExtension: String) {
        switch fileExtension.lowercased() {
        case "jpg", "jpeg", "jpe": self = .jpeg
        case "png": self = .png
        case "heic", "heif": self = .heic
        default: return nil
        }
    }
}

/// Compresses images: JPEG and PNG with the engine in Sources/SmolImageEngine, others with macOS.
public struct ImageSettings: CompressionSettings {
    /// Allow changes to the pixels. When false, images are only stored more efficiently (lossless).
    public var recompress: Bool
    /// 0 (smallest) ... 1 (best).
    public var quality: Double
    /// Scale images down so that their longer side is at most this many pixels. `nil` keeps the size.
    public var maxSize: Int?
    /// Convert images to this format. `nil` keeps each image's own, where it can be written.
    public var format: ImageFormat?
    /// Camera details, location, comments and the like. The color profile and the orientation stay.
    public var removeMetadata: Bool

    public init(
        recompress: Bool = true, quality: Double = 0.75, maxSize: Int? = nil, format: ImageFormat? = nil, removeMetadata: Bool = false
    ) {
        self.recompress = recompress
        self.quality = quality
        self.maxSize = maxSize
        self.format = format
        self.removeMetadata = removeMetadata
    }

    /// Settings added later are missing from saved ones and take their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = ImageSettings()
        recompress = try c.decodeIfPresent(Bool.self, forKey: .recompress) ?? defaults.recompress
        quality = try c.decodeIfPresent(Double.self, forKey: .quality) ?? defaults.quality
        maxSize = try c.decodeIfPresent(Int.self, forKey: .maxSize)
        format = try c.decodeIfPresent(ImageFormat.self, forKey: .format)
        removeMetadata = try c.decodeIfPresent(Bool.self, forKey: .removeMetadata) ?? defaults.removeMetadata
    }

    public static func preset(_ level: CompressionLevel) -> ImageSettings {
        switch level {
        case .lossless: ImageSettings(recompress: false, quality: 1)
        case .low: ImageSettings(quality: 0.85)
        case .medium: ImageSettings(quality: 0.75, maxSize: 4096)
        case .high: ImageSettings(quality: 0.6, maxSize: 2560, removeMetadata: true)
        case .maximum: ImageSettings(quality: 0.4, maxSize: 1600, removeMetadata: true)
        }
    }

    /// E.g. "2560 px · Quality 60% · HEIC".
    public var summary: String {
        var parts: [String] = []
        if recompress {
            parts.append(maxSize.map { "\($0) px" } ?? "Original size")
            parts.append("Quality \(Int((quality * 100).rounded()))%")
            if let format { parts.append(format.title) }
        } else {
            parts.append("Lossless")
        }
        if removeMetadata { parts.append("No metadata") }
        return parts.joined(separator: " · ")
    }

    public var shortSummary: String {
        guard recompress else { return "Pixels unchanged" }
        let percent = "\(Int((quality * 100).rounded()))%"
        if let maxSize { return "\(maxSize) px · \(format.map { "\($0.title) " } ?? "")\(percent)" }
        return "\(format?.title ?? "Quality") \(percent)"
    }
}
