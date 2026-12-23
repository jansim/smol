import AppKit
import Observation
import SmolModules
import SwiftUI

/// The files of one kind, how to compress them, and the run that does.
@Observable
@MainActor
final class Workspace: Identifiable {
    let kind: MediaKind
    let settings: AppSettings
    let history: History
    let tools: Tools

    /// The files shown in the window.
    var items: [MediaItem] = []
    /// Whether they are shown as a list, rather than one file's before and after.
    var isBatch: Bool { items.count > 1 }
    /// The file shown in the window, when it's just one.
    var current: MediaItem? { isBatch ? nil : items.first }
    /// The history entry of the current file, highlighted in the sidebar.
    var selectedHistoryID: HistoryEntry.ID?
    /// The user's changes to levels. Kept until a level is reset.
    private var customized: [CompressionLevel: any CompressionSettings] = [:] { didSet { saveCustomized() } }
    /// How strongly to compress, picked with the dial.
    var level = CompressionLevel.medium {
        didSet { UserDefaults.standard.set(level.rawValue, forKey: levelKey) }
    }
    var isCompressing = false
    var isCancelling = false
    /// How far the current run is, from 0 to 1.
    private(set) var runProgress = 0.0
    /// Seconds the current run has left, when it's projected to take long enough to be worth showing.
    private(set) var timeRemaining: TimeInterval?
    /// Item shown in the before/after comparison.
    var compareItem: MediaItem?
    /// The file to ask the password of.
    var unlockItem: MediaItem?
    /// Called after each run.
    @ObservationIgnored var runEnded: () -> Void = {}

    private var runTask: Task<Void, Never>?
    private var runItems: [MediaItem] = []
    /// Outputs of the current run that may still be being written, so that no two files get the same.
    private var runOutputs: Set<URL> = []
    private var runEstimate = TimeEstimate()

    private var levelKey: String { "level.\(kind.rawValue)" }
    private var customizedKey: String { "customized.\(kind.rawValue)" }

