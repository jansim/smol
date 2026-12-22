import Foundation

public struct CompressionResult: Hashable, Sendable {
    public var inputURL: URL
    /// Where the result lives. Equals `inputURL` when the original was kept.
    public var outputURL: URL
    public var originalSize: Int64
    public var compressedSize: Int64
    /// True when compression could not make the file smaller and the original was kept.
    public var keptOriginal: Bool
    /// Where the original ended up in the Trash when it was replaced.
    public var trashedURL: URL? = nil
    /// What's in the compressed file (not stored in the history).
    public var outputInfo: MediaInfo? = nil
    /// What the module did (not stored in the history).
    public var notes: String? = nil

    public init(
        inputURL: URL, outputURL: URL, originalSize: Int64, compressedSize: Int64,
        keptOriginal: Bool, trashedURL: URL? = nil,
        outputInfo: MediaInfo? = nil, notes: String? = nil
    ) {
        self.inputURL = inputURL
        self.outputURL = outputURL
        self.originalSize = originalSize
        self.compressedSize = compressedSize
        self.keptOriginal = keptOriginal
        self.trashedURL = trashedURL
        self.outputInfo = outputInfo
        self.notes = notes
    }

    /// The uncompressed file: the input, or its copy in the Trash when it was replaced.
    public var originalURL: URL { trashedURL ?? inputURL }

    public var savedBytes: Int64 { max(0, originalSize - compressedSize) }
    public var savedFraction: Double {
        originalSize > 0 ? Double(savedBytes) / Double(originalSize) : 0
    }
}

/// Why a compression could not be undone.
public enum RevertError: LocalizedError, Equatable {
    /// The original was kept, so there is nothing to undo.
    case nothingToRevert
    /// The original is gone, e.g. the Trash was emptied.
    case originalMissing(URL)
    /// Another file now has the original's name.
    case occupied(URL)

    public var errorDescription: String? {
        switch self {
        case .nothingToRevert: "The original was kept, so there is nothing to revert."
        case .originalMissing(let url): "The original “\(url.lastPathComponent)” no longer exists."
        case .occupied(let url): "Another file named “\(url.lastPathComponent)” is in the original’s place."
        }
    }
}

/// Compresses files with any module, and undoes it again. The modules only write the compressed file; this
/// decides whether to keep it and puts it, and the original, where they belong.
public enum Compressor {
    /// Compresses `input` with `settings` and writes the result to `output`, whose extension should be
    /// the one `settings.outputExtension(for:info:)` returns.
    ///
    /// If `output` already exists it is moved to the Trash first; with `replaceOriginal`, so is `input`.
    /// With `keepOriginalIfLarger`, a result that isn't smaller than the input is discarded.
    ///
    /// `progress` is called with the fraction done (0...1, never decreasing). Cancelling the task that
    /// calls this stops compression soon and throws `CompressionError.cancelled`; nothing is written then.
    public static func compress(
        input: URL,
        output: URL,
        settings: any CompressionSettings,
        password: String? = nil,
        keepOriginalIfLarger: Bool = true,
        replaceOriginal: Bool = false,
        progress: ((Double) -> Void)? = nil
    ) throws -> CompressionResult {
        let fm = FileManager.default
        let originalSize = fileSize(input)

        let workDir = try workDirectory(near: output)
        defer { try? fm.removeItem(at: workDir) }
        let tempURL = workDir.appendingPathComponent("out").appendingPathExtension(output.pathExtension)
        var done = 0.0
        let notes = try settings.encode(EncodingJob(input: input, output: tempURL, password: password) { fraction in
            guard fraction > done else { return }
            done = min(fraction, 1)
            progress?(done)
        })
        if Task.isCancelled { throw CompressionError.cancelled }

        let compressedSize = fileSize(tempURL)
        guard compressedSize > 0 else { throw CompressionError.writeFailed }
        if keepOriginalIfLarger && compressedSize >= originalSize {
            return CompressionResult(
                inputURL: input, outputURL: input,
                originalSize: originalSize, compressedSize: originalSize, keptOriginal: true, notes: notes
            )
        }
        let info = try? type(of: settings).inspect(tempURL, password: password)

        var trashedURL: URL?
        if fm.fileExists(atPath: output.path) {
            let trashed = try trash(output)
            if output.standardizedFileURL == input.standardizedFileURL { trashedURL = trashed }
        }
        try fm.moveItem(at: tempURL, to: output)
        if replaceOriginal, output.standardizedFileURL != input.standardizedFileURL, fm.fileExists(atPath: input.path) {
            trashedURL = try trash(input)
        }
        return CompressionResult(
            inputURL: input, outputURL: output,
            originalSize: originalSize, compressedSize: compressedSize, keptOriginal: false,
            trashedURL: trashedURL, outputInfo: info, notes: notes
        )
    }

    /// Undoes a compression: moves the compressed file to the Trash and, when the original was replaced,
    /// puts it back from the Trash where it was. Returns where the compressed file went in the Trash, if
    /// it still existed.
    ///
    /// Checks first that the original can be restored, so that a failure leaves both files as they were.
    @discardableResult
    public static func revert(_ result: CompressionResult) throws -> URL? {
        guard !result.keptOriginal else { throw RevertError.nothingToRevert }
        let fm = FileManager.default
        let input = result.inputURL, output = result.outputURL
        let outputIsInput = output.standardizedFileURL == input.standardizedFileURL
        if let trashed = result.trashedURL {
            guard fm.fileExists(atPath: trashed.path) else { throw RevertError.originalMissing(input) }
            if !outputIsInput, fm.fileExists(atPath: input.path) { throw RevertError.occupied(input) }
            var trashedOutput: URL?
            if fm.fileExists(atPath: output.path) { trashedOutput = try trash(output) }
            try fm.moveItem(at: trashed, to: input)
            return trashedOutput
        } else {
            // Without a copy in the Trash, the original is the input itself, which must not be the output.
            guard !outputIsInput, fm.fileExists(atPath: input.path) else { throw RevertError.originalMissing(input) }
            guard fm.fileExists(atPath: output.path) else { return nil }
            return try trash(output)
        }
    }

    public static func fileSize(_ url: URL) -> Int64 {
        let size = try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber
        return size?.int64Value ?? 0
    }

    private static func workDirectory(near output: URL) throws -> URL {
        let fm = FileManager.default
        #if os(macOS)
        // On the output's volume, so that the result is moved into place rather than copied.
        if let url = try? fm.url(
            for: .itemReplacementDirectory, in: .userDomainMask,
            appropriateFor: output.deletingLastPathComponent(), create: true
        ) { return url }
        #endif
        let url = fm.temporaryDirectory.appendingPathComponent("smol-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Moves a file to the Trash and returns where it went there.
    private static func trash(_ url: URL) throws -> URL? {
        #if os(macOS)
        var trashed: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &trashed)
        return trashed as URL?
        #else
        try FileManager.default.removeItem(at: url)
        return nil
        #endif
    }
}
