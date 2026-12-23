import Foundation
import SmolCore
import SmolPDFEngine
#if canImport(PDFKit)
import PDFKit
#endif

extension PDFSettings {
    public static let kind = MediaKind.pdf
    public static let fileExtensions: Set<String> = ["pdf"]
    public static let contentTypes = ["com.adobe.pdf"]
    /// Each file uses all cores for its images, but files with few images mostly use one, so a few at once
    /// keep the cores busy.
    public static let concurrentFiles = max(1, min(3, ProcessInfo.processInfo.activeProcessorCount / 2))

    public static func inspect(_ url: URL, password: String?) throws -> MediaInfo {
        #if canImport(PDFKit)
        guard let document = PDFDocument(url: url) else { throw CompressionError.cannotOpen(.pdf) }
        if document.isLocked {
            guard let password else {
                var info = MediaInfo(summary: "Password protected")
                info.isLocked = true
                return info
            }
            guard document.unlock(withPassword: password) else { throw CompressionError.wrongPassword }
        }
        let pages = document.pageCount == 1 ? "1 page" : "\(document.pageCount) pages"
        var info = MediaInfo(summary: pages, detail: pages)
        if let page = document.page(at: 0) {
            let size = page.bounds(for: .cropBox).size, isTurned = page.rotation % 180 != 0
            info.width = Int((isTurned ? size.height : size.width).rounded())
            info.height = Int((isTurned ? size.width : size.height).rounded())
        }
        return info
        #else
        guard let file = try? FileHandle(forReadingFrom: url), let start = try? file.read(upToCount: 1024),
              String(decoding: start, as: UTF8.self).contains("%PDF-") else { throw CompressionError.cannotOpen(.pdf) }
        return MediaInfo(summary: "PDF")
        #endif
    }

    public func outputExtension(for input: URL, info: MediaInfo?) -> String { "pdf" }

    /// Passes the engine's progress callbacks on.
    private final class ProgressRelay {
        let report: (Double) -> Void
        init(_ report: @escaping (Double) -> Void) { self.report = report }
    }

    /// The engine re-encodes each image in the format that suits it best, keeps text and vector graphics
    /// intact, and cleans up the file structure. Encryption is kept.
    public func encode(_ job: EncodingJob) throws -> String? {
        var options = SmolOptions()
        smol_default_options(&options)
        options.lossy_images = compressImages ? 1 : 0
        options.jpeg_quality = imageQuality
        options.max_resolution = Int32(compressImages ? maxResolution ?? 0 : 0)
        options.grayscale = grayscale ? 1 : 0
        options.monochrome_scans = monochromeScans ? 1 : 0
        options.remove_metadata = removeMetadata ? 1 : 0
        options.remove_editing_data = removeEditingData ? 1 : 0
        options.remove_annotations = removeAnnotations ? 1 : 0
        options.remove_bookmarks = removeBookmarks ? 1 : 0
        options.remove_attachments = removeAttachments ? 1 : 0
        options.remove_javascript = removeJavaScript ? 1 : 0

        var stats = SmolStats()
        let messageSize = 1024
        var message = [CChar](repeating: 0, count: messageSize)
        let relay = ProgressRelay(job.progress)
        let status = withExtendedLifetime(relay) {
            job.input.withUnsafeFileSystemRepresentation { inputPath in
                job.output.withUnsafeFileSystemRepresentation { outputPath in
                    Self.withOptionalCString(job.password) { passwordPath in
                        smol_compress(
                            inputPath, outputPath, passwordPath, &options,
                            { context, fraction in
                                Unmanaged<ProgressRelay>.fromOpaque(context!).takeUnretainedValue().report(fraction)
                                return Task.isCancelled ? 1 : 0
                            },
                            Unmanaged.passUnretained(relay).toOpaque(), &stats, &message, messageSize
                        )
                    }
                }
            }
        }
        switch status {
        case SMOL_OK:
            var notes = "\(stats.images_changed) of \(stats.images) images re-encoded"
            if stats.images_downsampled > 0 { notes += ", \(stats.images_downsampled) downsampled" }
            if stats.streams_recompressed > 0 { notes += "; \(stats.streams_recompressed) other streams recompressed" }
            if stats.duplicates_removed > 0 { notes += "; \(stats.duplicates_removed) duplicates removed" }
            return notes
        case SMOL_ERROR_PASSWORD_REQUIRED: throw CompressionError.passwordRequired
        case SMOL_ERROR_WRONG_PASSWORD: throw CompressionError.wrongPassword
        case SMOL_ERROR_OPEN: throw CompressionError.cannotOpen(.pdf)
        case SMOL_ERROR_WRITE: throw CompressionError.writeFailed
        case SMOL_CANCELLED: throw CompressionError.cancelled
        default: throw CompressionError.failed(String(cString: message))
        }
    }

    private static func withOptionalCString<R>(_ string: String?, _ body: (UnsafePointer<CChar>?) -> R) -> R {
        guard let string else { return body(nil) }
        return string.withCString(body)
    }
}
