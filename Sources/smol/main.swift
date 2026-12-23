import Foundation
import SmolModules

let usage = """
usage: smol [options] <file-or-folder>...

Compresses videos, audio, images and PDFs. Folders are searched recursively, and each file is compressed
in the way its kind needs.

options:
  -p, --profile <name>    lossless | low | medium | high | maximum (default: medium)
  -t, --type <kinds>      only these files: video, audio, image, pdf (comma-separated)
  -o, --output <folder>   write results into this folder
  -s, --suffix <text>     file name suffix when writing next to the original (default: -compressed)
      --replace           replace the originals (they are moved to the Trash)
      --keep-larger       keep results even when they are larger than the original
  -v, --verbose           show how each file was compressed
  -h, --help              show this help

settings that override the profile, for the files that have them:
  -q, --quality <0-100>   quality of videos, images and the images in PDFs
  -r, --resolution <n>    limit the shorter side of videos (720 for 720p) or the longer side of images,
                          in pixels, or the images in PDFs, in dpi
      --full-resolution   keep the original resolution
  -f, --format <name>     video: h264, hevc; audio: aac, mp3, opus, flac, alac; image: jpeg, png, heic
      --fps <rate>        video: maximum frame rate
      --hardware          video: encode with the Mac's media engine (faster, larger)
  -a, --audio <kbit/s>    audio and video: bitrate per stereo pair
      --mono              audio: mix all channels into one
  -g, --grayscale         PDF: convert to grayscale
      --password <pw>     PDF: password for protected files
  -x, --strip <items>     also remove (comma-separated): metadata; video: chapters, subtitles, audio;
                          audio: cover; PDF: editing-data, annotations, bookmarks, attachments, javascript

Videos and audio need ffmpeg (brew install ffmpeg). smol looks for it in Homebrew's folders and on PATH;
SMOL_FFMPEG=/path/to/ffmpeg picks another one.
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("smol: \(message)\n".utf8))
    exit(64)
}

let stripItems = [
    "metadata", "chapters", "subtitles", "audio", "cover", "editing-data", "annotations", "bookmarks", "attachments", "javascript",
]
var level = CompressionLevel.medium
var kinds = Set(MediaKind.allCases)
var location = OutputLocation.default
var suffix: String?
var password: String?
var keepLarger = false
var verbose = false
var inputs: [URL] = []
/// With the flag each came from, for messages.
var options: [(flag: String, option: Option)] = []

var args = CommandLine.arguments.dropFirst()
func value(for flag: String) -> String {
    guard let v = args.popFirst() else { fail("\(flag) needs a value") }
    return v
}
func number(for flag: String, atLeast least: Int, suffix: String = "") -> Int {
    let text = value(for: flag).lowercased()
    guard let n = Int(text.hasSuffix(suffix) ? String(text.dropLast(suffix.count)) : text), n >= least else {
        fail("\(flag) needs a number of at least \(least)")
    }
    return n
}

while let arg = args.popFirst() {
    switch arg {
    case "-h", "--help":
        print(usage)
        exit(0)
    case "-p", "--profile":
        let name = value(for: arg).lowercased()
        guard let match = CompressionLevel(rawValue: name) else { fail("unknown profile '\(name)'") }
        level = match
    case "-t", "--type":
        kinds = Set(value(for: arg).lowercased().split(separator: ",").map { name in
            guard let kind = MediaKind(rawValue: name.trimmingCharacters(in: .whitespaces)) else { fail("unknown type '\(name)'") }
            return kind
        })
    case "-q", "--quality":
        guard let q = Double(value(for: arg)), (0...100).contains(q) else { fail("quality must be 0-100") }
        options.append((arg, .quality(q / 100)))
    case "-r", "--resolution": options.append((arg, .resolution(number(for: arg, atLeast: 16, suffix: "p"))))
    case "--full-resolution": options.append((arg, .fullResolution))
    case "-f", "--format":
        let name = value(for: arg).lowercased()
        options.append(("\(arg) \(name)", .format(name)))
    case "--fps": options.append((arg, .frameRate(number(for: arg, atLeast: 1))))
    case "--hardware": options.append((arg, .hardware))
    case "-a", "--audio": options.append((arg, .audioBitrate(number(for: arg, atLeast: 16))))
    case "--mono": options.append((arg, .mono))
    case "-g", "--grayscale": options.append((arg, .grayscale))
    case "--password": password = value(for: arg)
    case "-x", "--strip":
        for item in value(for: arg).lowercased().split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) {
            guard stripItems.contains(item) else { fail("unknown --strip item '\(item)'") }
            options.append(("\(arg) \(item)", .strip(item)))
        }
    case "-o", "--output":
        let folder = URL(fileURLWithPath: value(for: arg), isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        location = .folder(folder)
    case "-s", "--suffix": suffix = value(for: arg)
    case "--replace": location = .replaceOriginal
    case "--keep-larger": keepLarger = true
    case "-v", "--verbose": verbose = true
    default:
        if arg.hasPrefix("-") { fail("unknown option \(arg)\n\n\(usage)") }
        inputs.append(URL(fileURLWithPath: arg))
    }
}
if let suffix, case .sameFolder = location { location = .sameFolder(suffix: suffix) }

let files = MediaFinder.files(in: inputs).filter { kinds.contains($0.kind) }
if files.isEmpty { fail("no files to compress given\n\n\(usage)") }
let found = MediaKind.allCases.filter { kind in files.contains { $0.kind == kind } }
if found.contains(where: { $0.module.usesFFmpeg }), FFmpeg.locate() == nil { fail("ffmpeg not found. \(FFmpeg.installHint)") }

/// The profile's settings for each kind of file there is, with the options applied.
var settings: [MediaKind: any CompressionSettings] = [:]
var used = Set<Int>()
for kind in found {
    var own = kind.module.preset(level) as any CompressionSettings
    if var configurable = own as? any CompressionSettings & Configurable {
        for (i, entry) in options.enumerated() where configurable.apply(entry.option) { used.insert(i) }
        own = configurable
    }
    settings[kind] = own
}
for (i, entry) in options.enumerated() where !used.contains(i) {
    fail("\(entry.flag) doesn't apply to \(found.map(\.pluralNoun).joined(separator: ", "))")
}

let formatter = ByteCountFormatter()
let showsProgress = isatty(STDERR_FILENO) != 0
func clearProgress() {
    if showsProgress { FileHandle.standardError.write(Data("\r\u{1B}[K".utf8)) }
}
var totalBefore: Int64 = 0
var totalAfter: Int64 = 0
var failures = 0

for kind in found {
    print("\(level.name) for \(kind.pluralNoun): \(settings[kind]!.summary)")
}
for file in files {
    let name = file.url.lastPathComponent, settings = settings[file.kind]!
    do {
        let info = try file.kind.module.inspect(file.url, password: password)
        if info.isLocked { throw CompressionError.passwordRequired }
        let result = try Compressor.compress(
            input: file.url,
            output: location.destination(for: file.url, pathExtension: settings.outputExtension(for: file.url, info: info)),
            settings: settings, password: password,
            keepOriginalIfLarger: !keepLarger, replaceOriginal: location == .replaceOriginal
        ) { fraction in
            if showsProgress {
                FileHandle.standardError.write(Data("\r\(name): \(Int(fraction * 100))%\u{1B}[K".utf8))
            }
        }
        clearProgress()
        totalBefore += result.originalSize
        totalAfter += result.compressedSize
        let before = formatter.string(fromByteCount: result.originalSize)
        if result.keptOriginal {
            print("= \(name): \(before), already optimal, original kept")
        } else {
            let after = formatter.string(fromByteCount: result.compressedSize)
            let pct = Int((result.savedFraction * 100).rounded())
            print("✓ \(name): \(before) → \(after) (−\(pct)%) → \(result.outputURL.path)")
        }
        if verbose {
            if let after = result.outputInfo { print("  \(info.summary) → \(after.summary)") }
            if let notes = result.notes { print("  \(notes)") }
        }
    } catch {
        clearProgress()
        failures += 1
        print("✗ \(name): \(error.localizedDescription)")
    }
}

if files.count > 1, totalBefore > 0 {
    let pct = Int((Double(totalBefore - totalAfter) / Double(totalBefore) * 100).rounded())
    print("Total: \(formatter.string(fromByteCount: totalBefore)) → \(formatter.string(fromByteCount: totalAfter)) (−\(pct)%)")
}
exit(failures == 0 ? 0 : 1)
