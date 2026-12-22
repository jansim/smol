import AppKit
import Foundation
import Observation
import SmolVidCore

@Observable
@MainActor
final class AppSettings {
    enum Destination: String, CaseIterable, Identifiable {
        case replace, sameFolder, folder
        var id: String { rawValue }
        var title: String {
            switch self {
            case .replace: "Replace Original"
            case .sameFolder: "Keep Both"
            case .folder: "Save to Folder"
            }
        }
    }

    static let defaultSuffix = "-compressed"

    var destination: Destination { didSet { store(destination.rawValue, "destination") } }
    var suffix: String { didSet { store(suffix, "suffix") } }
    /// Created when the first file is saved into it.
    var outputFolder: URL { didSet { store(outputFolder.path, "outputFolder") } }
    var keepOriginalIfLarger: Bool { didSet { store(keepOriginalIfLarger, "keepOriginalIfLarger") } }
    var compressOnDrop: Bool { didSet { store(compressOnDrop, "compressOnDrop") } }
    var revealWhenDone: Bool { didSet { store(revealWhenDone, "revealWhenDone") } }

    init() {
        let d = UserDefaults.standard
        destination = d.string(forKey: "destination").flatMap(Destination.init) ?? .sameFolder
        suffix = d.string(forKey: "suffix") ?? Self.defaultSuffix
        outputFolder = d.string(forKey: "outputFolder").map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? Self.suggestedFolders[0]
        keepOriginalIfLarger = d.object(forKey: "keepOriginalIfLarger") as? Bool ?? true
        compressOnDrop = d.bool(forKey: "compressOnDrop")
        revealWhenDone = d.bool(forKey: "revealWhenDone")
    }

    var outputLocation: OutputLocation {
        switch destination {
        case .sameFolder: .sameFolder(suffix: suffix.isEmpty ? Self.defaultSuffix : suffix)
        case .replace: .replaceOriginal
        case .folder: .folder(outputFolder)
        }
    }

    /// Folders offered to save into: "Compressed" in Movies, Movies, Desktop and Downloads.
    static let suggestedFolders: [URL] = {
        let fm = FileManager.default
        func folder(_ directory: FileManager.SearchPathDirectory, _ name: String) -> URL {
            fm.urls(for: directory, in: .userDomainMask).first
                ?? fm.homeDirectoryForCurrentUser.appendingPathComponent(name, isDirectory: true)
        }
        let movies = folder(.moviesDirectory, "Movies")
        return [
            movies.appendingPathComponent("Compressed", isDirectory: true), movies,
            folder(.desktopDirectory, "Desktop"), folder(.downloadsDirectory, "Downloads"),
        ]
    }()

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url { outputFolder = url }
    }

    /// Drops what can't be in a file name from a suffix being typed, and keeps it short.
    static func cleanSuffix(_ text: String) -> String {
        String(text.filter { !"/:\\\n".contains($0) }.prefix(24))
    }

    private func store(_ value: Any?, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }
}
