import Foundation

/// How strongly to compress: the stops of the dial. Every module has settings for each.
public enum CompressionLevel: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case lossless, low, medium, high, maximum

    public var id: String { rawValue }
    public var name: String { rawValue.capitalized }
}

/// A module for one kind of file: what can be set, and how a file is compressed with it.
///
/// To support another kind of file, add a case to `MediaKind`, a type that conforms to this, and list it
/// in `MediaKind.module` (SmolModules). The app then needs its colors and texts, a form for its settings, a
/// thumbnail and a comparison (Sources/SmolApp/Modules).
public protocol CompressionSettings: Codable, Hashable, Sendable {
    static var kind: MediaKind { get }

    /// The settings a level stands for until the user changes them.
    static func preset(_ level: CompressionLevel) -> Self

    // MARK: Files

    /// File name extensions of the files it takes, in lower case.
    static var fileExtensions: Set<String> { get }
    /// Uniform types of the files it takes, for files with other extensions.
    static var contentTypes: [String] { get }
    /// Whether it needs an installed ffmpeg.
    static var usesFFmpeg: Bool { get }
    /// How many files to compress at once.
    static var concurrentFiles: Int { get }

    /// Reads what's in a file. A file that needs a password it doesn't get is described as locked.
    static func inspect(_ url: URL, password: String?) throws -> MediaInfo

    // MARK: Compressing

    /// A one-line description, e.g. "720p · HEVC 50% · 30 fps".
    var summary: String { get }
    /// A shorter one that fits into the dial.
    var shortSummary: String { get }

    /// The file name extension of the compressed version of `input`, which may be in another format.
    /// More precise once `info` is known.
    func outputExtension(for input: URL, info: MediaInfo?) -> String

    /// Compresses a file. Runs on any thread. When the task that calls it is cancelled, it stops soon and
    /// throws `CompressionError.cancelled`. Returns what it did, for the command-line tool's `--verbose`.
    func encode(_ job: EncodingJob) throws -> String?
}

extension CompressionSettings {
    public static var usesFFmpeg: Bool { false }

    /// Reads saved settings. Those that were added to the app since are missing, and are taken from the
    /// lossless preset: it sets no limits, so that limits which were saved as switched off stay off.
    public static func restore(_ data: Data) throws -> Self {
        func values(_ data: Data) throws -> [String: Any] { try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:] }
        let defaults = try values(JSONEncoder().encode(preset(.lossless)))
        let merged = try defaults.merging(values(data)) { _, saved in saved }
        return try JSONDecoder().decode(Self.self, from: JSONSerialization.data(withJSONObject: merged))
    }
}

extension Double {
    /// A fraction as a percentage, e.g. "60%".
    public var percent: String { "\(Int((self * 100).rounded()))%" }
}

/// One file for a module to compress. `Compressor` takes care of everything around it.
public struct EncodingJob {
    public var input: URL
    /// A new file in a temporary folder, with the extension the module asked for.
    public var output: URL
    public var password: String?
    /// Takes the fraction done, from 0 to 1.
    public var progress: (Double) -> Void

    public init(input: URL, output: URL, password: String? = nil, progress: @escaping (Double) -> Void = { _ in }) {
        self.input = input
        self.output = output
        self.password = password
        self.progress = progress
    }
}

/// What's in a file, as far as it's shown or matters for compressing it.
public struct MediaInfo: Hashable, Sendable {
    /// A short description, e.g. "1920×1080 · H.264 · 30 fps · 1:23".
    public var summary: String
    /// The one thing worth showing next to the size in a list, e.g. "1:23" or "12 pages".
    public var detail: String?
    /// The picture's size as it's shown.
    public var width: Int?
    public var height: Int?
    /// Seconds.
    public var duration: Double?
    public var frameRate: Double?
    /// As ffmpeg calls it.
    public var codec: String?
    public var bitRate: Int?
    /// Audio channels.
    public var channels: Int?
    public var hasTransparency = false
    /// Needs a password before it can be compressed.
    public var isLocked = false

    public init(summary: String, detail: String? = nil) {
        self.summary = summary
        self.detail = detail
    }

    /// "1:23", or "1:02:03" for an hour or more.
    public static func formatDuration(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let h = total / 3600, m = total / 60 % 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

public enum CompressionError: LocalizedError, Equatable {
    /// A program that does the compressing isn't installed; with how to get it.
    case toolMissing(String)
    case cannotOpen(MediaKind)
    /// The file is fine, but has nothing of this kind in it.
    case nothingToCompress(MediaKind)
    case unsupported(String)
    case passwordRequired
    case wrongPassword
    case writeFailed
    case cancelled
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .toolMissing(let hint): hint
        case .cannotOpen(let kind): "The file is not a readable \(kind.noun)."
        case .nothingToCompress(.audio): "The file has no audio."
        case .nothingToCompress(let kind): "The file has no \(kind.noun)."
        case .unsupported(let reason): reason
        case .passwordRequired: "The file is password protected."
        case .wrongPassword: "The password is incorrect."
        case .writeFailed: "The compressed file could not be written."
        case .cancelled: "Compression was cancelled."
        case .failed(let reason): "The file could not be compressed: \(reason)"
        }
    }
}
