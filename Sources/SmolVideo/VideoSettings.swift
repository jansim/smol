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
    public var reencodeVideo = true
    public var codec: VideoCodec = .h264
    /// Video quality, 0 (smallest) ... 1 (best). Mapped to the encoder's constant-quality setting.
    public var quality = 0.6
    /// Scale videos down so that their shorter side is at most this many pixels (720 for 720p).
    /// `nil` keeps the original resolution. Videos are never scaled up.
    public var maxResolution: Int? = 1080
    /// Drop frames above this rate (frames per second). `nil` keeps the original frame rate.
    public var maxFrameRate: Int?
    /// Encode with the Mac's media engine (VideoToolbox): much faster, but larger at the same quality.
    public var hardwareEncoding = false

    public var removeAudio = false
    /// AAC bitrate per stereo pair, in kbit/s. AAC audio at or below it is kept as it is.
    public var audioBitrate = 128

    public var removeMetadata = false
    public var removeChapters = false
    public var removeSubtitles = false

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
