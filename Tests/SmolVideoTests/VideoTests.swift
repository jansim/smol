import Foundation
import XCTest
@testable import SmolCore
@testable import SmolFFmpeg
@testable import SmolVideo

final class VideoTests: XCTestCase {
    var dir: URL!
    var ffmpeg: FFmpeg!

    override func setUpWithError() throws {
        guard let found = FFmpeg.locate() else { throw XCTSkip("ffmpeg is not installed") }
        ffmpeg = found
        // Keep fixtures inside the (git-ignored) build folder of the repo.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        dir = root.appendingPathComponent(".build/test-fixtures/\(name.filter(\.isLetter))", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }

    /// A test video: moving test patterns with a tone, encoded at a needlessly high quality.
    func makeVideo(
        named name: String, width: Int = 1280, height: Int = 720, fps: Int = 30, seconds: Double = 3,
        audio: Bool = true, extra: [String] = []
    ) throws -> URL {
        let url = dir.appendingPathComponent(name)
        var args = ["-nostdin", "-v", "error", "-y",
                    "-f", "lavfi", "-i", "testsrc2=size=\(width)x\(height):rate=\(fps):duration=\(seconds)"]
        if audio { args += ["-f", "lavfi", "-i", "sine=frequency=440:duration=\(seconds)"] }
        args += ["-c:v", "libx264", "-crf", "8", "-pix_fmt", "yuv420p"]
        if audio { args += ["-c:a", "aac", "-b:a", "320k"] }
        args += extra + [url.path]
        let result = try FFmpeg.run(ffmpeg.ffmpeg, args)
        XCTAssertEqual(result.status, 0, String(decoding: result.stderr, as: UTF8.self))
        return url
    }

    func compress(_ input: URL, _ settings: VideoSettings, keep: Bool = true, progress: ((Double) -> Void)? = nil) throws -> CompressionResult {
        let output = OutputLocation.default.destination(
            for: input, pathExtension: settings.outputExtension(for: input, info: nil)
        )
        return try Compressor.compress(input: input, output: output, settings: settings, keepOriginalIfLarger: keep, progress: progress)
    }

    func testCompressesVideo() throws {
        let input = try makeVideo(named: "clip.mp4", width: 1920, height: 1080)
        let result = try compress(input, .preset(.medium))

        XCTAssertFalse(result.keptOriginal)
        XCTAssertEqual(result.outputURL.lastPathComponent, "clip-compressed.mp4")
        XCTAssertLessThan(result.compressedSize, result.originalSize / 2)
        let info = try ffmpeg.probe(result.outputURL, as: .video)
        XCTAssertEqual(info.video?.codec, "h264")
        XCTAssertEqual(info.displaySize?.width, 1920)
        XCTAssertEqual(info.audio.count, 1)
        XCTAssertEqual(info.duration ?? 0, 3, accuracy: 0.2)
    }

    func testStrongerProfilesProduceSmallerFiles() throws {
        let input = try makeVideo(named: "clip.mp4")
        let low = try compress(input, .preset(.low))
        let high = try compress(input, .preset(.high))
        let max = try compress(input, .preset(.maximum))
        XCTAssertLessThan(high.compressedSize, low.compressedSize)
        XCTAssertLessThan(max.compressedSize, high.compressedSize)
        let info = try ffmpeg.probe(max.outputURL, as: .video)
        XCTAssertEqual(info.video?.codec, "hevc")
        XCTAssertEqual(info.displaySize?.height, 480)
    }

    func testLimitsTheShorterSide() throws {
        var settings = VideoSettings.preset(.medium)
        settings.maxResolution = 360

        let landscape = try compress(try makeVideo(named: "wide.mp4", width: 1280, height: 720, audio: false), settings)
        let wide = try XCTUnwrap(try ffmpeg.probe(landscape.outputURL, as: .video).displaySize)
        XCTAssertEqual(wide.height, 360)
        XCTAssertEqual(wide.width, 640)

        let portrait = try compress(try makeVideo(named: "tall.mp4", width: 720, height: 1280, audio: false), settings)
        let tall = try XCTUnwrap(try ffmpeg.probe(portrait.outputURL, as: .video).displaySize)
        XCTAssertEqual(tall.width, 360)
        XCTAssertEqual(tall.height, 640)

        // Small videos are never scaled up; odd sizes become even, which 4:2:0 video needs.
        let small = try compress(try makeVideo(named: "small.mp4", width: 321, height: 241, audio: false, extra: ["-pix_fmt", "yuv444p"]), settings, keep: false)
        let size = try XCTUnwrap(try ffmpeg.probe(small.outputURL, as: .video).displaySize)
        XCTAssertEqual(size.width, 320)
        XCTAssertEqual(size.height, 240)
    }

    func testRotatedVideosAreLimitedAsShown() throws {
        // Stored landscape, shown portrait, like videos filmed with a phone held upright.
        let stored = try makeVideo(named: "stored.mov", width: 1280, height: 720, audio: false)
        let input = dir.appendingPathComponent("phone.mov")
        let rotated = try FFmpeg.run(ffmpeg.ffmpeg, ["-nostdin", "-v", "error", "-display_rotation", "90", "-i", stored.path, "-c", "copy", input.path])
        XCTAssertEqual(rotated.status, 0)
        XCTAssertEqual(try ffmpeg.probe(input, as: .video).displaySize?.width, 720)
        var settings = VideoSettings.preset(.medium)
        settings.maxResolution = 360
        let result = try compress(input, settings)
        XCTAssertEqual(result.outputURL.pathExtension, "mov", "QuickTime movies stay QuickTime movies")
        let size = try XCTUnwrap(try ffmpeg.probe(result.outputURL, as: .video).displaySize)
        XCTAssertEqual(size.width, 360)
        XCTAssertEqual(size.height, 640)
    }

    func testLimitsFrameRate() throws {
        var settings = VideoSettings.preset(.medium)
        settings.maxFrameRate = 30
        let result = try compress(try makeVideo(named: "fast.mp4", width: 640, height: 360, fps: 60), settings)
        XCTAssertEqual(try ffmpeg.probe(result.outputURL, as: .video).video?.frameRate ?? 0, 30, accuracy: 0.5)
    }

    func testAudioIsReencodedOnlyWhenLarger() throws {
        let input = try makeVideo(named: "clip.mp4", width: 640, height: 360)
        var settings = VideoSettings.preset(.medium)
        settings.audioBitrate = 64
        let info = try ffmpeg.probe(input, as: .video)
        let reencoded = try VideoArguments.arguments(input: input, output: dir.appendingPathComponent("o.mp4"), info: info, settings: settings)
        XCTAssertTrue(reencoded.joined(separator: " ").contains("-c:a:0 aac -b:a:0 64k"))
        settings.audioBitrate = 512
        let copied = try VideoArguments.arguments(input: input, output: dir.appendingPathComponent("o.mp4"), info: info, settings: settings)
        XCTAssertTrue(copied.joined(separator: " ").contains("-c:a:0 copy"), "AAC at a lower bitrate is kept as it is")
    }

    func testRemovesAudioAndMetadata() throws {
        let input = try makeVideo(named: "clip.mp4", width: 640, height: 360, extra: ["-metadata", "title=Secret Title"])
        XCTAssertEqual(try ffmpeg.probe(input, as: .video).tags["title"], "Secret Title")

        let kept = try compress(input, .preset(.medium))
        XCTAssertEqual(try ffmpeg.probe(kept.outputURL, as: .video).tags["title"], "Secret Title", "metadata is kept by default")

        var settings = VideoSettings.preset(.medium)
        settings.removeAudio = true
        settings.removeMetadata = true
        let result = try compress(input, settings)
        let info = try ffmpeg.probe(result.outputURL, as: .video)
        XCTAssertNil(info.tags["title"])
        XCTAssertTrue(info.audio.isEmpty)
        XCTAssertNotNil(info.video)
    }

    func testLosslessCopiesStreams() throws {
        // A fixture with lots of metadata, which lossless can drop.
        let input = try makeVideo(named: "clip.mkv", width: 640, height: 360, extra: ["-metadata", "comment=" + String(repeating: "x", count: 50_000)])
        var settings = VideoSettings.preset(.lossless)
        settings.removeMetadata = true
        let result = try compress(input, settings)
        XCTAssertFalse(result.keptOriginal)
        XCTAssertEqual(result.outputURL.pathExtension, "mkv", "copied streams keep their container")
        let before = try ffmpeg.probe(input, as: .video), after = try ffmpeg.probe(result.outputURL, as: .video)
        XCTAssertEqual(after.video?.codec, before.video?.codec)
        XCTAssertEqual(after.displaySize?.width, before.displaySize?.width)
        XCTAssertEqual(after.audio.count, 1)
        XCTAssertNil(after.tags["comment"])
    }

    /// Recent iPhones record spatial audio (Apple's APAC), which ffmpeg can't decode, next to a stereo AAC
    /// track. Such tracks are left out instead of failing; here ALAC stands in for APAC.
    func testLeavesOutAudioFFmpegCannotDecode() throws {
        let input = dir.appendingPathComponent("iphone.mov")
        let made = try FFmpeg.run(ffmpeg.ffmpeg, [
            "-nostdin", "-v", "error", "-y",
            "-f", "lavfi", "-i", "testsrc2=size=640x360:rate=30:duration=2",
            "-f", "lavfi", "-i", "sine=frequency=440:duration=2",
            "-map", "0", "-map", "1", "-map", "1",
            "-c:v", "libx264", "-crf", "8", "-pix_fmt", "yuv420p", "-c:a:0", "alac", "-c:a:1", "aac", input.path,
        ])
        XCTAssertEqual(made.status, 0, String(decoding: made.stderr, as: UTF8.self))
        let info = try ffmpeg.probe(input, as: .video)
        XCTAssertEqual(info.audio.map(\.codec), ["alac", "aac"])
        var decodable = try XCTUnwrap(ffmpeg.decodableCodecs())
        XCTAssertTrue(decodable.isSuperset(of: ["h264", "aac", "alac"]))
        decodable.remove("alac")

        for level in [CompressionLevel.medium, .lossless] {
            let output = dir.appendingPathComponent("out-\(level).mov")
            let arguments = try VideoArguments.arguments(
                input: input, output: output, info: info, settings: .preset(level), decodableCodecs: decodable
            )
            let result = try FFmpeg.run(ffmpeg.ffmpeg, arguments)
            XCTAssertEqual(result.status, 0, String(decoding: result.stderr, as: UTF8.self))
            XCTAssertEqual(try ffmpeg.probe(output, as: .video).audio.map(\.codec), ["aac"], level.name)
        }
    }

    func testParsesDecodableCodecs() {
        let text = """
        Codecs:
         D..... = Decoding supported
         .E.... = Encoding supported
         -------
         D.VI.S h264                 H.264 / AVC (decoders: h264 h264_videotoolbox)
         DEAIL. aac                  AAC (Advanced Audio Coding)
         ..A... apple_apac           Apple Positional Audio Codec
        """
        XCTAssertEqual(FFmpeg.parseDecodableCodecs(text), ["h264", "aac"])
    }

    func testConvertsOtherContainersToMP4() throws {
        let input = try makeVideo(named: "clip.mkv", width: 640, height: 360)
        XCTAssertEqual(VideoSettings.preset(.medium).outputExtension(for: input, info: nil), "mp4")
        let result = try compress(input, .preset(.high))
        XCTAssertEqual(result.outputURL.lastPathComponent, "clip-compressed.mp4")
        XCTAssertTrue(try ffmpeg.probe(result.outputURL, as: .video).formatName.contains("mp4"))
    }

    func testKeepsOriginalWhenNotSmaller() throws {
        let input = try makeVideo(named: "clip.mp4", width: 640, height: 360)
        let small = try compress(input, .preset(.maximum))
        // Compressing the already-compressed file at a higher quality can't make it smaller.
        let result = try compress(small.outputURL, .preset(.low))
        XCTAssertTrue(result.keptOriginal)
        XCTAssertEqual(result.outputURL, small.outputURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("clip-compressed-compressed.mp4").path))
    }

