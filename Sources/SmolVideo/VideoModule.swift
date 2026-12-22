import Foundation
import SmolCore
import SmolFFmpeg

extension VideoSettings {
    public static let kind = MediaKind.video
    public static let usesFFmpeg = true
    /// ffmpeg's video encoders already use all cores.
    public static let concurrentFiles = 1

    /// With those the system has no type for, such as MKV or WebM without a player that declares them.
    public static let fileExtensions: Set<String> = [
        "mp4", "m4v", "mov", "mkv", "webm", "avi", "wmv", "flv", "mpg", "mpeg", "m2v", "ts", "mts", "m2ts",
        "3gp", "3g2", "ogv", "vob", "mxf", "dv", "asf",
    ]
    public static let contentTypes = ["public.movie"]

    public static func inspect(_ url: URL, password: String?) throws -> MediaInfo {
        let probe = try FFmpeg.required().probe(url, as: .video)
        guard let video = probe.video else { throw CompressionError.nothingToCompress(.video) }
        var info = MediaInfo(summary: probe.videoSummary, detail: probe.duration.map(MediaInfo.formatDuration))
        info.width = probe.displaySize?.width
        info.height = probe.displaySize?.height
        info.duration = probe.duration
        info.frameRate = video.frameRate
        info.codec = video.codec
        info.bitRate = probe.bitRate
        return info
    }

    /// Re-encoded videos are written as MP4 (QuickTime movies stay QuickTime movies); copied streams keep
    /// their container.
    public func outputExtension(for input: URL, info: MediaInfo?) -> String {
        let ext = input.pathExtension.lowercased()
        guard reencodeVideo else { return ext.isEmpty ? "mp4" : input.pathExtension }
        return ["mov", "m4v"].contains(ext) ? ext : "mp4"
    }

    public func encode(_ job: EncodingJob) throws -> String? {
        let ffmpeg = try FFmpeg.required()
        let probe = try ffmpeg.probe(job.input, as: .video)
        let arguments = try VideoArguments.arguments(
            input: job.input, output: job.output, info: probe, settings: self, decodableCodecs: ffmpeg.decodableCodecs()
        )
        try ffmpeg.encode(arguments, duration: probe.duration, job: job)
        return FFmpeg.describe(arguments)
    }
}
