import Foundation
import XCTest
@testable import SmolCore
import SmolModules

final class CoreTests: XCTestCase {
    func testOutputNameParts() {
        let input = URL(fileURLWithPath: "/videos/my.clip.mkv")
        let both = OutputLocation.sameFolder(suffix: "_compressed").nameParts(for: input, pathExtension: "mp4")
        XCTAssertEqual([both.base, both.suffix, both.ext], ["my.clip", "_compressed", ".mp4"])
        let replaced = OutputLocation.replaceOriginal.nameParts(for: input)
        XCTAssertEqual([replaced.base, replaced.suffix, replaced.ext], ["my.clip", "", ".mkv"])
    }

    func testOutputLocationNaming() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("smol-naming-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let input = dir.appendingPathComponent("trip.mov")
        FileManager.default.createFile(atPath: input.path, contents: Data())

        XCTAssertEqual(OutputLocation.default.destination(for: input).lastPathComponent, "trip-compressed.mov")
        XCTAssertEqual(OutputLocation.default.destination(for: input, pathExtension: "mp4").lastPathComponent, "trip-compressed.mp4")
        FileManager.default.createFile(atPath: dir.appendingPathComponent("trip-compressed.mov").path, contents: Data())
        XCTAssertEqual(OutputLocation.default.destination(for: input).lastPathComponent, "trip-compressed 2.mov")
        XCTAssertEqual(OutputLocation.replaceOriginal.destination(for: input), input)
        XCTAssertEqual(OutputLocation.replaceOriginal.destination(for: input, pathExtension: "mp4").lastPathComponent, "trip.mp4")
        XCTAssertEqual(OutputLocation.folder(dir).destination(for: input).lastPathComponent, "trip-compressed 2.mov")
        XCTAssertEqual(OutputLocation.folder(dir).destination(for: input, pathExtension: "mp4").lastPathComponent, "trip.mp4")
        let taken: Set<URL> = [dir.appendingPathComponent("trip-compressed 2.mov")]
        XCTAssertEqual(OutputLocation.default.destination(for: input, excluding: taken).lastPathComponent, "trip-compressed 3.mov",
                       "a name another file of the batch is about to write is taken too")
    }

    func testTimeEstimate() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var short = TimeEstimate(start: start)
        short.update(fraction: 0.3, at: start + 1)
        short.update(fraction: 0.9, at: start + 3)
        XCTAssertNil(short.remaining, "runs projected to take less than 10 seconds show no estimate")

        var long = TimeEstimate(start: start)
        long.update(fraction: 0.1, at: start + 2)
        long.update(fraction: 0.2, at: start + 4)
        XCTAssertEqual(long.remaining ?? 0, 16, accuracy: 0.5)
        long.update(fraction: 1, at: start + 19)
        XCTAssertEqual(long.remaining, 0)
    }

    func testFinderSortsFilesByKind() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("smol-finder-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("sub"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        for name in ["b.MOV", "sub/a.mkv", "notes.txt", "song.mp3", "photo.JPEG", "paper.pdf"] {
            FileManager.default.createFile(atPath: dir.appendingPathComponent(name).path, contents: Data())
        }
        let files = MediaFinder.files(in: [dir])
        XCTAssertEqual(files.map(\.url.lastPathComponent), ["b.MOV", "paper.pdf", "photo.JPEG", "song.mp3", "a.mkv"])
        XCTAssertEqual(files.map(\.kind), [.video, .pdf, .image, .audio, .video])
        XCTAssertEqual(MediaFinder.files(in: [dir, dir.appendingPathComponent("b.MOV")]).count, 5, "each file once")
    }

    func testModulesAreConsistent() throws {
        var extensions = Set<String>()
        for kind in MediaKind.allCases {
            XCTAssertEqual(kind.module.kind, kind)
            XCTAssertTrue(extensions.isDisjoint(with: kind.module.fileExtensions), "each extension belongs to one kind")
            extensions.formUnion(kind.module.fileExtensions)
            for level in CompressionLevel.allCases {
                let settings = kind.module.preset(level)
                XCTAssertFalse(settings.summary.isEmpty)
                XCTAssertFalse(settings.shortSummary.isEmpty)
                let data = try JSONEncoder().encode(settings)
                XCTAssertEqual(AnyHashable(try JSONDecoder().decode(kind.module, from: data)), AnyHashable(settings))
            }
        }
    }

    // MARK: Compressing and reverting, with a module that only drops bytes

    private struct Halving: CompressionSettings {
        static let kind = MediaKind.pdf
        static let fileExtensions: Set<String> = []
        static let contentTypes: [String] = []
        static let concurrentFiles = 1
        var share = 0.5
        static func preset(_ level: CompressionLevel) -> Halving { Halving() }
        static func inspect(_ url: URL, password: String?) throws -> MediaInfo { MediaInfo(summary: "Test") }
        var summary: String { "" }
        var shortSummary: String { "" }
        func outputExtension(for input: URL, info: MediaInfo?) -> String { "txt" }
        func encode(_ job: EncodingJob) throws -> String? {
            let data = try Data(contentsOf: job.input)
            job.progress(0.6)
            job.progress(0.3)
            try data.prefix(Int(Double(data.count) * share)).write(to: job.output)
            return nil
        }
    }

    private func withFile(_ body: (_ folder: URL, _ file: URL) throws -> Void) throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("smol-compress-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("a.doc")
        try Data(repeating: 1, count: 1000).write(to: file)
        try body(dir, file)
    }

    func testCompressesAndReverts() throws {
        try withFile { dir, file in
            let output = dir.appendingPathComponent("a.txt")
            var reported: [Double] = []
            let result = try Compressor.compress(input: file, output: output, settings: Halving()) { reported.append($0) }
            XCTAssertEqual(reported, [0.6], "progress never goes back")
            XCTAssertEqual(result.compressedSize, 500)
            XCTAssertEqual(result.savedFraction, 0.5)
            XCTAssertEqual(result.outputInfo?.summary, "Test")
            let trashed = try Compressor.revert(result)
            defer { trashed.map { try? FileManager.default.removeItem(at: $0) } }
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        }
    }

    func testKeepsOriginalWhenNotSmaller() throws {
        try withFile { dir, file in
            let output = dir.appendingPathComponent("a.txt")
            let kept = try Compressor.compress(input: file, output: output, settings: Halving(share: 1))
            XCTAssertTrue(kept.keptOriginal)
            XCTAssertEqual(kept.outputURL, file)
            XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
            XCTAssertThrowsError(try Compressor.revert(kept)) { XCTAssertEqual($0 as? RevertError, .nothingToRevert) }
            let larger = try Compressor.compress(input: file, output: output, settings: Halving(share: 1), keepOriginalIfLarger: false)
            XCTAssertFalse(larger.keptOriginal)
        }
    }
}
