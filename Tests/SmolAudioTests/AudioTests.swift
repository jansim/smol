import Foundation
import XCTest
@testable import SmolAudio
@testable import SmolCore
@testable import SmolFFmpeg

final class AudioTests: XCTestCase {
    var dir: URL!
    var ffmpeg: FFmpeg!

    override func setUpWithError() throws {
        guard let found = FFmpeg.locate() else { throw XCTSkip("ffmpeg is not installed") }
        ffmpeg = found
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        dir = root.appendingPathComponent(".build/test-fixtures/audio-\(name.filter(\.isLetter))", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }

    /// A stereo tone with some noise; the extension picks the format.
    func makeAudio(named name: String, seconds: Int = 5, cover: Bool = false, extra: [String] = []) throws -> URL {
        let url = dir.appendingPathComponent(name)
        var args = ["-nostdin", "-v", "error", "-y", "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=44100:duration=\(seconds)",
                    "-f", "lavfi", "-i", "anoisesrc=amplitude=0.05:sample_rate=44100:seed=1:duration=\(seconds)"]
        if cover { args += ["-f", "lavfi", "-i", "testsrc2=size=600x600:duration=1:rate=1"] }
        args += ["-filter_complex", "[0][1]amix,aformat=channel_layouts=stereo[a]", "-map", "[a]"]
        if cover { args += ["-map", "2", "-c:v", "png", "-disposition:v", "attached_pic"] }
        args += ["-metadata", "title=A Tune"] + extra + [url.path]
        let result = try FFmpeg.run(ffmpeg.ffmpeg, args)
        XCTAssertEqual(result.status, 0, String(decoding: result.stderr, as: UTF8.self))
        return url
    }

    func compress(_ input: URL, _ settings: AudioSettings) throws -> CompressionResult {
        let info = try AudioSettings.inspect(input, password: nil)
        let output = OutputLocation.default.destination(for: input, pathExtension: settings.outputExtension(for: input, info: info))
        return try Compressor.compress(input: input, output: output, settings: settings)
    }

    /// The decoded samples.
    func samples(_ url: URL) throws -> Data {
        try FFmpeg.run(ffmpeg.ffmpeg, ["-nostdin", "-v", "error", "-i", url.path, "-map", "0:a", "-f", "s16le", "-"]).stdout
    }

    func testCompressesToAAC() throws {
        let result = try compress(try makeAudio(named: "tune.wav"), .preset(.medium))
        XCTAssertEqual(result.outputURL.lastPathComponent, "tune-compressed.m4a")
        XCTAssertLessThan(result.compressedSize, result.originalSize / 5)
        let probe = try ffmpeg.probe(result.outputURL, as: .audio)
        XCTAssertEqual(probe.audio.first?.codec, "aac")
        XCTAssertEqual(probe.duration ?? 0, 5, accuracy: 0.2)
        XCTAssertEqual(probe.tags["title"], "A Tune")
    }

    func testWritesEveryFormat() throws {
        let input = try makeAudio(named: "tune.wav")
        for (codec, name) in [(AudioCodec.aac, "aac"), (.mp3, "mp3"), (.opus, "opus"), (.flac, "flac"), (.alac, "alac")] {
            let result = try compress(input, AudioSettings(codec: codec))
            XCTAssertEqual(result.outputURL.pathExtension, codec.fileExtension)
            XCTAssertEqual(try ffmpeg.probe(result.outputURL, as: .audio).audio.first?.codec, name)
        }
    }

    func testStrongerLevelsProduceSmallerFiles() throws {
        let input = try makeAudio(named: "tune.wav")
        let sizes = try CompressionLevel.allCases.map { try compress(input, .preset($0)).compressedSize }
        XCTAssertEqual(sizes, sizes.sorted(by: >))
    }

    func testLosslessKeepsEverySample() throws {
        let input = try makeAudio(named: "tune.wav")
        let result = try compress(input, .preset(.lossless))
        XCTAssertEqual(result.outputURL.pathExtension, "flac")
        XCTAssertLessThan(result.compressedSize, result.originalSize)
        XCTAssertEqual(try samples(result.outputURL), try samples(input))
    }

    func testLosslessDoesNotTouchLossyAudio() throws {
        let input = try makeAudio(named: "tune.mp3", extra: ["-b:a", "192k"])
        let settings = AudioSettings.preset(.lossless)
        let info = try AudioSettings.inspect(input, password: nil)
        XCTAssertEqual(settings.outputExtension(for: input, info: info), "mp3")
        let result = try compress(input, settings)
        XCTAssertEqual(try samples(result.outputURL), try samples(input))
        // Neither FLAC nor Apple Lossless can store floating-point samples exactly.
        XCTAssertTrue(settings.copies("pcm_f32le", bitRate: nil, channels: 2))
    }

    func testAudioAtALowerBitrateIsKept() throws {
        let input = try makeAudio(named: "tune.mp3", extra: ["-b:a", "96k"])
        let result = try compress(input, .preset(.medium))
        XCTAssertEqual(result.outputURL.pathExtension, "mp3", "not converted to a larger or worse file")
        XCTAssertEqual(try samples(result.outputURL), try samples(input))
        XCTAssertEqual(try compress(input, .preset(.maximum)).outputURL.pathExtension, "m4a")
    }

    func testCoverArtAndMetadata() throws {
        let input = try makeAudio(named: "tune.mp3", cover: true, extra: ["-b:a", "320k"])
        func cover(_ url: URL) throws -> Bool { try ffmpeg.probe(url, as: .audio).streams.contains { $0.isAttachedPicture } }
        XCTAssertTrue(try cover(input))
        XCTAssertTrue(try cover(try compress(input, .preset(.medium)).outputURL))
        let stripped = try compress(input, AudioSettings(removeMetadata: true, removeCoverArt: true))
        XCTAssertFalse(try cover(stripped.outputURL))
        XCTAssertNil(try ffmpeg.probe(stripped.outputURL, as: .audio).tags["title"])
    }

    func testKeepsTagsOfOggFiles() throws {
        let input = try makeAudio(named: "tune.opus", extra: ["-c:a", "libopus", "-b:a", "256k"])
        let result = try compress(input, .preset(.medium))
        XCTAssertEqual(try ffmpeg.probe(result.outputURL, as: .audio).tags["title"], "A Tune")
    }

    func testMono() throws {
        let result = try compress(try makeAudio(named: "tune.wav"), AudioSettings(mono: true))
        XCTAssertEqual(try ffmpeg.probe(result.outputURL, as: .audio).audio.first?.channels, 1)
        let settings = AudioSettings(bitrate: 128)
        XCTAssertEqual([1, 2, 6].map { settings.target(channels: $0) }, [64, 128, 384])
    }

    func testWaveform() throws {
        let png = try XCTUnwrap(ffmpeg.waveform(of: try makeAudio(named: "tune.wav"), width: 200, height: 100, color: "#0FA868"))
        XCTAssertEqual(Array(png.prefix(4)), [0x89, 0x50, 0x4E, 0x47])
    }

    func testFailsWithoutAudio() throws {
        let video = dir.appendingPathComponent("silent.m4a")
        try Data("not audio".utf8).write(to: video)
        XCTAssertThrowsError(try AudioSettings.inspect(video, password: nil)) {
            XCTAssertEqual($0 as? CompressionError, .cannotOpen(.audio))
        }
    }
}
