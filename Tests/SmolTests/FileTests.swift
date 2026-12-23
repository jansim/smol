import Foundation
import SmolFFmpeg
import XCTest
@testable import SmolCore

/// Tests that work with files, in a folder of their own.
class FileTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        // Keep fixtures inside the (git-ignored) build folder of the repo.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        dir = root.appendingPathComponent(".build/test-fixtures/\(name.filter(\.isLetter))", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }

    /// Compresses a file next to itself, as the app does.
    func compressed<Settings: CompressionSettings>(
        _ input: URL, _ settings: Settings, keep: Bool = true, progress: ((Double) -> Void)? = nil
    ) throws -> CompressionResult {
        let info = try Settings.inspect(input, password: nil)
        let output = OutputLocation.default.destination(for: input, pathExtension: settings.outputExtension(for: input, info: info))
        return try Compressor.compress(input: input, output: output, settings: settings, keepOriginalIfLarger: keep, progress: progress)
    }
}

/// Tests whose files are made, and looked at, with ffmpeg.
class FFmpegTests: FileTests {
    var ffmpeg: FFmpeg!

    override func setUpWithError() throws {
        guard let found = FFmpeg.locate() else { throw XCTSkip("ffmpeg is not installed") }
        ffmpeg = found
        try super.setUpWithError()
    }

    @discardableResult
    func runFFmpeg(_ arguments: [String]) throws -> Data {
        let result = try FFmpeg.run(ffmpeg.ffmpeg, ["-nostdin", "-v", "error", "-y"] + arguments)
        XCTAssertEqual(result.status, 0, String(decoding: result.stderr, as: UTF8.self))
        return result.stdout
    }
}
