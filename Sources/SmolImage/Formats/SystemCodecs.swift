import Foundation
import SmolCore
#if canImport(ImageIO)
import ImageIO
import UniformTypeIdentifiers
#endif

// What macOS's ImageIO does; on other systems, these formats aren't available.

/// HEIC, from any format macOS reads.
enum HEICCodec: ImageCodec {
    static func compress(_ data: Data, settings: ImageSettings, progress: (Double) -> Void) throws -> Data {
        #if canImport(ImageIO)
        let source = try ImageConverter.open(data)
        progress(0.1)
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.heic.identifier as CFString, 1, nil) else {
            throw CompressionError.unsupported("This Mac can’t write HEIC images.")
        }
        if !settings.recompress {
            // Copies the picture as it is; only metadata can go.
            guard settings.removeMetadata else { return data }
            let kept = CGImageMetadataCreateMutable()
            if let orientation = ImageConverter.orientation(source) {
                CGImageMetadataSetValueWithPath(kept, nil, "tiff:Orientation" as CFString, "\(orientation)" as CFString)
            }
            let options: [CFString: Any] = [kCGImageDestinationMetadata: kept, kCGImageDestinationMergeMetadata: false]
            guard CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, nil) else {
                throw CompressionError.writeFailed
            }
            return output as Data
        }
        var options: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: settings.quality,
            // What makes HDR photos bright on displays that can show it.
            kCGImageDestinationPreserveGainMap: true,
        ]
        if let size = settings.maxSize { options[kCGImageDestinationImageMaxPixelSize] = size }
        if settings.removeMetadata { options.merge(ImageConverter.withoutMetadata) { a, _ in a } }
        CGImageDestinationAddImageFromSource(destination, source, 0, options as CFDictionary)
        if Task.isCancelled { throw CompressionError.cancelled }
        guard CGImageDestinationFinalize(destination) else { throw CompressionError.writeFailed }
        return output as Data
        #else
        throw CompressionError.unsupported("HEIC images need macOS.")
        #endif
    }
}

/// Turns images of other formats into JPEG or PNG at the best quality, for the engine to compress.
enum ImageConverter {
    static func convert(_ data: Data, to format: ImageFormat) throws -> Data {
        #if canImport(ImageIO)
        let source = try open(data)
        let output = NSMutableData()
        let type: UTType = format == .jpeg ? .jpeg : .png
        guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil) else {
            throw CompressionError.writeFailed
        }
        CGImageDestinationAddImageFromSource(destination, source, 0, [kCGImageDestinationLossyCompressionQuality: 1] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CompressionError.writeFailed }
        return output as Data
        #else
        throw CompressionError.unsupported("Converting images needs macOS.")
        #endif
    }

    #if canImport(ImageIO)
    /// Opens an image, unless it has several pictures, of which only the first would be left.
    static func open(_ data: Data) throws -> CGImageSource {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else {
            throw CompressionError.cannotOpen(.image)
        }
        guard CGImageSourceGetCount(source) == 1 else {
            throw CompressionError.unsupported("Images with several pages or frames aren’t supported.")
        }
        return source
    }

    static func orientation(_ source: CGImageSource) -> Int? {
        (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])?[kCGImagePropertyOrientation] as? Int
    }

    /// Drops the metadata of an image that is written. The orientation, which is among the TIFF properties,
    /// has to stay.
    static let withoutMetadata: [CFString: Any] = {
        let groups = [
            kCGImagePropertyExifDictionary, kCGImagePropertyExifAuxDictionary, kCGImagePropertyGPSDictionary,
            kCGImagePropertyIPTCDictionary, kCGImagePropertyMakerAppleDictionary,
        ]
        let camera = [
            kCGImagePropertyTIFFMake, kCGImagePropertyTIFFModel, kCGImagePropertyTIFFSoftware, kCGImagePropertyTIFFDateTime,
            kCGImagePropertyTIFFArtist, kCGImagePropertyTIFFCopyright, kCGImagePropertyTIFFHostComputer,
            kCGImagePropertyTIFFImageDescription,
        ]
        func none(_ keys: [CFString]) -> [CFString: Any] { Dictionary(uniqueKeysWithValues: keys.map { ($0, kCFNull as Any) }) }
        return none(groups).merging([kCGImagePropertyTIFFDictionary: none(camera)]) { a, _ in a }
    }()
    #endif
}
