import Foundation
import SmolCore

/// A file's streams and properties, as ffprobe sees them.
public struct MediaProbe: Hashable, Sendable {
    public struct Stream: Hashable, Sendable {
        public enum Kind: String, Sendable { case video, audio, subtitle, data, attachment, other }
        /// The stream's index in the file, as ffmpeg's `-map 0:<index>` takes it.
        public var index: Int
        public var kind: Kind
        public var codec: String
        public var bitRate: Int?
        public var channels: Int?
        /// A still image, such as cover art, rather than a video.
        public var isAttachedPicture = false
        public var width: Int?
        public var height: Int?
        public var pixelFormat: String?
        /// How samples are stored once decoded, e.g. "s16" or "fltp".
        public var sampleFormat: String?
        public var sampleRate: Int?
        public var frameRate: Double?
        /// Degrees the player rotates the picture by.
        public var rotation = 0
    }

    public var formatName: String
    /// Seconds, when known.
    public var duration: Double?
    public var bitRate: Int?
    public var streams: [Stream]
    public var chapters: Int
    /// The container's metadata (title, creation date, location, ...).
    public var tags: [String: String]

    /// The video: the first video stream that isn't a still image.
    public var video: Stream? { streams.first { $0.kind == .video && !$0.isAttachedPicture } }
    public var audio: [Stream] { streams.filter { $0.kind == .audio } }
    public var subtitles: [Stream] { streams.filter { $0.kind == .subtitle } }

    /// The picture's size as it's shown, after rotation.
    public var displaySize: (width: Int, height: Int)? {
        guard let video, let w = video.width, let h = video.height else { return nil }
        return video.rotation % 180 == 0 ? (w, h) : (h, w)
    }

    /// A short description, e.g. "1920×1080 · H.264 · 30 fps · 1:23".
    public var videoSummary: String {
        var parts: [String] = []
        if let size = displaySize { parts.append("\(size.width)×\(size.height)") }
        if let video { parts.append(Self.codecName(video.codec)) }
        if let fps = video?.frameRate, fps > 0 {
            parts.append(fps.rounded() == fps ? "\(Int(fps)) fps" : String(format: "%.2f fps", fps))
        }
        if let duration { parts.append(MediaInfo.formatDuration(duration)) }
        return parts.joined(separator: " · ")
    }

    /// The same for its audio, e.g. "MP3 · 320 kbit/s · Stereo · 3:45".
    public var audioSummary: String {
        guard let stream = audio.first else { return "" }
        var parts = [Self.codecName(stream.codec)]
        if let rate = stream.bitRate ?? bitRate { parts.append("\(Int((Double(rate) / 1000).rounded())) kbit/s") }
        switch stream.channels {
        case 1: parts.append("Mono")
        case 2: parts.append("Stereo")
        case let channels?: parts.append("\(channels) channels")
        case nil: break
        }
        if let duration { parts.append(MediaInfo.formatDuration(duration)) }
        return parts.joined(separator: " · ")
    }

    public static func codecName(_ codec: String) -> String {
        switch codec {
        case "h264": "H.264"
        case "hevc": "HEVC"
        case "av1": "AV1"
        case "vp8": "VP8"
        case "vp9": "VP9"
        case "prores": "ProRes"
        case "mpeg4": "MPEG-4"
        case "mpeg2video": "MPEG-2"
        case "opus": "Opus"
        case "vorbis": "Vorbis"
        case let pcm where pcm.hasPrefix("pcm_"): "PCM"
        default: codec.uppercased()
        }
    }

    init?(json: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let format = root["format"] as? [String: Any] else { return nil }
        formatName = format["format_name"] as? String ?? ""
        duration = Self.double(format["duration"])
        bitRate = Self.int(format["bit_rate"])
        tags = (format["tags"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
        chapters = (root["chapters"] as? [Any])?.count ?? 0
        streams = (root["streams"] as? [[String: Any]] ?? []).compactMap { s in
            guard let index = Self.int(s["index"]) else { return nil }
            let kind = Stream.Kind(rawValue: s["codec_type"] as? String ?? "") ?? .other
            var stream = Stream(index: index, kind: kind, codec: s["codec_name"] as? String ?? "unknown")
            stream.bitRate = Self.int(s["bit_rate"])
            stream.channels = Self.int(s["channels"])
            stream.isAttachedPicture = Self.int((s["disposition"] as? [String: Any])?["attached_pic"]) == 1
            stream.width = Self.int(s["width"])
            stream.height = Self.int(s["height"])
            stream.pixelFormat = s["pix_fmt"] as? String
            stream.sampleFormat = s["sample_fmt"] as? String
            stream.sampleRate = Self.int(s["sample_rate"])
            stream.frameRate = Self.rate(s["avg_frame_rate"]) ?? Self.rate(s["r_frame_rate"])
            // Rotation is in the display matrix side data, or in a tag in files written by older tools.
            var rotation = Self.double((s["tags"] as? [String: Any])?["rotate"]) ?? 0
            for side in s["side_data_list"] as? [[String: Any]] ?? [] {
                if let r = Self.double(side["rotation"]) { rotation = r }
            }
            stream.rotation = ((Int(rotation.rounded()) % 360) + 360) % 360
            return stream
        }
    }

    private static func double(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String { return Double(string) }
        return nil
    }

    private static func int(_ value: Any?) -> Int? {
        double(value).map { Int($0) }
    }

    /// "30000/1001" → 29.97.
    private static func rate(_ value: Any?) -> Double? {
        guard let string = value as? String else { return nil }
        let parts = string.split(separator: "/").compactMap { Double($0) }
        guard parts.count == 2, parts[1] > 0, parts[0] > 0 else { return nil }
        return (parts[0] / parts[1] * 100).rounded() / 100
    }
}
