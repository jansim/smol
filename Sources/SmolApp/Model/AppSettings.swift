import AppKit
import Foundation
import Observation
import SmolModules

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
    /// The folders the user chose, by kind of file. Created when the first file is saved into one.
    private var outputFolders: [MediaKind: URL] {
        didSet { store(Dictionary(uniqueKeysWithValues: outputFolders.map { ($0.key.rawValue, $0.value.path) }), "outputFolders") }
    }
    var keepOriginalIfLarger: Bool { didSet { store(keepOriginalIfLarger, "keepOriginalIfLarger") } }
    var compressOnDrop: Bool { didSet { store(compressOnDrop, "compressOnDrop") } }
    var revealWhenDone: Bool { didSet { store(revealWhenDone, "revealWhenDone") } }

    init() {
        let d = UserDefaults.standard
        destination = d.string(forKey: "destination").flatMap(Destination.init) ?? .sameFolder
        suffix = d.string(forKey: "suffix") ?? Self.defaultSuffix
        let folders = d.dictionary(forKey: "outputFolders") as? [String: String] ?? [:]
        outputFolders = Dictionary(uniqueKeysWithValues: folders.compactMap { name, path in
            MediaKind(rawValue: name).map { ($0, URL(fileURLWithPath: path, isDirectory: true)) }
        })
        keepOriginalIfLarger = d.object(forKey: "keepOriginalIfLarger") as? Bool ?? true
        compressOnDrop = d.bool(forKey: "compressOnDrop")
        revealWhenDone = d.bool(forKey: "revealWhenDone")
    }

    func outputFolder(for kind: MediaKind) -> URL { outputFolders[kind] ?? Self.suggestedFolders(for: kind)[0] }

    func setOutputFolder(_ folder: URL, for kind: MediaKind) { outputFolders[kind] = folder }

    func outputLocation(for kind: MediaKind) -> OutputLocation {
        switch destination {
        case .sameFolder: .sameFolder(suffix: suffix.isEmpty ? Self.defaultSuffix : suffix)
        case .replace: .replaceOriginal
        case .folder: .folder(outputFolder(for: kind))
        }
    }

    /// Folders offered to save into: "Compressed" in the folder for this kind of file (such as Movies),
    /// that folder, Desktop and Downloads.
    static func suggestedFolders(for kind: MediaKind) -> [URL] {
        let fm = FileManager.default
        func folder(_ directory: FileManager.SearchPathDirectory, _ name: String) -> URL {
            fm.urls(for: directory, in: .userDomainMask).first
                ?? fm.homeDirectoryForCurrentUser.appendingPathComponent(name, isDirectory: true)
        }
        let home = switch kind {
        case .video: folder(.moviesDirectory, "Movies")
        case .audio: folder(.musicDirectory, "Music")
        case .image: folder(.picturesDirectory, "Pictures")
        case .pdf: folder(.documentDirectory, "Documents")
        }
        return [
            home.appendingPathComponent("Compressed", isDirectory: true), home,
            folder(.desktopDirectory, "Desktop"), folder(.downloadsDirectory, "Downloads"),
        ]
    }

    func chooseOutputFolder(for kind: MediaKind) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url { setOutputFolder(url, for: kind) }
    }

    /// Drops what can't be in a file name from a suffix being typed, and keeps it short.
    static func cleanSuffix(_ text: String) -> String {
        String(text.filter { !"/:\\\n".contains($0) }.prefix(24))
    }

    private func store(_ value: Any?, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }
}
