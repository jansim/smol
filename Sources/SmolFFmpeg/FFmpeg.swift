import Foundation
import SmolCore

/// The ffmpeg installation that does the work. smol doesn't bundle ffmpeg: it uses one that is
/// already installed, e.g. with `brew install ffmpeg`.
public struct FFmpeg: Hashable, Sendable {
    public var ffmpeg: URL
    public var ffprobe: URL

    public init(ffmpeg: URL, ffprobe: URL) {
        self.ffmpeg = ffmpeg
        self.ffprobe = ffprobe
    }

    /// How to install ffmpeg, for messages.
    public static let installHint = "Install it with Homebrew: brew install ffmpeg"

    /// Folders searched for ffmpeg and ffprobe, in order: `SMOL_FFMPEG` (the path of an ffmpeg, with
    /// ffprobe next to it), Homebrew's and MacPorts' folders, then `PATH`. Apps started from the
    /// Finder get a `PATH` without Homebrew's folders, so those are always searched.
    public static func searchFolders(environment: [String: String] = ProcessInfo.processInfo.environment) -> [URL] {
        var paths: [String] = []
        if let custom = environment["SMOL_FFMPEG"], !custom.isEmpty {
            paths.append((custom as NSString).deletingLastPathComponent)
        }
        paths += ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"]
        paths += (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        var seen = Set<String>()
        return paths.filter { !$0.isEmpty && seen.insert($0).inserted }.map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// The installed ffmpeg, or nil when there is none. Quick once it was found.
    public static func locate() -> FFmpeg? {
        let fm = FileManager.default
        if let known = located.current, fm.isExecutableFile(atPath: known.ffmpeg.path), fm.isExecutableFile(atPath: known.ffprobe.path) {
            return known
        }
        located.current = locate(environment: ProcessInfo.processInfo.environment)
        return located.current
    }

    /// The first folder with both ffmpeg and ffprobe.
    static func locate(environment: [String: String]) -> FFmpeg? {
        let fm = FileManager.default
        if let custom = environment["SMOL_FFMPEG"], !custom.isEmpty, fm.isExecutableFile(atPath: custom) {
            let probe = URL(fileURLWithPath: custom).deletingLastPathComponent().appendingPathComponent("ffprobe")
            if fm.isExecutableFile(atPath: probe.path) {
                return FFmpeg(ffmpeg: URL(fileURLWithPath: custom), ffprobe: probe)
            }
        }
        for folder in searchFolders(environment: environment) {
            let ffmpeg = folder.appendingPathComponent("ffmpeg")
            let ffprobe = folder.appendingPathComponent("ffprobe")
            if fm.isExecutableFile(atPath: ffmpeg.path), fm.isExecutableFile(atPath: ffprobe.path) {
                return FFmpeg(ffmpeg: ffmpeg, ffprobe: ffprobe)
            }
        }
        return nil
    }

    /// `locate()`, or an error that says how to install ffmpeg.
    public static func required() throws -> FFmpeg {
        guard let found = locate() else { throw CompressionError.toolMissing("ffmpeg is not installed. \(installHint)") }
        return found
    }

    /// ffmpeg's version, e.g. "7.1".
    public func version() -> String? {
        guard let output = try? Self.run(ffmpeg, ["-hide_banner", "-version"]).stdout,
              let line = String(decoding: output, as: UTF8.self).split(separator: "\n").first else { return nil }
        let words = line.split(separator: " ")
        guard let index = words.firstIndex(of: "version"), index + 1 < words.count else { return nil }
        return String(words[index + 1])
    }

    /// The codecs this ffmpeg can decode, by name (as ffprobe reports them in `codec_name`), or nil when
    /// they couldn't be listed. Read once per ffmpeg.
    public func decodableCodecs() -> Set<String>? {
        Self.decodableCache.value(for: ffmpeg) { list("-codecs") { $0.first == "D" } }
    }

    /// The names of this ffmpeg's encoders, which depend on how it was built. Read once per ffmpeg.
    public func encoders() -> Set<String> {
        Self.encoderCache.value(for: ffmpeg) { list("-encoders") ?? [] }
    }

    /// The names ffmpeg lists for `option`, of the entries whose flags pass `filter`.
    private func list(_ option: String, where filter: (Substring) -> Bool = { _ in true }) -> Set<String>? {
        guard let result = try? Self.run(ffmpeg, ["-hide_banner", option]), result.status == 0 else { return nil }
        return Self.parseList(String(decoding: result.stdout, as: UTF8.self), where: filter)
    }

    /// The names in a list of codecs or encoders. Below a line of dashes, its lines look like
    /// " DEAIL. aac   AAC (Advanced Audio Coding)": six flags, the name and a description.
    static func parseList(_ text: String, where filter: (Substring) -> Bool = { _ in true }) -> Set<String> {
        let lines = text.split(separator: "\n").map { $0.split(separator: " ", maxSplits: 2) }
        let entries = lines.drop { $0.first?.allSatisfy { $0 == "-" } != true }.dropFirst()
        return Set(entries.filter { $0.count >= 2 && $0[0].count == 6 && filter($0[0]) }.map { String($0[1]) })
    }

    private static let decodableCache = Cache<URL, Set<String>?>()
    private static let encoderCache = Cache<URL, Set<String>>()
    private static let located = Located()

    // MARK: Probing

    /// What's in a file, read with ffprobe.
    public func probe(_ url: URL, as kind: MediaKind) throws -> MediaProbe {
        let result = try Self.run(ffprobe, ["-v", "error", "-print_format", "json", "-show_format", "-show_streams", url.path])
        guard result.status == 0, let info = MediaProbe(json: result.stdout) else {
            throw CompressionError.cannotOpen(kind)
        }
        return info
    }

    /// One frame of the video as PNG data, at most `maxSize` pixels wide or high, taken a little into it
    /// (the first frame is often black). Works for any file ffmpeg can read.
    public func frame(of url: URL, duration: Double?, maxSize: Int = 400) -> Data? {
        let time = min(3, (duration ?? 0) * 0.1)
        let scale = "scale=w='min(\(maxSize),iw)':h='min(\(maxSize),ih)':force_original_aspect_ratio=decrease"
        return picture(["-ss", String(format: "%.3f", time), "-i", url.path, "-map", "0:V:0", "-vf", scale])
    }

    /// A waveform of the file's audio as PNG data, on a transparent background. `color` is "#RRGGBB".
    public func waveform(of url: URL, width: Int, height: Int, color: String) -> Data? {
        let waves = "showwavespic=s=\(width)x\(height):colors=\(color):scale=sqrt"
        return picture(["-i", url.path, "-filter_complex", "[0:a:0]aformat=channel_layouts=mono,\(waves)"])
    }

    /// The first picture ffmpeg makes with `arguments`, as PNG data.
    private func picture(_ arguments: [String]) -> Data? {
        let output = ["-frames:v", "1", "-f", "image2pipe", "-c:v", "png", "pipe:1"]
        let result = try? Self.run(ffmpeg, ["-nostdin", "-hide_banner", "-loglevel", "error"] + arguments + output)
        guard let result, result.status == 0, !result.stdout.isEmpty else { return nil }
        return result.stdout
    }

    /// Writes the file's audio uncompressed (WAV), which every player can play; returns whether it worked.
    public func decodeAudio(_ url: URL, to output: URL) -> Bool {
        let result = try? Self.run(ffmpeg, [
            "-nostdin", "-hide_banner", "-loglevel", "error", "-y", "-i", url.path, "-map", "0:a:0", "-c:a", "pcm_s16le", output.path,
        ])
        return result?.status == 0
    }

    // MARK: Running

    /// A command as it could be typed, for `--verbose`.
    public static func describe(_ arguments: [String]) -> String {
        "ffmpeg " + arguments.map { $0.contains(" ") || $0.contains("'") ? "\"\($0)\"" : $0 }.joined(separator: " ")
    }

    /// Runs ffmpeg with `arguments`, which write `job.output`, reporting progress through the `duration`
    /// seconds there are. Stops it when the calling task is cancelled.
    public func encode(_ arguments: [String], duration: Double?, job: EncodingJob) throws {
        let log = job.output.deletingLastPathComponent().appendingPathComponent("ffmpeg.log")
        let process = Process()
        process.executableURL = ffmpeg
        process.arguments = ["-progress", "pipe:1", "-nostats"] + arguments
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        _ = FileManager.default.createFile(atPath: log.path, contents: nil)
        let logHandle = try FileHandle(forWritingTo: log)
        defer { try? logHandle.close() }
        process.standardError = logHandle
        try process.run()

        // ffmpeg reports its progress twice a second, as key=value lines.
        let reader = pipe.fileHandleForReading
        var buffer = Data()
        var cancelled = false
        while true {
            if Task.isCancelled {
                cancelled = true
                // Not terminate(): on SIGTERM, ffmpeg first finishes encoding what it has buffered,
                // which can take seconds. Its output is discarded anyway.
                kill(process.processIdentifier, SIGKILL)
                break
            }
            let chunk = reader.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)
            while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let line = String(decoding: buffer[buffer.startIndex..<newline], as: UTF8.self)
                buffer.removeSubrange(buffer.startIndex...newline)
                guard line.hasPrefix("out_time_us="), let duration, duration > 0,
                      let micros = Double(line.dropFirst("out_time_us=".count)) else { continue }
                job.progress(min(max(micros / 1_000_000 / duration, 0), 1))
            }
        }
        process.waitUntilExit()
        if cancelled { throw CompressionError.cancelled }
        guard process.terminationReason == .exit, process.terminationStatus == 0 else {
            let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            throw CompressionError.failed(lines.isEmpty
                ? "ffmpeg stopped with status \(process.terminationStatus)." : lines.suffix(3).joined(separator: " "))
        }
    }

