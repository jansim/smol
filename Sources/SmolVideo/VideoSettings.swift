import Foundation
import SmolCore

/// The codecs videos can be encoded with.
public enum VideoCodec: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    /// Plays everywhere; encodes fast.
    case h264
    /// About half the size of H.264 at the same quality; plays on every Mac and iPhone since 2017.
    case hevc

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .h264: "H.264"
        case .hevc: "HEVC (H.265)"
        }
    }

    public var shortName: String {
        switch self {
        case .h264: "H.264"
        case .hevc: "HEVC"
        }
    }
}

/// Compresses videos with ffmpeg.
public struct VideoSettings: CompressionSettings {
    /// Encode the video again. When false, the streams are copied as they are (lossless): the file only
    /// loses what these settings remove, such as metadata or audio.
    public var reencodeVideo: Bool
    public var codec: VideoCodec
    /// Video quality, 0 (smallest) ... 1 (best). Mapped to the encoder's constant-quality setting.
    public var quality: Double
    /// Scale videos down so that their shorter side is at most this many pixels (720 for 720p).
    /// `nil` keeps the original resolution. Videos are never scaled up.
    public var maxResolution: Int?
    /// Drop frames above this rate (frames per second). `nil` keeps the original frame rate.
    public var maxFrameRate: Int?
    /// Encode with the Mac's media engine (VideoToolbox): much faster, but larger at the same quality.
    public var hardwareEncoding: Bool

    public var removeAudio: Bool
    /// AAC bitrate per stereo pair, in kbit/s. AAC audio at or below it is kept as it is.
    public var audioBitrate: Int

    public var removeMetadata: Bool
    public var removeChapters: Bool
    public var removeSubtitles: Bool

    public init(
        reencodeVideo: Bool = true,
        codec: VideoCodec = .h264,
        quality: Double = 0.6,
        maxResolution: Int? = 1080,
        maxFrameRate: Int? = nil,
        hardwareEncoding: Bool = false,
        removeAudio: Bool = false,
        audioBitrate: Int = 128,
        removeMetadata: Bool = false,
        removeChapters: Bool = false,
        removeSubtitles: Bool = false
    ) {
        self.reencodeVideo = reencodeVideo
        self.codec = codec
        self.quality = quality
        self.maxResolution = maxResolution
        self.maxFrameRate = maxFrameRate
        self.hardwareEncoding = hardwareEncoding
        self.removeAudio = removeAudio
        self.audioBitrate = audioBitrate
        self.removeMetadata = removeMetadata
        self.removeChapters = removeChapters
        self.removeSubtitles = removeSubtitles
    }

    /// Settings added later are missing from saved ones and take their defaults.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = VideoSettings()
        reencodeVideo = try c.decodeIfPresent(Bool.self, forKey: .reencodeVideo) ?? defaults.reencodeVideo
        codec = try c.decodeIfPresent(VideoCodec.self, forKey: .codec) ?? defaults.codec
        quality = try c.decodeIfPresent(Double.self, forKey: .quality) ?? defaults.quality
        maxResolution = try c.decodeIfPresent(Int.self, forKey: .maxResolution)
        maxFrameRate = try c.decodeIfPresent(Int.self, forKey: .maxFrameRate)
        hardwareEncoding = try c.decodeIfPresent(Bool.self, forKey: .hardwareEncoding) ?? defaults.hardwareEncoding
        removeAudio = try c.decodeIfPresent(Bool.self, forKey: .removeAudio) ?? defaults.removeAudio
        audioBitrate = try c.decodeIfPresent(Int.self, forKey: .audioBitrate) ?? defaults.audioBitrate
        removeMetadata = try c.decodeIfPresent(Bool.self, forKey: .removeMetadata) ?? defaults.removeMetadata
        removeChapters = try c.decodeIfPresent(Bool.self, forKey: .removeChapters) ?? defaults.removeChapters
        removeSubtitles = try c.decodeIfPresent(Bool.self, forKey: .removeSubtitles) ?? defaults.removeSubtitles
    }

    /// E.g. "720p · HEVC 50% · 30 fps".
    public var summary: String {
        var parts: [String] = []
        if reencodeVideo {
            parts.append(maxResolution.map { "\($0)p" } ?? "Original resolution")
            parts.append("\(codec.shortName) \(Int((quality * 100).rounded()))%")
            if let maxFrameRate { parts.append("\(maxFrameRate) fps") }
        } else {
            parts.append("Lossless")
        }
        if removeAudio {
            parts.append("No audio")
        } else if reencodeVideo {
            parts.append("Audio \(audioBitrate) kbit/s")
        }
        if removeMetadata { parts.append("No metadata") }
        return parts.joined(separator: " · ")
    }

    public var shortSummary: String {
        guard reencodeVideo else { return "Streams copied" }
        let codec = "\(codec.shortName) \(Int((quality * 100).rounded()))%"
        return maxResolution.map { "\($0)p · \(codec)" } ?? codec
    }

    public static func preset(_ level: CompressionLevel) -> VideoSettings {
        switch level {
        case .lossless:
            VideoSettings(reencodeVideo: false, quality: 1, maxResolution: nil)
        case .low:
            VideoSettings(codec: .h264, quality: 0.8, maxResolution: nil, audioBitrate: 192)
        case .medium:
            VideoSettings(codec: .h264, quality: 0.6, maxResolution: 1080, audioBitrate: 128)
        case .high:
            VideoSettings(
                codec: .hevc, quality: 0.5, maxResolution: 720, maxFrameRate: 30, audioBitrate: 96, removeMetadata: true
            )
        case .maximum:
            VideoSettings(
                codec: .hevc, quality: 0.3, maxResolution: 480, maxFrameRate: 30, audioBitrate: 64, removeMetadata: true
            )
        }
    }
}
