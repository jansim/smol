import Foundation
import Observation
import SmolModules

/// A finished compression, remembered across launches.
struct HistoryEntry: Codable, Hashable, Identifiable {
    var id = UUID()
    var kind: MediaKind
    var inputURL: URL
    var outputURL: URL
    var originalSize: Int64
    var compressedSize: Int64
    var keptOriginal: Bool
    /// Where the original went when it was replaced.
    var trashedURL: URL?
    var profileName: String
    var date: Date

    init(kind: MediaKind, result: CompressionResult, profileName: String, date: Date = .now) {
        self.kind = kind
        inputURL = result.inputURL
        outputURL = result.outputURL
        originalSize = result.originalSize
        compressedSize = result.compressedSize
        keptOriginal = result.keptOriginal
        trashedURL = result.trashedURL
        self.profileName = profileName
        self.date = date
    }

    var name: String { outputURL.lastPathComponent }

    var result: CompressionResult {
        CompressionResult(
            inputURL: inputURL, outputURL: outputURL, originalSize: originalSize,
            compressedSize: compressedSize, keptOriginal: keptOriginal, trashedURL: trashedURL
        )
    }

    var savedFraction: Double { result.savedFraction }

    var fileExists: Bool { FileManager.default.fileExists(atPath: outputURL.path) }

    /// Whether this records a compression.
    func matches(_ result: CompressionResult) -> Bool {
        inputURL.standardizedFileURL == result.inputURL.standardizedFileURL
            && outputURL.standardizedFileURL == result.outputURL.standardizedFileURL
            && keptOriginal == result.keptOriginal
    }
}

/// Finished compressions of all kinds, newest first.
@Observable
@MainActor
final class History {
    private(set) var entries: [HistoryEntry] = [] { didSet { save() } }

    private static let key = "history"
    private static let limit = 2000

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key) {
            entries = (try? JSONDecoder().decode([HistoryEntry].self, from: data)) ?? []
        } else {
            entries = Self.fromEarlierApps()
        }
    }

    func add(_ entry: HistoryEntry) {
        entries = Array(([entry] + entries).prefix(Self.limit))
    }

    func remove(_ ids: Set<HistoryEntry.ID>) {
        entries.removeAll { ids.contains($0.id) }
    }

    /// The newest entry that records a compression.
    func entry(of result: CompressionResult) -> HistoryEntry? {
        entries.first { $0.matches(result) }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(entries) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    /// What smol-vid and smol-pdf, which this app replaces, remembered. Read once, at the first launch.
    private static func fromEarlierApps() -> [HistoryEntry] {
        /// An entry as they saved it.
        struct Entry: Decodable {
            var inputURL: URL
            var outputURL: URL
            var originalSize: Int64
            var compressedSize: Int64
            var keptOriginal: Bool
            var trashedURL: URL?
            var profileName: String
            var date: Date
        }
        let apps: [(id: String, kind: MediaKind)] = [("io.simson.smol-vid", .video), ("io.simson.smol-pdf", .pdf)]
        return apps.flatMap { app -> [HistoryEntry] in
            guard let data = UserDefaults(suiteName: app.id)?.data(forKey: key),
                  let entries = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
            return entries.map {
                let result = CompressionResult(
                    inputURL: $0.inputURL, outputURL: $0.outputURL, originalSize: $0.originalSize,
                    compressedSize: $0.compressedSize, keptOriginal: $0.keptOriginal, trashedURL: $0.trashedURL
                )
                return HistoryEntry(kind: app.kind, result: result, profileName: $0.profileName, date: $0.date)
            }
        }
        .sorted { $0.date > $1.date }
    }
}