    init(kind: MediaKind, settings: AppSettings, history: History, tools: Tools) {
        self.kind = kind
        self.settings = settings
        self.history = history
        self.tools = tools
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: levelKey).flatMap(CompressionLevel.init) { level = saved }
        var customized: [CompressionLevel: any CompressionSettings] = [:]
        for (name, data) in defaults.dictionary(forKey: customizedKey) as? [String: Data] ?? [:] {
            guard let level = CompressionLevel(rawValue: name) else { continue }
            customized[level] = try? kind.module.restore(data)
        }
        if !customized.isEmpty { self.customized = customized }
    }

    // MARK: Profiles

    /// The selected level's settings, with the user's changes to them.
    var compression: any CompressionSettings { customized[level] ?? kind.module.preset(level) }

    func isCustomized(_ level: CompressionLevel) -> Bool { customized[level] != nil }

    /// The level's name, marked when the user changed its settings.
    func displayName(of level: CompressionLevel) -> String {
        isCustomized(level) ? "\(level.name) (customized)" : level.name
    }

    /// The selected level's settings as the module's own type, for its form.
    func binding<Settings: CompressionSettings>(to type: Settings.Type) -> Binding<Settings> {
        Binding(get: { self.compression as? Settings ?? .preset(self.level) }, set: { self.customize($0) })
    }

    /// Changes the selected level's settings.
    func customize(_ settings: any CompressionSettings) {
        customized[level] = AnyHashable(settings) == AnyHashable(kind.module.preset(level)) ? nil : settings
    }

    func reset(_ level: CompressionLevel) { customized[level] = nil }

    private func saveCustomized() {
        let data = customized.compactMap { level, settings in
            (try? JSONEncoder().encode(settings)).map { (level.rawValue, $0) }
        }
        UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: data), forKey: customizedKey)
    }

    // MARK: History

    /// Finished compressions of this kind, newest first.
    var entries: [HistoryEntry] { history.entries.filter { $0.kind == kind } }

    /// What all of them saved together.
    var savedBytes: Int64 { entries.reduce(0) { $0 + $1.result.savedBytes } }

    func removeHistory(_ ids: Set<HistoryEntry.ID>) {
        history.remove(ids)
        if let id = selectedHistoryID, ids.contains(id) { selectedHistoryID = nil }
    }

    func clearHistory() { removeHistory(Set(entries.map(\.id))) }

    /// Shows a file from the history in the window.
    func showHistory(_ id: HistoryEntry.ID?) {
        guard !isCompressing else { return }
        selectedHistoryID = id
        guard let id, let entry = entries.first(where: { $0.id == id }) else { return }
        let item = MediaItem(entry: entry)
        items = [item]
        loadPreview(of: entry.result.originalURL, for: item) { item.info = $0; item.thumbnail = $1 }
        if !entry.keptOriginal {
            loadPreview(of: entry.outputURL, for: item) { item.compressedInfo = $0; item.compressedThumbnail = $1 }
        }
    }

    // MARK: Files

    /// What the window shows.
    enum Phase { case empty, ready, running, done }

    var phase: Phase {
        if items.isEmpty { return .empty }
        if isCompressing { return .running }
        let isDone = items.contains { $0.result != nil } && !items.contains { $0.status == .ready }
        return isDone ? .done : .ready
    }

    /// Those of the found files that smol didn't write itself: dropping a folder again shouldn't compress its
    /// compressed files once more. Files in `given`, i.e. chosen on their own, are taken as asked.
    func withoutOutputs(_ files: [URL], given: [URL]) -> [URL] {
        let given = Set(given.map(\.standardizedFileURL.path))
        let outputs = Set(entries.filter { !$0.keptOriginal && $0.outputURL != $0.inputURL }.map(\.outputURL.standardizedFileURL.path))
        return files.filter {
            let path = $0.standardizedFileURL.path
            return given.contains(path) || !outputs.contains(path)
        }
    }

    /// Adds files of this kind to those not compressed yet. Once files were compressed, new ones take
    /// their place. Returns false during a run.
    func add(_ files: [URL]) -> Bool {
        guard !isCompressing else { return false }
        let kept = phase == .ready ? items : []
        let shown = Set(kept.map(\.url.standardizedFileURL.path))
        let new = files.filter { !shown.contains($0.standardizedFileURL.path) }
        guard !new.isEmpty else { return true }
        let added = new.map { MediaItem(kind: kind, url: $0) }
        items = kept + added
        selectedHistoryID = nil
        compareItem = nil
        for item in added { loadDetails(for: item) }
        if settings.compressOnDrop { compress() }
        return true
    }

    /// Reads files again that couldn't be read, e.g. because ffmpeg was missing.
    func retryUnread() {
        guard !isCompressing else { return }
        for item in items where item.info == nil {
            if item.failure != nil { item.status = .ready }
            loadDetails(for: item)
        }
    }

    /// Whether the program that does the compressing isn't installed.
    var isMissingTool: Bool { kind.module.usesFFmpeg && tools.ffmpeg == nil }

    /// Whether there is nothing to show but how to install it.
    var needsTool: Bool { isMissingTool && items.isEmpty }

    /// Checks again where the originals are, e.g. after the Trash was emptied.
    func locateOriginals() {
        for item in items { item.locateOriginal() }
    }

    func close() {
        guard !isCompressing else { return }
        items = []
        selectedHistoryID = nil
        compareItem = nil
        unlockItem = nil
    }

    /// Takes one file out of the list.
    func remove(_ item: MediaItem) {
        guard !isCompressing else { return }
        items.removeAll { $0 === item }
        if items.isEmpty { close() }
        // Shown large now.
        if let current, !(current.thumbnail.map { max($0.size.width, $0.size.height) > Self.smallThumbnail } ?? false) {
            loadThumbnails(of: current)
        }
    }

    /// Marks a file as protected, and asks for its password right away when it's the only one.
    private func lock(_ item: MediaItem) {
        item.status = .locked
        if current === item { unlockItem = item }
    }

    /// Takes the password of a protected file; returns whether it's right.
    func unlock(_ item: MediaItem, password: String) -> Bool {
        guard let info = try? kind.module.inspect(item.url, password: password), !info.isLocked else { return false }
        item.password = password
        item.info = info
        item.status = .ready
        loadThumbnails(of: item)
        if settings.compressOnDrop { compress() }
        return true
    }

    /// Whether the item can be compared: it has a compressed version, and its original still exists.
    func canCompare(_ item: MediaItem) -> Bool {
        !isCompressing && item.result.map { !$0.keptOriginal } == true && !item.original.isGone
    }

    // MARK: Reverting

    /// Whether the item's compression can be undone: it made a new file, and the original still exists.
    func canRevert(_ item: MediaItem) -> Bool { canCompare(item) }

    /// The shown files whose compression can be undone.
    var revertible: [MediaItem] { items.filter { canRevert($0) } }

    /// Undoes the compression of each file: the compressed file goes to the Trash, a replaced original
    /// comes back from it, and the file is shown as it was before compressing.
    func revert(_ targets: [MediaItem]) {
        guard !isCompressing else { return }
        var failures: [String] = []
        for item in targets where canRevert(item) {
            guard let result = item.result else { continue }
            let entryID = history.entry(of: result)?.id
            if let failure = revert(result, entryID: entryID) {
                failures.append(failure)
            } else {
                restore(item, result)
            }
        }
        report(failures)
    }

    /// Undoes the compressions of history entries, and of the shown files they belong to.
    func revertHistory(_ ids: Set<HistoryEntry.ID>) {
        guard !isCompressing else { return }
        var failures: [String] = []
        for entry in entries where ids.contains(entry.id) && !entry.keptOriginal {
            let result = entry.result
            if let failure = revert(result, entryID: entry.id) {
                failures.append(failure)
                continue
            }
            for item in items {
                if let shown = item.result, entry.matches(shown) { restore(item, shown) }
            }
        }
        report(failures)
    }

    /// Undoes one compression and drops its history entry; returns what went wrong, if anything did.
    private func revert(_ result: CompressionResult, entryID: HistoryEntry.ID?) -> String? {
        do {
            try Compressor.revert(result)
        } catch {
            return "\(result.inputURL.lastPathComponent): \(error.localizedDescription)"
        }
        if let entryID { removeHistory([entryID]) }
        return nil
    }

    /// Shows a file as it was before it was compressed, ready to be compressed again.
    private func restore(_ item: MediaItem, _ result: CompressionResult) {
        item.url = result.inputURL
        item.originalSize = Compressor.fileSize(result.inputURL)
        item.status = .ready
        item.progress = 0
        item.profileName = nil
        item.compressedInfo = nil
        item.compressedThumbnail = nil
        item.locateOriginal()
        if compareItem === item { compareItem = nil }
    }

    private func report(_ failures: [String]) {
        guard !failures.isEmpty else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = failures.count == 1 ? "The file couldn’t be reverted." : "\(failures.count) files couldn’t be reverted."
        alert.informativeText = failures.joined(separator: "\n")
        alert.runModal()
    }

    /// Reads what's in a newly added file; files that can't be read are marked as failed.
    private func loadDetails(for item: MediaItem) {
        let url = item.url, kind = self.kind, size = thumbnailSize
        guard !isMissingTool else { return }
        Task.detached(priority: .userInitiated) {
            let info: MediaInfo?
            let failure: String?
            do {
                info = try kind.module.inspect(url, password: nil)
                failure = nil
            } catch {
                info = nil
                failure = error.localizedDescription
            }
            let isLocked = info?.isLocked == true
            let thumbnail = failure == nil && !isLocked ? await Thumbnailer.thumbnail(of: url, kind: kind, info: info, size: size) : nil
            await MainActor.run {
                if !isLocked { item.info = info }
                item.thumbnail = thumbnail
                guard item.status == .ready else { return }
                if let failure { item.status = .failed(failure) } else if isLocked { self.lock(item) }
            }
        }
    }

    private func loadThumbnails(of item: MediaItem) {
        loadPreview(of: item.result?.originalURL ?? item.url, for: item) { item.thumbnail = $1 ?? item.thumbnail }
        if let result = item.result, !result.keptOriginal {
            loadPreview(of: result.outputURL, for: item) { item.compressedThumbnail = $1 ?? item.compressedThumbnail }
        }
    }

    /// Reads what's in a file and its picture, then passes them to `done` on the main actor.
    private func loadPreview(of url: URL, for item: MediaItem, _ done: @escaping @MainActor (MediaInfo?, NSImage?) -> Void) {
        let kind = self.kind, password = item.password, size = thumbnailSize
        Task.detached(priority: .userInitiated) {
            guard FileManager.default.fileExists(atPath: url.path) else { return }
            var info = try? kind.module.inspect(url, password: password)
            if info?.isLocked == true { info = nil }
            let thumbnail = await Thumbnailer.thumbnail(of: url, kind: kind, info: info, password: password, size: size)
            await MainActor.run { [info] in done(info, thumbnail) }
        }
    }

    private static let largeThumbnail: CGFloat = 700, smallThumbnail: CGFloat = 120
    /// Lists show small pictures, and there may be thousands of them.
    private var thumbnailSize: CGFloat { isBatch ? Self.smallThumbnail : Self.largeThumbnail }

    // MARK: Compression

    /// What a run compresses with, fixed when it starts.
    private struct RunSettings: Sendable {
        var compression: any CompressionSettings
        var profileName: String
        var location: OutputLocation
        var keepOriginal: Bool
    }

    var canCompress: Bool {
        !isCompressing && !isMissingTool && !compressible.isEmpty
    }

    /// Files a run would compress: those not compressed yet (or that failed), or once all are done, all
    /// again (e.g. with another profile), from the original, or from the compressed file that replaced it
    /// when the original is gone.
    private var compressible: [MediaItem] {
        let unfinished = items.filter { $0.status == .ready || $0.failure != nil }
        return unfinished.isEmpty ? items.filter { $0.result != nil && $0.original != .missing } : unfinished
    }

    /// The number of files the Compress button compresses.
    var compressibleCount: Int { compressible.count }

    /// Files whose original no longer exists; they can't be reverted or compared.
    var goneCount: Int { items.count(where: { $0.result != nil && $0.original.isGone }) }

    /// The position of the file being compressed, counted from 1.
    var runPosition: Int {
        let left = runItems.count(where: { $0.status == .waiting })
        return min(max(runItems.count - left, 1), max(runItems.count, 1))
    }

    var runCount: Int { runItems.count }

    /// Where compressed files go.
    var outputLocation: OutputLocation { settings.outputLocation(for: kind) }

    /// The parts of the name the compressed version of a file will get.
    func outputNameParts(for url: URL, info: MediaInfo?) -> (base: String, suffix: String, ext: String) {
        outputLocation.nameParts(for: url, pathExtension: compression.outputExtension(for: url, info: info))
    }

    func compress() {
        guard canCompress else { return }
        let targets = compressible
        for item in targets {
            if item.original == .deleted, let result = item.result {
                // Only the compressed file is left, so that is the original now.
                item.url = result.outputURL
                item.originalSize = Compressor.fileSize(item.url)
                item.info = item.compressedInfo ?? item.info
                item.thumbnail = item.compressedThumbnail ?? item.thumbnail
                item.compressedInfo = nil
                item.compressedThumbnail = nil
                item.status = .ready
                item.locateOriginal()
            }
            item.earlierResult = item.result
            item.status = .waiting
            item.progress = 0
        }
        compareItem = nil
        let settings = RunSettings(
            compression: compression, profileName: displayName(of: level),
            location: outputLocation, keepOriginal: self.settings.keepOriginalIfLarger
        )
        isCompressing = true
        isCancelling = false
        runItems = targets
        runOutputs = []
        runProgress = 0
        timeRemaining = nil
        runEstimate = TimeEstimate()
        runTask = Task { await run(targets, settings) }
    }

    /// Stops the current run. Files not done yet stay as they were before it.
    func cancel() {
        guard isCompressing, !isCancelling else { return }
        isCancelling = true
        runTask?.cancel()
    }

    private func run(_ targets: [MediaItem], _ settings: RunSettings) async {
        var outputs: [URL] = []
        await withTaskGroup(of: URL?.self) { group in
            var queue = targets.makeIterator()
            for _ in 0..<kind.module.concurrentFiles {
                guard let item = queue.next() else { break }
                group.addTask { await self.compressOne(item, settings) }
            }
            while let output = await group.next() {
                if let output { outputs.append(output) }
                if !Task.isCancelled, let item = queue.next() {
                    group.addTask { await self.compressOne(item, settings) }
                }
            }
        }
        for item in targets where item.status == .waiting || item.status == .compressing {
            // Files whose turn didn't come keep the result they had.
            item.status = item.earlierResult.map { .done($0) } ?? .ready
            item.earlierResult = nil
            item.progress = 0
        }
        locateOriginals()
        isCompressing = false
        isCancelling = false
        runTask = nil
        runItems = []
        timeRemaining = nil
        runOutputs = []
        if self.settings.revealWhenDone, !outputs.isEmpty { reveal(outputs) }
        runEnded()
    }

    /// Selects the new files in the Finder: in one window, or when they are spread over several folders,
    /// their common folder.
    private func reveal(_ files: [URL]) {
        let folders = Set(files.map { $0.deletingLastPathComponent().standardizedFileURL })
        guard folders.count > 1, var common = folders.first?.pathComponents else {
            return NSWorkspace.shared.activateFileViewerSelecting(files)
        }
        for folder in folders {
            let parts = folder.pathComponents
            common = Array(zip(common, parts).prefix { $0 == $1 }.map(\.0))
        }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: NSString.path(withComponents: common))])
    }

    /// Compresses one file of a run; returns the new file, if one was written.
    private func compressOne(_ item: MediaItem, _ settings: RunSettings) async -> URL? {
        guard !Task.isCancelled else { return nil }
        item.status = .compressing
        defer { updateRunProgress() }
        let earlier = item.earlierResult
        item.earlierResult = nil
        item.compressedInfo = nil
        item.compressedThumbnail = nil
        do {
            if case .folder(let folder) = settings.location {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            if let earlier, !earlier.keptOriginal, earlier.trashedURL != nil {
                // Compress the original again, not its compressed version: put it back in its place first.
                let entry = history.entry(of: earlier)
                try Compressor.revert(earlier)
                if let entry { history.remove([entry.id]) }
            }
        } catch {
            item.status = .failed(error.localizedDescription)
            return nil
        }
        // The name depends on what's in the file; when it was only just added, that isn't known yet.
        if item.info == nil {
            item.info = await Self.inspect(item)
            guard !Task.isCancelled else {
                item.status = .ready
                return nil
            }
        }
        // Chosen here, one file at a time, so that files compressed at once never pick the same.
        let output = settings.location.destination(
            for: item.url, pathExtension: settings.compression.outputExtension(for: item.url, info: item.info),
            excluding: runOutputs
        )
        runOutputs.insert(output)
        do {
            let result = try await Self.compressFile(item.url, to: output, item.password, settings) { fraction in
                Task { @MainActor in
                    guard item.status == .compressing else { return }
                    item.progress = fraction
                    self.updateRunProgress()
                }
            }
            item.progress = 1
            item.status = .done(result)
            item.profileName = settings.profileName
            item.compressedInfo = result.outputInfo
            let entry = HistoryEntry(kind: kind, result: result, profileName: settings.profileName)
            history.add(entry)
            if current === item { selectedHistoryID = entry.id }
            if result.keptOriginal { return nil }
            loadPreview(of: result.outputURL, for: item) { _, thumbnail in item.compressedThumbnail = thumbnail }
            return result.outputURL
        } catch CompressionError.cancelled {
            item.status = .ready
            item.progress = 0
        } catch CompressionError.passwordRequired {
            lock(item)
        } catch {
            item.status = .failed(error.localizedDescription)
        }
        return nil
    }

    nonisolated private static func inspect(_ item: MediaItem) async -> MediaInfo? {
        let (kind, url, password) = await (item.kind, item.url, item.password)
        let info = try? kind.module.inspect(url, password: password)
        return info?.isLocked == true ? nil : info
    }

    /// Compresses off the main actor, in the calling task, so that cancelling the task stops it.
    nonisolated private static func compressFile(
        _ url: URL, to output: URL, _ password: String?, _ settings: RunSettings,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> CompressionResult {
        try Compressor.compress(
            input: url, output: output, settings: settings.compression, password: password,
            keepOriginalIfLarger: settings.keepOriginal, replaceOriginal: settings.location == .replaceOriginal,
            progress: progress
        )
    }

    /// The run's progress, with each file weighed by its length (or its size when that isn't known).
    private func updateRunProgress() {
        guard isCompressing, !runItems.isEmpty else { return }
        var total = 0.0, done = 0.0
        for item in runItems {
            let weight = item.info?.duration ?? Double(max(item.originalSize, 1)) / 1_000_000
            total += weight
            switch item.status {
            case .compressing: done += weight * item.progress
            case .done, .failed, .locked: done += weight
            default: break
            }
        }
        runProgress = total > 0 ? done / total : 0
        runEstimate.update(fraction: runProgress)
        timeRemaining = runEstimate.remaining
    }
}
