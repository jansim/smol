import Foundation
import SmolFFmpeg
import XCTest
@testable import SmolCore
@testable import SmolImage
#if canImport(ImageIO)
import ImageIO
import UniformTypeIdentifiers
#endif

/// The images are made, and their pixels read, with ffmpeg.
final class ImageTests: XCTestCase {
    var dir: URL!
    var ffmpeg: FFmpeg!

    override func setUpWithError() throws {
        guard let found = FFmpeg.locate() else { throw XCTSkip("ffmpeg is not installed") }
        ffmpeg = found
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        dir = root.appendingPathComponent(".build/test-fixtures/image-\(name.filter(\.isLetter))", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }

    enum Content: String {
        case photo = "gradients=size=900x600:duration=1:rate=1:seed=3:nb_colors=6,format=yuv444p,noise=alls=9:all_seed=1,format=rgb24"
        case graphics = "smptebars=size=900x600:duration=1:rate=1,format=rgb24"
        case transparent = "gradients=size=600x400:duration=1:rate=1:seed=3:c0=red@0.0:c1=blue@1.0:nb_colors=2,format=rgba"
    }

    func makeImage(named name: String, _ content: Content = .photo, extra: [String] = []) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let args = ["-nostdin", "-v", "error", "-y", "-f", "lavfi", "-i", content.rawValue, "-frames:v", "1"] + extra + ["-update", "1", url.path]
        let result = try FFmpeg.run(ffmpeg.ffmpeg, args)
        XCTAssertEqual(result.status, 0, String(decoding: result.stderr, as: UTF8.self))
        return url
    }

    func compress(_ input: URL, _ settings: ImageSettings, keep: Bool = true) throws -> CompressionResult {
        let info = try ImageSettings.inspect(input, password: nil)
        let output = OutputLocation.default.destination(for: input, pathExtension: settings.outputExtension(for: input, info: info))
        return try Compressor.compress(input: input, output: output, settings: settings, keepOriginalIfLarger: keep)
    }

    func pixels(_ url: URL, format: String = "rgba") throws -> Data {
        try FFmpeg.run(ffmpeg.ffmpeg, ["-nostdin", "-v", "error", "-i", url.path, "-f", "rawvideo", "-pix_fmt", format, "-"]).stdout
    }

    func size(_ url: URL) throws -> [Int?] {
        let size = try ffmpeg.probe(url, as: .image).displaySize
        return [size?.width, size?.height]
    }

    /// How far samples are off on average, of 255.
    func difference(_ a: Data, _ b: Data) -> Double {
        XCTAssertEqual(a.count, b.count)
        return zip(a, b).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(max(1, a.count))
    }

    func testCompressesJPEG() throws {
        let input = try makeImage(named: "photo.JPG", extra: ["-q:v", "1"])
        let result = try compress(input, .preset(.medium))
        XCTAssertEqual(result.outputURL.lastPathComponent, "photo-compressed.JPG")
        XCTAssertLessThan(result.compressedSize, result.originalSize / 2)
        XCTAssertLessThan(difference(try pixels(input), try pixels(result.outputURL)), 6)
    }

    func testCompressesPNG() throws {
        let input = try makeImage(named: "graphics.png", .graphics, extra: ["-compression_level", "1"])
        let result = try compress(input, .preset(.medium))
        XCTAssertLessThan(result.compressedSize, result.originalSize)
        XCTAssertEqual(try pixels(input), try pixels(result.outputURL), "few colors fit into a palette exactly")
    }

    func testReducesColorsOfPNG() throws {
        let input = try makeImage(named: "photo.png")
        let result = try compress(input, ImageSettings(quality: 0.5))
        XCTAssertLessThan(result.compressedSize, result.originalSize / 2)
        XCTAssertLessThan(difference(try pixels(input), try pixels(result.outputURL)), 14)
    }

