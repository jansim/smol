import AppKit
import Observation
import SmolModules

/// A file in the window.
@Observable
@MainActor
final class MediaItem: Identifiable {
    enum Status: Equatable {
        case ready
        /// Needs its password first.
        case locked
        /// Queued in a run that has started.
        case waiting
        case compressing
        case done(CompressionResult)
        case failed(String)
    }

    /// Where the uncompressed file is.
    enum Original {
        case present, inTrash
        /// It was replaced, and is no longer in the Trash.
        case deleted
        /// It isn't where it was, e.g. because it was moved.
        case missing

        var isGone: Bool { self == .deleted || self == .missing }
    }

    let id = UUID()
    let kind: MediaKind
    /// The original file, or where it was before it was replaced.
    var url: URL
    var originalSize: Int64
    /// What's in the file, once it was read.
    var info: MediaInfo?
    /// What's in the compressed file, once there is one.
    var compressedInfo: MediaInfo?
    /// A frame, waveform, page or the image itself.
    var thumbnail: NSImage?
    /// The same of the compressed file, once there is one.
    var compressedThumbnail: NSImage?
    var status: Status = .ready
    /// Fraction done while compressing.
    var progress = 0.0
    /// The profile the current result was made with.
    var profileName: String?
    /// Checked after a run and when the app becomes active, not every time it's shown.
    private(set) var original = Original.present
    /// The earlier result of a file that is being compressed again, until its turn comes.
    var earlierResult: CompressionResult?

    /// What a protected file was unlocked with.
    var password: String?

    init(kind: MediaKind, url: URL) {
        self.kind = kind
        self.url = url
        self.originalSize = Compressor.fileSize(url)
    }

    /// A file compressed earlier, reopened from the history.
    init(entry: HistoryEntry) {
        kind = entry.kind
        url = entry.inputURL
        originalSize = entry.originalSize
        status = .done(entry.result)
        profileName = entry.profileName
        locateOriginal()
    }

    var name: String { url.lastPathComponent }

    var result: CompressionResult? {
        if case .done(let result) = status { return result }
        return nil
    }

    /// The failure's message, when compressing or reading the file failed.
    var failure: String? {
        if case .failed(let message) = status { return message }
        return nil
    }

    func locateOriginal() {
        let found = Self.location(of: result, url: url)
        if found != original { original = found }
    }

    private static func location(of result: CompressionResult?, url: URL) -> Original {
        if let result, !result.keptOriginal, result.trashedURL == nil,
           result.outputURL.standardizedFileURL == result.inputURL.standardizedFileURL {
            // Replaced, but not kept in the Trash (e.g. on a volume without one).
            return .deleted
        }
        let file = result?.originalURL ?? url
        guard FileManager.default.fileExists(atPath: file.path) else {
            return result?.trashedURL == nil ? .missing : .deleted
        }
        return result?.trashedURL == nil ? .present : .inTrash
    }
}
