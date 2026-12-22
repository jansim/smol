import Foundation
import SmolCore
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

public enum MediaFinder {
    public struct File: Hashable, Sendable {
        public var url: URL
        public var kind: MediaKind
    }

    /// Expands the given files and folders into a flat list of the files smol can compress. Folders are
    /// searched recursively and their files listed in the Finder's order; a file given more than once is
    /// listed once.
    public static func files(in urls: [URL]) -> [File] {
        let fm = FileManager.default
        var result: [File] = []
        var seen = Set<String>()
        func add(_ url: URL) {
            guard let kind = kind(of: url), seen.insert(url.standardizedFileURL.path).inserted else { return }
            result.append(File(url: url, kind: kind))
        }
        for url in urls {
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                let enumerator = fm.enumerator(
                    at: url, includingPropertiesForKeys: nil,
                    options: [.skipsHiddenFiles, .skipsPackageDescendants]
                )
                let found = enumerator?.compactMap { $0 as? URL } ?? []
                found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }.forEach(add)
            } else {
                add(url)
            }
        }
        return result
    }

    /// The kind of a file, by its extension or else by the type the system knows it as; nil when smol
    /// can't compress it.
    public static func kind(of url: URL) -> MediaKind? {
        let ext = url.pathExtension.lowercased()
        if let kind = MediaKind.allCases.first(where: { $0.module.fileExtensions.contains(ext) }) { return kind }
        #if canImport(UniformTypeIdentifiers)
        if let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType {
            return MediaKind.allCases.first { kind in
                kind.module.contentTypes.compactMap { UTType($0) }.contains { type.conforms(to: $0) }
            }
        }
        #endif
        return nil
    }
}