    func testReplaceOriginalWithAnotherContainer() throws {
        let input = try makeVideo(named: "clip.mkv", width: 640, height: 360)
        let output = OutputLocation.replaceOriginal.destination(for: input, pathExtension: "mp4")
        XCTAssertEqual(output.lastPathComponent, "clip.mp4")
        let result = try Compressor.compress(input: input, output: output, settings: VideoSettings.preset(.high), replaceOriginal: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: input.path), "the original is gone")
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.outputURL.path))
        if let trashed = result.trashedURL {
            XCTAssertTrue(FileManager.default.fileExists(atPath: trashed.path))
            try? FileManager.default.removeItem(at: trashed)
        }
    }

    func testRevertTrashesTheCompressedFile() throws {
        let input = try makeVideo(named: "clip.mp4", width: 640, height: 360)
        let result = try compress(input, .preset(.high))
        let trashed = try Compressor.revert(result)
        defer { trashed.map { try? FileManager.default.removeItem(at: $0) } }
        XCTAssertTrue(FileManager.default.fileExists(atPath: input.path), "the original stays")
        XCTAssertFalse(FileManager.default.fileExists(atPath: result.outputURL.path), "the compressed file is gone")
    }

    func testRevertRestoresAReplacedOriginal() throws {
        let input = try makeVideo(named: "clip.mp4", width: 640, height: 360)
        let original = try Data(contentsOf: input)
        let output = OutputLocation.replaceOriginal.destination(for: input)
        XCTAssertEqual(output, input)
        let result = try Compressor.compress(input: input, output: output, settings: VideoSettings.preset(.high), replaceOriginal: true)
        guard let trashedOriginal = result.trashedURL else { throw XCTSkip("no Trash to restore the original from") }
        let trashed = try Compressor.revert(result)
        defer { trashed.map { try? FileManager.default.removeItem(at: $0) } }
        XCTAssertEqual(try Data(contentsOf: input), original, "the original is back in its place")
        XCTAssertFalse(FileManager.default.fileExists(atPath: trashedOriginal.path), "and no longer in the Trash")
    }

    func testRevertRestoresAnOriginalReplacedByAnotherContainer() throws {
        let input = try makeVideo(named: "clip.mkv", width: 640, height: 360)
        let output = OutputLocation.replaceOriginal.destination(for: input, pathExtension: "mp4")
        let result = try Compressor.compress(input: input, output: output, settings: VideoSettings.preset(.high), replaceOriginal: true)
        guard result.trashedURL != nil else { throw XCTSkip("no Trash to restore the original from") }
        let trashed = try Compressor.revert(result)
        defer { trashed.map { try? FileManager.default.removeItem(at: $0) } }
        XCTAssertTrue(FileManager.default.fileExists(atPath: input.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    func testRevertLeavesFilesAloneWhenTheOriginalIsGone() throws {
        let input = try makeVideo(named: "clip.mp4", width: 640, height: 360)
        let result = try compress(input, .preset(.high))
        try FileManager.default.removeItem(at: input)
        XCTAssertThrowsError(try Compressor.revert(result)) {
            XCTAssertEqual($0 as? RevertError, .originalMissing(input))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.outputURL.path), "the compressed file is kept")
    }

    func testRevertWithNothingToRevert() {
        let url = dir.appendingPathComponent("clip.mp4")
        let result = CompressionResult(inputURL: url, outputURL: url, originalSize: 1, compressedSize: 1, keptOriginal: true)
        XCTAssertThrowsError(try Compressor.revert(result)) {
            XCTAssertEqual($0 as? RevertError, .nothingToRevert)
        }
    }

    func testFailsOnFilesThatAreNotVideos() throws {
        let text = dir.appendingPathComponent("notes.mp4")
        try Data("not a video".utf8).write(to: text)
        XCTAssertThrowsError(try compress(text, .preset(.medium))) {
            XCTAssertEqual($0 as? CompressionError, .cannotOpen(.video))
        }
        let audio = dir.appendingPathComponent("tone.m4a")
        let made = try FFmpeg.run(ffmpeg.ffmpeg, ["-nostdin", "-v", "error", "-f", "lavfi", "-i", "sine=duration=1", audio.path])
        XCTAssertEqual(made.status, 0)
        XCTAssertThrowsError(try compress(audio, .preset(.medium))) {
            XCTAssertEqual($0 as? CompressionError, .nothingToCompress(.video))
        }
    }

    func testReportsProgress() throws {
        let input = try makeVideo(named: "clip.mp4", width: 640, height: 360, seconds: 6)
        var reported: [Double] = []
        _ = try compress(input, .preset(.medium)) { reported.append($0) }
        XCTAssertFalse(reported.isEmpty)
        XCTAssertEqual(reported, reported.sorted(), "progress never goes back")
        XCTAssertGreaterThan(reported.last ?? 0, 0.9)
    }

    func testCancellingStopsCompression() async throws {
        let input = try makeVideo(named: "long.mp4", width: 1280, height: 720, seconds: 20, audio: false)
        let output = dir.appendingPathComponent("out.mp4")
        var settings = VideoSettings.preset(.low)
        settings.codec = .hevc
        let task = Task.detached {
            try Compressor.compress(input: input, output: output, settings: settings)
        }
        try await Task.sleep(nanoseconds: 1_000_000_000)
        task.cancel()
        let start = Date()
        do {
            _ = try await task.value
            XCTFail("compression should have been cancelled")
        } catch {
            XCTAssertEqual(error as? CompressionError, .cancelled)
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 5, "stops soon")
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    func testProbe() throws {
        let input = try makeVideo(named: "clip.mov", width: 640, height: 360, fps: 25, seconds: 2)
        let info = try ffmpeg.probe(input, as: .video)
        XCTAssertEqual(info.videoSummary, "640×360 · H.264 · 25 fps · 0:02")
        XCTAssertEqual(MediaInfo.formatDuration(3725), "1:02:05")
    }

    /// More files than there are threads for tasks, which all wait for ffprobe at once.
    func testProbesManyFilesAtOnce() async throws {
        let input = try makeVideo(named: "clip.mp4", width: 320, height: 240, seconds: 1)
        let ffmpeg = try XCTUnwrap(self.ffmpeg)
        let probed = expectation(description: "All files were probed")
        Task.detached {
            await withTaskGroup(of: Void.self) { group in
                for _ in 0..<(ProcessInfo.processInfo.activeProcessorCount * 3) {
                    group.addTask { _ = try? ffmpeg.probe(input, as: .video) }
                }
            }
            probed.fulfill()
        }
        await fulfillment(of: [probed], timeout: 30)
    }

    func testFrameGrab() throws {
        let input = try makeVideo(named: "clip.mp4", width: 1280, height: 720, seconds: 1)
        let png = try XCTUnwrap(ffmpeg.frame(of: input, duration: 1, maxSize: 200))
        XCTAssertEqual(Array(png.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
    }

    func testDecodesSettingsSavedBeforeNewOnes() throws {
        let settings = try JSONDecoder().decode(VideoSettings.self, from: Data(#"{"quality":0.4}"#.utf8))
        XCTAssertEqual(settings.quality, 0.4)
        XCTAssertEqual(settings.codec, .h264)
        XCTAssertNil(settings.maxResolution)
        XCTAssertFalse(settings.removeAudio)
    }

    func testSettings() {
        XCTAssertEqual(VideoSettings.preset(.lossless).summary, "Lossless")
        XCTAssertEqual(VideoSettings.preset(.high).summary, "720p · HEVC 50% · 30 fps · Audio 96 kbit/s · No metadata")
        XCTAssertLessThan(VideoArguments.crf(for: .preset(.low)), VideoArguments.crf(for: .preset(.medium)))
        XCTAssertLessThan(VideoArguments.hardwareQuality(for: .preset(.maximum)), VideoArguments.hardwareQuality(for: .preset(.low)))
    }

    func testFindsFFmpegInHomebrewFolders() {
        let folders = FFmpeg.searchFolders(environment: ["PATH": "/usr/bin:/bin"]).map(\.path)
        XCTAssertEqual(Array(folders.prefix(3)), ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"])
        XCTAssertNil(FFmpeg.locate(environment: ["PATH": "/nonexistent"]).flatMap { $0.ffmpeg.path.hasPrefix("/nonexistent") ? $0 : nil })
    }
}