    public struct Output {
        public var status: Int32
        public var stdout: Data
        public var stderr: Data
    }

    /// Runs a short command and collects its output.
    public static func run(_ executable: URL, _ arguments: [String]) throws -> Output {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        try process.run()
        // Read stderr on the side, so that neither pipe fills up and blocks the process. On a thread of its
        // own: when several files are read at once, the tasks waiting here can take up all the threads that
        // the system gives to dispatch queues, and would wait for each other forever.
        let errorData = ErrorCollector()
        let finished = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            errorData.data = err.fileHandleForReading.readDataToEndOfFile()
            finished.signal()
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        finished.wait()
        process.waitUntilExit()
        return Output(status: process.terminationStatus, stdout: data, stderr: errorData.data)
    }

    private final class ErrorCollector: @unchecked Sendable {
        var data = Data()
    }

    private final class Located: @unchecked Sendable {
        private var value: FFmpeg?
        private let lock = NSLock()

        var current: FFmpeg? {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }

    private final class Cache<Key: Hashable, Value>: @unchecked Sendable {
        private var values: [Key: Value] = [:]
        private let lock = NSLock()

        func value(for key: Key, compute: () -> Value) -> Value {
            lock.lock()
            defer { lock.unlock() }
            if let value = values[key] { return value }
            let value = compute()
            values[key] = value
            return value
        }
    }
}
