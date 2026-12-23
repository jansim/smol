import AppKit
import SmolModules
import SwiftUI
import UniformTypeIdentifiers

/// What the shared interface needs to know about a kind of file. Its settings, thumbnails and comparison
/// are in the folder of the same name.
struct KindLook {
    /// For the switcher.
    let title: String
    /// For titles: "Videos", "Audio Files".
    let pluralTitle: String
    let theme: Theme
    let symbol: String
    let dropSymbol: String
    /// The Finder's icon, for files without a picture.
    let icon: NSImage
    /// A file name to show where the compressed file goes before there is a file.
    let exampleName: String
    let compareHint: String
}

extension MediaKind {
    private static let looks: [MediaKind: KindLook] = [
        .video: KindLook(
            title: "Video", pluralTitle: "Videos", theme: .purple, symbol: "film.fill", dropSymbol: "film.circle.fill",
            icon: NSWorkspace.shared.icon(for: .movie), exampleName: "video.mp4",
            compareHint: "Play the original and the compressed video in sync"
        ),
        .audio: KindLook(
            title: "Audio", pluralTitle: "Audio Files", theme: .amber, symbol: "waveform", dropSymbol: "waveform.circle.fill",
            icon: NSWorkspace.shared.icon(for: .audio), exampleName: "audio.m4a",
            compareHint: "Listen to the original and the compressed audio in turns"
        ),
        .image: KindLook(
            title: "Images", pluralTitle: "Images", theme: .green, symbol: "photo.fill", dropSymbol: "photo.circle.fill",
            icon: NSWorkspace.shared.icon(for: .image), exampleName: "image.jpg",
            compareHint: "Look at the original and the compressed image closely"
        ),
        .pdf: KindLook(
            title: "PDF", pluralTitle: "PDFs", theme: .red, symbol: "doc.fill", dropSymbol: "doc.circle.fill",
            icon: NSWorkspace.shared.icon(for: .pdf), exampleName: "document.pdf",
            compareHint: "Read the original and the compressed PDF side by side"
        ),
    ]

    private var look: KindLook { Self.looks[self]! }
    var title: String { look.title }
    var pluralTitle: String { look.pluralTitle }
    var theme: Theme { look.theme }
    var symbol: String { look.symbol }
    var dropSymbol: String { look.dropSymbol }
    var icon: NSImage { look.icon }
    var exampleName: String { look.exampleName }
    var compareHint: String { look.compareHint }

    /// For buttons: "1 Image", "12 Images".
    func title(_ count: Int) -> String {
        "\(count) \(count == 1 ? String(pluralTitle.dropLast()) : pluralTitle)"
    }
}

/// The form for the settings of a kind of file.
struct SettingsForm: View {
    @Environment(Workspace.self) private var model

    var body: some View {
        Form {
            Group {
                switch model.kind {
                case .video: VideoSettingsForm(settings: model.binding(to: VideoSettings.self))
                case .audio: AudioSettingsForm(settings: model.binding(to: AudioSettings.self))
                case .image: ImageSettingsForm(settings: model.binding(to: ImageSettings.self))
                case .pdf: PDFSettingsForm(settings: model.binding(to: PDFSettings.self))
                }
            }
            .disabled(model.isCompressing)
        }
        .formStyle(.grouped)
    }
}

/// The original and the compressed file, compared in the way that suits their kind.
struct CompareView: View {
    let item: MediaItem
    /// The size of the window it's shown over.
    let windowSize: CGSize

    var body: some View {
        switch item.kind {
        case .video: VideoComparison(item: item, windowSize: windowSize)
        case .audio: AudioComparison(item: item, windowSize: windowSize)
        case .image: ImageComparison(item: item, windowSize: windowSize)
        case .pdf: PDFComparison(item: item, windowSize: windowSize)
        }
    }
}

/// Makes the picture a file is shown with.
enum Thumbnailer {
    /// At most `size` pixels wide and high. nil when the file has no picture, or is locked.
    static func thumbnail(
        of url: URL, kind: MediaKind, info: MediaInfo?, password: String? = nil, size: CGFloat
    ) async -> NSImage? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return switch kind {
        case .video: await video(url, duration: info?.duration, size: size)
        case .audio: audio(url, size: size)
        case .image: image(url, size: size)
        case .pdf: pdf(url, password: password, size: size)
        }
    }
}
