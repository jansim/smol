import Foundation
import SmolCore

/// The codecs audio can be encoded with.
public enum AudioCodec: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    /// Better than MP3 at the same size; plays nearly everywhere.
    case aac
    /// Plays everywhere.
    case mp3
    /// The best at low bitrates, but not every player knows it.
    case opus
    /// Lossless; about half the size of uncompressed audio.
    case flac
    /// Lossless too, for Apple's Music app.
    case alac

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .aac: "AAC"
        case .mp3: "MP3"
        case .opus: "Opus"
        case .flac: "FLAC (lossless)"
        case .alac: "Apple Lossless"
        }
    }

    public var shortName: String {
        switch self {
        case .flac: "FLAC"
        case .alac: "ALAC"
        default: title
        }
    }

    public var isLossless: Bool { self == .flac || self == .alac }

    public var fileExtension: String {
        switch self {
        case .aac, .alac: "m4a"
        case .mp3: "mp3"
        case .opus: "opus"
        case .flac: "flac"
        }
    }
}

/// Compresses audio with ffmpeg.
public struct AudioSettings: CompressionSettings {
    /// With a lossless codec, only audio that is stored losslessly is encoded; the rest is copied as it is.
    public var codec: AudioCodec
    /// Per stereo pair, in kbit/s. Audio already compressed to this or less is kept as it is.
    public var bitrate: Int
    /// Mix all channels into one, e.g. for speech.
    public var mono: Bool
    public var removeMetadata: Bool
    public var removeCoverArt: Bool

    public init(
        codec: AudioCodec = .aac, bitrate: Int = 128, mono: Bool = false, removeMetadata: Bool = false, removeCoverArt: Bool = false
    ) {
        self.codec = codec
        self.bitrate = bitrate
        self.mono = mono
        self.removeMetadata = removeMetadata
        self.removeCoverArt = removeCoverArt
    }

    /// Settings added later are missing from saved ones and take their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AudioSettings()
        codec = try c.decodeIfPresent(AudioCodec.self, forKey: .codec) ?? defaults.codec
        bitrate = try c.decodeIfPresent(Int.self, forKey: .bitrate) ?? defaults.bitrate
        mono = try c.decodeIfPresent(Bool.self, forKey: .mono) ?? defaults.mono
        removeMetadata = try c.decodeIfPresent(Bool.self, forKey: .removeMetadata) ?? defaults.removeMetadata
        removeCoverArt = try c.decodeIfPresent(Bool.self, forKey: .removeCoverArt) ?? defaults.removeCoverArt
    }

    public static func preset(_ level: CompressionLevel) -> AudioSettings {
        switch level {
        case .lossless: AudioSettings(codec: .flac)
        case .low: AudioSettings(bitrate: 192)
        case .medium: AudioSettings(bitrate: 128)
        case .high: AudioSettings(bitrate: 96, removeCoverArt: true)
        case .maximum: AudioSettings(bitrate: 64, removeCoverArt: true)
        }
    }

    /// E.g. "AAC 128 kbit/s · Mono".
    public var summary: String {
        var parts = [codec.isLossless ? "Lossless (\(codec.shortName))" : "\(codec.shortName) \(bitrate) kbit/s"]
        if mono { parts.append("Mono") }
        if removeMetadata { parts.append("No metadata") }
        if removeCoverArt { parts.append("No cover art") }
        return parts.joined(separator: " · ")
    }

    public var shortSummary: String { codec.isLossless ? codec.shortName : "\(codec.shortName) · \(bitrate) kbit/s" }
}
