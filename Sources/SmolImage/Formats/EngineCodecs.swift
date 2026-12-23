import Foundation
import SmolCore
import SmolImageEngine

/// JPEG with mozjpeg, which finds smaller files at the same quality than other encoders do.
enum JPEGCodec: ImageCodec {
    static func compress(_ data: Data, settings: ImageSettings, progress: (Double) -> Void) throws -> Data {
        try runEngine(smol_image_jpeg, data, settings, progress)
    }
}

/// PNG with fewer colors where that isn't visible, and with libdeflate.
enum PNGCodec: ImageCodec {
    static func compress(_ data: Data, settings: ImageSettings, progress: (Double) -> Void) throws -> Data {
        try runEngine(smol_image_png, data, settings, progress)
    }
}

private typealias Engine = (
    UnsafePointer<UInt8>?, Int, UnsafePointer<SmolImageOptions>?, SmolImageProgress?, UnsafeMutableRawPointer?,
    UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, UnsafeMutablePointer<Int>?
) -> SmolImageStatus

private func runEngine(_ engine: Engine, _ data: Data, _ settings: ImageSettings, _ progress: (Double) -> Void) throws -> Data {
    var options = SmolImageOptions(
        lossy: settings.recompress ? 1 : 0, quality: settings.quality,
        max_size: Int32(settings.recompress ? settings.maxSize ?? 0 : 0), remove_metadata: settings.removeMetadata ? 1 : 0
    )
    var output: UnsafeMutablePointer<UInt8>?
    var size = 0
    let status = withoutActuallyEscaping(progress) { progress in
        var report = progress
        return withUnsafeMutablePointer(to: &report) { context in
            data.withUnsafeBytes { bytes in
                engine(
                    bytes.bindMemory(to: UInt8.self).baseAddress, data.count, &options,
                    { context, fraction in
                        context!.assumingMemoryBound(to: ((Double) -> Void).self).pointee(fraction)
                        return Task.isCancelled ? 1 : 0
                    },
                    context, &output, &size
                )
            }
        }
    }
    switch status {
    case SMOL_IMAGE_OK:
        guard let output else { throw CompressionError.writeFailed }
        return Data(bytesNoCopy: output, count: size, deallocator: .free)
    case SMOL_IMAGE_UNREADABLE: throw CompressionError.cannotOpen(.image)
    case SMOL_IMAGE_UNSUPPORTED: throw CompressionError.unsupported("Animated images aren’t supported.")
    case SMOL_IMAGE_CANCELLED: throw CompressionError.cancelled
    default: throw CompressionError.failed("The image is damaged or too large.")
    }
}
