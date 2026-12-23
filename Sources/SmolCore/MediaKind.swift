import Foundation

/// The kinds of files smol compresses. Each has a module: a type of `CompressionSettings`.
public enum MediaKind: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    // In the order of the fish in the icon, which is also that of the app's switcher.
    case pdf, image, audio, video

    public var id: String { rawValue }

    /// For use within a sentence: "video", "PDF".
    public var noun: String {
        switch self {
        case .video: "video"
        case .audio: "audio file"
        case .image: "image"
        case .pdf: "PDF"
        }
    }

    public var pluralNoun: String { noun + "s" }

    /// "1 image", "12 images".
    public func count(_ number: Int) -> String { "\(number) \(number == 1 ? noun : pluralNoun)" }
}
