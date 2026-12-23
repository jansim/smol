import AppKit
import Observation
import SmolModules
import UniformTypeIdentifiers

/// The app: which kind of file the window shows, and a workspace for each.
///
/// Every kind keeps its files, profile and run while another one is shown. Files of several kinds are
/// never in one list (yet): dropped files go to the workspace of their kind.
@Observable
@MainActor
final class AppModel {
    static let shared = AppModel()

    /// The kind of file the window shows, picked at its top.
    var kind: MediaKind {
        didSet {
            UserDefaults.standard.set(kind.rawValue, forKey: "kind")
            // The keyboard's focus stays behind in what isn't shown anymore; else it moves on to the suffix.
            if kind != oldValue { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
    }
    /// Files that were dropped together with those that were added, but are of another kind.
    private(set) var leftovers: [MediaKind: [URL]] = [:]

    let settings = AppSettings()
    let history = History()
    let tools = Tools()
    let workspaces: [MediaKind: Workspace]

    /// The workspace the window shows.
    var workspace: Workspace { self[kind] }

    subscript(kind: MediaKind) -> Workspace { workspaces[kind]! }

    /// Set when the app should quit once all runs have stopped.
    private var quitAfterRuns = false

    private init() {
        kind = UserDefaults.standard.string(forKey: "kind").flatMap(MediaKind.init) ?? .video
        workspaces = Dictionary(uniqueKeysWithValues: MediaKind.allCases.map { [settings, history, tools] in
            ($0, Workspace(kind: $0, settings: settings, history: history, tools: tools))
        })
        for workspace in workspaces.values {
            workspace.runEnded = { [weak self] in self?.runEnded() }
        }
    }

    // MARK: Files

    /// Adds the files among `urls` that can be compressed, including those in folders, and shows their
    /// kind. When there are several kinds, the one that is shown goes first, else the most frequent one;
    /// the others are offered afterwards.
    @discardableResult
    func add(_ urls: [URL]) -> Bool {
        var found: [MediaKind: [URL]] = [:]
        for (kind, files) in Dictionary(grouping: MediaFinder.files(in: urls), by: \.kind) {
            let new = self[kind].withoutOutputs(files.map(\.url), given: urls)
            if !new.isEmpty { found[kind] = new }
        }
        let most = MediaKind.allCases.max { found[$0, default: []].count < found[$1, default: []].count }
        let target = found[kind] == nil ? most ?? kind : kind
        guard let files = found[target], self[target].add(files) else {
            NSSound.beep()
            return false
        }
        kind = target
        leftovers = found.filter { $0.key != target }
        return true
    }

    /// Shows a kind and adds the files of it that were left over.
    func addLeftovers(_ kind: MediaKind) {
        guard let files = leftovers[kind], self[kind].add(files) else { return NSSound.beep() }
        leftovers[kind] = nil
        self.kind = kind
    }

    func dismissLeftovers() { leftovers = [:] }

    func openPanel() {
        let panel = NSOpenPanel()
        let types = MediaKind.allCases.flatMap { kind in
            kind.module.contentTypes.compactMap { UTType($0) }
                + kind.module.fileExtensions.sorted().compactMap { UTType(filenameExtension: $0) }
        }
        panel.allowedContentTypes = types + [.folder]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.message = "Choose videos, audio, images or PDFs, or folders with them"
        panel.prompt = "Open"
        if panel.runModal() == .OK { add(panel.urls) }
    }

    /// The Trash may have been emptied, or ffmpeg installed, while another app was active.
    func refresh() {
        for workspace in workspaces.values { workspace.locateOriginals() }
        locateFFmpeg()
    }

    func locateFFmpeg() {
        guard tools.locate() else { return }
        for workspace in workspaces.values where workspace.kind.module.usesFFmpeg { workspace.retryUnread() }
    }

    // MARK: Quitting

    var isCompressing: Bool { workspaces.values.contains { $0.isCompressing } }

    /// Asks whether to stop when the app is about to quit during a run; quits once everything has stopped.
    func shouldTerminate() -> NSApplication.TerminateReply {
        guard isCompressing else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "Stop compressing and quit?"
        alert.informativeText = "Files that aren’t done yet stay as they are."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        // It may have finished while the question was shown.
        guard isCompressing else { return .terminateNow }
        quitAfterRuns = true
        for workspace in workspaces.values { workspace.cancel() }
        return .terminateLater
    }

    private func runEnded() {
        if quitAfterRuns {
            if !isCompressing { NSApp.reply(toApplicationShouldTerminate: true) }
        } else if !NSApp.isActive {
            NSApp.requestUserAttention(.informationalRequest)
        }
    }
}

/// Programs that are used but not part of the app.
@Observable
@MainActor
final class Tools {
    /// Compresses videos and audio; nil when it isn't installed.
    private(set) var ffmpeg = FFmpeg.locate()

    /// Looks for them again; returns whether something changed.
    func locate() -> Bool {
        let found = FFmpeg.locate()
        guard found != ffmpeg else { return false }
        ffmpeg = found
        return true
    }
}
