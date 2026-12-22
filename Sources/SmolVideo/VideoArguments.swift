import Foundation
import SmolCore
import SmolFFmpeg

/// ffmpeg's arguments for compressing a video.
enum VideoArguments {
    /// Subtitle formats that can be stored as MP4 text subtitles. Picture-based ones (DVD, Blu-ray)
    /// can't, and are left out of re-encoded videos.
    static let textSubtitles: Set<String> = ["subrip", "srt", "ass", "ssa", "mov_text", "webvtt", "text"]

    /// The constant-quality setting (CRF) for the software encoders: lower is better and larger.
    public static func crf(for settings: VideoSettings) -> Int {
        let q = min(max(settings.quality, 0), 1)
        let best = settings.codec == .hevc ? 20.0 : 18.0
        return Int((best + 16 * (1 - q)).rounded())
    }

    /// The quality setting for the hardware encoders, 1...100: higher is better and larger.
    public static func hardwareQuality(for settings: VideoSettings) -> Int {
        Int((30 + 55 * min(max(settings.quality, 0), 1)).rounded())
    }

    /// The audio streams ffmpeg can work with. Others, such as the spatial audio (Apple's APAC) that
    /// recent iPhones record next to a stereo AAC track, are left out: ffmpeg can neither decode them nor
    /// write them to a file, and asking it to stops the whole compression.
    static func usableAudio(_ info: MediaProbe, decodableCodecs: Set<String>?) -> [MediaProbe.Stream] {
        guard let decodableCodecs else { return info.audio }
        return info.audio.filter { decodableCodecs.contains($0.codec) }
    }

    /// ffmpeg's arguments for compressing `input` (described by `info`) to `output`. Audio streams whose
    /// codec isn't in `decodableCodecs` are left out; nil keeps them all.
    public static func arguments(
        input: URL, output: URL, info: MediaProbe, settings: VideoSettings, decodableCodecs: Set<String>? = nil
    ) throws -> [String] {
        var a = ["-nostdin", "-hide_banner", "-loglevel", "error", "-y", "-i", input.path]
        let ext = output.pathExtension.lowercased()
        let isMP4 = ["mp4", "m4v", "mov"].contains(ext)
        let audio = usableAudio(info, decodableCodecs: decodableCodecs)

        if settings.reencodeVideo {
            guard let video = info.video else { throw CompressionError.nothingToCompress(.video) }
            a += ["-map", "0:\(video.index)"]
            a += videoArguments(video: video, info: info, settings: settings)

            if !settings.removeAudio {
                for (k, stream) in audio.enumerated() {
                    a += ["-map", "0:\(stream.index)"]
                    // The bitrate is per stereo pair: surround sound gets more.
                    let pairs = max(1, ((stream.channels ?? 2) + 1) / 2)
                    let target = settings.audioBitrate * pairs
                    if stream.codec == "aac", let rate = stream.bitRate, rate <= target * 1050 {
                        a += ["-c:a:\(k)", "copy"]
                    } else {
                        a += ["-c:a:\(k)", "aac", "-b:a:\(k)", "\(target)k"]
                    }
                }
            }
            if !settings.removeSubtitles {
                let subtitles = info.subtitles.filter { textSubtitles.contains($0.codec) }
                for (k, stream) in subtitles.enumerated() {
                    a += ["-map", "0:\(stream.index)", "-c:s:\(k)", isMP4 ? "mov_text" : "copy"]
                }
            }
        } else {
            // Every stream, unchanged; data streams (timecodes, camera telemetry) often can't be copied.
            a += ["-map", "0", "-map", "-0:d"]
            if settings.removeAudio {
                a += ["-map", "-0:a"]
            } else {
                for stream in info.audio where !audio.contains(stream) { a += ["-map", "-0:\(stream.index)"] }
            }
            if settings.removeSubtitles { a += ["-map", "-0:s"] }
            a += ["-c", "copy", "-ignore_unknown"]
        }

        if settings.removeMetadata { a += ["-map_metadata", "-1"] }
        if settings.removeChapters { a += ["-map_chapters", "-1"] }
        if isMP4 {
            var flags = "+faststart"
            // Keep Apple's metadata (such as where a video was taken) in QuickTime movies.
            if ext == "mov", !settings.removeMetadata, info.tags.keys.contains(where: { $0.hasPrefix("com.apple.") }) {
                flags += "+use_metadata_tags"
            }
            a += ["-movflags", flags]
        }
        return a + [output.path]
    }

    private static func videoArguments(video: MediaProbe.Stream, info: MediaProbe, settings: VideoSettings) -> [String] {
        var a: [String] = []
        let pixelFormat = video.pixelFormat ?? ""
        let highBitDepth = pixelFormat.contains("10") || pixelFormat.contains("12")
        switch (settings.codec, settings.hardwareEncoding) {
        case (.h264, false):
            a += ["-c:v", "libx264", "-preset", "medium", "-crf", "\(crf(for: settings))", "-pix_fmt", "yuv420p"]
        case (.hevc, false):
            a += [
                "-c:v", "libx265", "-preset", "fast", "-crf", "\(crf(for: settings))",
                "-pix_fmt", highBitDepth ? "yuv420p10le" : "yuv420p", "-x265-params", "log-level=error",
            ]
        case (.h264, true):
            a += ["-c:v", "h264_videotoolbox", "-q:v", "\(hardwareQuality(for: settings))", "-pix_fmt", "yuv420p"]
        case (.hevc, true):
            a += [
                "-c:v", "hevc_videotoolbox", "-q:v", "\(hardwareQuality(for: settings))",
                "-pix_fmt", highBitDepth ? "p010le" : "yuv420p",
            ]
        }
        // QuickTime and iOS only play HEVC in MP4 with this tag.
        if settings.codec == .hevc { a += ["-tag:v", "hvc1"] }

        // Scale the shorter side down to the limit, keeping the aspect ratio. The picture is already
        // rotated here, so portrait videos are limited by their width. Sizes are kept even, which
        // 4:2:0 video needs.
        let filter: String
        if let limit = settings.maxResolution, (info.displaySize.map { min($0.width, $0.height) > limit } ?? true) {
            let factor = "min(1,\(limit)/min(iw,ih))"
            filter = "scale=w='trunc(iw*\(factor)/2)*2':h='trunc(ih*\(factor)/2)*2'"
        } else {
            filter = "scale=w='trunc(iw/2)*2':h='trunc(ih/2)*2'"
        }
        a += ["-vf", filter]
        if let fps = settings.maxFrameRate, (video.frameRate ?? .infinity) > Double(fps) + 0.01 {
            a += ["-fpsmax", "\(fps)"]
        }
        return a
    }
}