    func testStrongerLevelsProduceSmallerFiles() throws {
        for name in ["photo.jpg", "photo.png"] {
            let input = try makeImage(named: name, extra: ["-q:v", "1"])
            let sizes = try CompressionLevel.allCases.map { try compress(input, .preset($0)).compressedSize }
            XCTAssertEqual(sizes, sizes.sorted(by: >), name)
        }
    }

    func testLosslessKeepsEveryPixel() throws {
        for (name, content, format) in [
            ("photo.jpg", Content.photo, "yuvj444p"), ("photo.png", .photo, "rgb24"), ("graphics.png", .graphics, "rgb24"),
            ("transparent.png", .transparent, "rgba"), ("gray.png", .photo, "gray"), ("grayalpha.png", .transparent, "ya8"),
            ("palette.png", .graphics, "pal8"), ("bits.png", .graphics, "monob"), ("deep.png", .photo, "rgb48be"),
            ("deepgray.png", .photo, "gray16be"), ("deepalpha.png", .transparent, "rgba64be"),
        ] {
            let input = try makeImage(named: name, content, extra: ["-pix_fmt", format])
            let result = try compress(input, .preset(.lossless), keep: false)
            // ffmpeg rounds differently when it turns 8-bit samples of different kinds into 16-bit ones.
            let samples = format.contains("48") || format.contains("16") || format.contains("64") ? "rgba64be" : "rgba"
            XCTAssertEqual(try pixels(input, format: samples), try pixels(result.outputURL, format: samples), name)
        }
    }

    func testDeinterlaces() throws {
        let input = try makeImage(named: "plain.png", .graphics)
        let interlaced = dir.appendingPathComponent("interlaced.png")
        let made = try FFmpeg.run(ffmpeg.ffmpeg, ["-nostdin", "-v", "error", "-i", input.path, "-flags", "+ildct", interlaced.path])
        XCTAssertEqual(made.status, 0)
        XCTAssertEqual(try Data(contentsOf: interlaced)[28], 1, "the fixture is interlaced")
        let result = try compress(interlaced, .preset(.lossless), keep: false)
        XCTAssertEqual(try Data(contentsOf: result.outputURL)[28], 0)
        XCTAssertEqual(try pixels(input), try pixels(result.outputURL))
    }

    func testLimitsTheLongerSide() throws {
        let settings = ImageSettings(maxSize: 300)
        for name in ["photo.jpg", "photo.png"] {
            XCTAssertEqual(try size(try compress(try makeImage(named: name), settings).outputURL), [300, 200])
        }
        let small = try compress(try makeImage(named: "small.png", .transparent), ImageSettings(maxSize: 5000), keep: false)
        XCTAssertEqual(try size(small.outputURL), [600, 400], "never scaled up")
    }

    func testOutputFormats() {
        func ext(_ name: String, _ settings: ImageSettings, transparent: Bool = false) -> String {
            var info = MediaInfo(summary: "")
            info.hasTransparency = transparent
            return settings.outputExtension(for: URL(fileURLWithPath: "/" + name), info: info)
        }
        let same = ImageSettings()
        XCTAssertEqual(["a.jpeg", "a.PNG", "a.heic", "a.webp", "a.tiff"].map { ext($0, same) }, ["jpeg", "PNG", "heic", "jpg", "jpg"])
        XCTAssertEqual(ext("a.webp", same, transparent: true), "png", "JPEG has no transparency")
        XCTAssertEqual(ext("a.tiff", .preset(.lossless)), "png")
        XCTAssertEqual(ext("a.png", ImageSettings(format: .jpeg)), "jpg")
        XCTAssertEqual(ext("a.png", ImageSettings(format: .jpeg), transparent: true), "PNG".lowercased())
        XCTAssertEqual(ext("a.jpg", ImageSettings(format: .heic)), "heic")
    }

