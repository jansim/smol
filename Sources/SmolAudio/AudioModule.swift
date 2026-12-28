import Foundation
import SmolCore
import SmolFFmpeg

extension AudioSettings {
    public static let kind = MediaKind.audio
    public static let usesFFmpeg = true
    /// ffmpeg's audio encoders use one core each.
    public static let concurrentFiles = max(1, min(6, ProcessInfo.processInfo.activeProcessorCount - 1))

    public static let fileExtensions: Set<String> = [
        "mp3", "m4a", "m4b", "aac", "wav", "wave", "aif", "aiff", "aifc", "flac", "ogg", "oga", "opus", "wma", "caf", "mka",
        "ac3", "amr", "ape", "wv",
    ]
    public static let contentTypes = ["public.audio"]

    public static func inspect(_ url: URL, password: String?) throws -> MediaInfo {
        let probe = try FFmpeg.required().probe(url, as: .audio)
        guard let audio = probe.audio.first else { throw CompressionError.nothingToCompress(.audio) }
        var info = MediaInfo(summary: probe.audioSummary, detail: probe.duration.map(MediaInfo.formatDuration))
        info.duration = probe.duration
        info.codec = audio.codec
        info.bitRate = audio.bitRate ?? probe.bitRate
        info.channels = audio.channels
        return info
    }

    public func outputExtension(for input: URL, info: MediaInfo?) -> String {
        if let info, let source = info.codec, copies(source, bitRate: info.bitRate, channels: info.channels) { return input.pathExtension }
        // Audiobooks stay audiobooks.
        if codec == .aac, input.pathExtension.lowercased() == "m4b" { return input.pathExtension }
        return codec.fileExtension
    }

    public func encode(_ job: EncodingJob) throws -> String? {
        let ffmpeg = try FFmpeg.required()
        let probe = try ffmpeg.probe(job.input, as: .audio)
        let arguments = try arguments(input: job.input, output: job.output, probe: probe, encoders: ffmpeg.encoders())
        try ffmpeg.encode(arguments, duration: probe.duration, job: job)
        return FFmpeg.describe(arguments)
    }

    // MARK: ffmpeg arguments

    /// Codecs that keep every sample, at a precision FLAC and Apple Lossless can store.
    static let losslessSources: Set<String> = [
        "flac", "alac", "ape", "wavpack", "tta", "pcm_s8", "pcm_u8", "pcm_s16le", "pcm_s16be", "pcm_s24le", "pcm_s24be",
    ]

    /// Whether audio in codec `source` is better copied than encoded again: when that would only make it
    /// worse, or when it couldn't be stored exactly.
    func copies(_ source: String, bitRate: Int?, channels: Int?) -> Bool {
        if codec.isLossless { return !Self.losslessSources.contains(source) }
        if Self.losslessSources.contains(source) || source.hasPrefix("pcm_") { return false }
        guard let bitRate, !mono else { return false }
        return bitRate <= target(channels: channels ?? 2) * 1050
    }

    /// The bitrate for a number of channels, in kbit/s: `bitrate` is for two, and one takes half.
    func target(channels: Int) -> Int {
        let channels = mono ? 1 : channels
        return channels == 1 ? max(32, bitrate / 2) : bitrate * ((channels + 1) / 2)
    }

    func arguments(input: URL, output: URL, probe: MediaProbe, encoders: Set<String>) throws -> [String] {
        guard let audio = probe.audio.first else { throw CompressionError.nothingToCompress(.audio) }
        var a = ["-nostdin", "-hide_banner", "-loglevel", "error", "-y", "-i", input.path, "-map", "0:\(audio.index)"]
        let ext = output.pathExtension.lowercased()

        // Copied audio keeps its container, so the extension tells what was decided for the file's name.
        let copied = copies(audio.codec, bitRate: audio.bitRate ?? probe.bitRate, channels: audio.channels)
        if copied, ext == input.pathExtension.lowercased() {
            a += ["-c:a", "copy"]
        } else {
            a += try encoderArguments(for: audio, encoders: encoders)
        }

        // Covers can be stored in these; elsewhere they are left out.
        let cover = probe.streams.first { $0.isAttachedPicture && ["mjpeg", "png"].contains($0.codec) }
        if !removeCoverArt, let cover, ["m4a", "m4b", "mp3", "flac", "aif", "aiff"].contains(ext) {
            a += ["-map", "0:\(cover.index)", "-c:v", "copy", "-disposition:v", "attached_pic"]
        }
        if removeMetadata {
            a += ["-map_metadata", "-1", "-map_chapters", "-1"]
        } else if probe.formatName == "ogg" {
            // Ogg files have their tags on the stream, where other formats don't look for them.
            a += ["-map_metadata", "0:s:\(audio.index)"]
        }
        switch ext {
        case "m4a", "m4b": a += ["-movflags", "+faststart"]
        case "mp3": a += ["-id3v2_version", "3"]
        case "aif", "aiff": a += ["-write_id3v2", "1"]
        default: break
        }
        return a + [output.path]
    }

    private func encoderArguments(for audio: MediaProbe.Stream, encoders: Set<String>) throws -> [String] {
        // The best encoder there is for the codec; Apple's AAC encoder is better than ffmpeg's own.
        let candidates = switch codec {
        case .aac: ["aac_at", "aac"]
        case .mp3: ["libmp3lame"]
        case .opus: ["libopus"]
        case .flac: ["flac"]
        case .alac: ["alac"]
        }
        guard let encoder = candidates.first(where: encoders.contains) else {
            throw CompressionError.unsupported("This ffmpeg can’t write \(codec.shortName). Choose another format.")
        }
        var a = ["-c:a", encoder]
        let channels = mono ? 1 : audio.channels ?? 2
        if mono { a += ["-ac", "1"] } else if codec == .mp3, channels > 2 { a += ["-ac", "2"] }
        guard !codec.isLossless else { return codec == .flac ? a + ["-compression_level", "8"] : a }
        a += ["-b:a", "\(min(target(channels: codec == .mp3 ? min(channels, 2) : channels), codec == .mp3 ? 320 : 510))k"]
        // More than anyone hears; not every player takes it.
        if let rate = audio.sampleRate, rate > 48000 { a += ["-ar", "48000"] }
        return a
    }
}