    func testRejectsAnimationsAndDamagedFiles() throws {
        let animated = dir.appendingPathComponent("animated.png")
        let made = try FFmpeg.run(ffmpeg.ffmpeg, [
            "-nostdin", "-v", "error", "-f", "lavfi", "-i", "testsrc2=size=100x100:rate=5:duration=1", "-f", "apng", animated.path,
        ])
        XCTAssertEqual(made.status, 0)
        XCTAssertThrowsError(try compress(animated, .preset(.medium))) {
            guard case .unsupported = $0 as? CompressionError else { return XCTFail("\($0)") }
        }
        let whole = try Data(contentsOf: try makeImage(named: "photo.png"))
        let damaged = dir.appendingPathComponent("damaged.png")
        try whole.prefix(whole.count / 2).write(to: damaged)
        XCTAssertThrowsError(try Compressor.compress(
            input: damaged, output: dir.appendingPathComponent("out.png"), settings: ImageSettings.preset(.medium)
        ))
    }

    // MARK: With macOS's ImageIO

    #if canImport(ImageIO)
    func properties(_ url: URL) throws -> [CFString: Any] {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    /// Writes an image in another format, with a location, a camera and an orientation.
    func convert(_ input: URL, to type: UTType, named name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(input as CFURL, nil))
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil), "\(type)")
        let extra: [CFString: Any] = [
            kCGImagePropertyOrientation: 6, kCGImageDestinationLossyCompressionQuality: 0.95,
            kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 48.1, kCGImagePropertyGPSLatitudeRef: "N"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "SecretCam", kCGImagePropertyTIFFOrientation: 6],
        ]
        CGImageDestinationAddImageFromSource(destination, source, 0, extra as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    func testMetadata() throws {
        let photo = try makeImage(named: "photo.png")
        for (type, name) in [(UTType.jpeg, "camera.jpg"), (.heic, "camera.heic")] {
            let input = try convert(photo, to: type, named: name)
            XCTAssertNotNil(try properties(input)[kCGImagePropertyGPSDictionary], name)

            let kept = try properties(try compress(input, ImageSettings(quality: 0.5)).outputURL)
            XCTAssertNotNil(kept[kCGImagePropertyGPSDictionary], "\(name): metadata is kept by default")
            XCTAssertEqual(kept[kCGImagePropertyOrientation] as? Int, 6, name)

            for settings in [ImageSettings(quality: 0.5, removeMetadata: true), ImageSettings(recompress: false, removeMetadata: true)] {
                let removed = try properties(try compress(input, settings, keep: false).outputURL)
                XCTAssertNil(removed[kCGImagePropertyGPSDictionary], "\(name), \(settings.summary)")
                XCTAssertNil((removed[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel], name)
                XCTAssertEqual(removed[kCGImagePropertyOrientation] as? Int, 6, "\(name), \(settings.summary): still upright")
            }
        }
    }

    func testConvertsOtherFormats() throws {
        let photo = try makeImage(named: "photo.png")
        let tiff = try convert(photo, to: .tiff, named: "scan.tiff")
        let result = try compress(tiff, .preset(.medium))
        XCTAssertEqual(result.outputURL.pathExtension, "jpg")
        XCTAssertEqual(ImageFormat(of: try Data(contentsOf: result.outputURL)), .jpeg)
        XCTAssertLessThan(result.compressedSize, result.originalSize / 4)

        let heic = try compress(photo, ImageSettings(quality: 0.5, maxSize: 600, format: .heic))
        XCTAssertEqual(ImageFormat(of: try Data(contentsOf: heic.outputURL)), .heic)
        XCTAssertEqual(try ImageSettings.inspect(heic.outputURL, password: nil).summary, "600×400 · HEIC")

        let transparent = try convert(try makeImage(named: "clear.png", .transparent), to: .tiff, named: "clear.tiff")
        XCTAssertTrue(try ImageSettings.inspect(transparent, password: nil).hasTransparency)
        XCTAssertEqual(try compress(transparent, .preset(.medium)).outputURL.pathExtension, "png")
    }
    #endif
}
