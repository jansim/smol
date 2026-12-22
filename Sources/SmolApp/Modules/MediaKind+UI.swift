import AppKit
import SmolModules
import SwiftUI
import UniformTypeIdentifiers

/// What the shared interface needs to know about each kind of file. Its settings, thumbnails and
/// comparison are in the folder of the same name.
extension MediaKind {
    /// For the switcher.
    var title: String {
        switch self {
        case .video: "Video"
        case .audio: "Audio"
        case .image: "Images"
        case .pdf: "PDF"
        }
    }

    /// For titles: "Videos", "Audio Files".
    var pluralTitle: String {
        switch self {
        case .video: "Videos"
        case .audio: "Audio Files"
        case .image: "Images"
        case .pdf: "PDFs"
        }
    }

    /// For buttons: "1 Image", "12 Images".
    func title(_ count: Int) -> String {
        "\(count) \(count == 1 ? String(pluralTitle.dropLast()) : pluralTitle)"
    }

    var theme: Theme {
        switch self {
        case .video: .purple
        case .audio: .amber
        case .image: .green
        case .pdf: .red
        }
    }

    var symbol: String {
        switch self {
        case .video: "film.fill"
        case .audio: "waveform"
        case .image: "photo.fill"
        case .pdf: "doc.fill"
        }
    }

    var dropSymbol: String {
        switch self {
        case .video: "film.circle.fill"
        case .audio: "waveform.circle.fill"
        case .image: "photo.circle.fill"
        case .pdf: "doc.circle.fill"
        }
    }

    /// The Finder's icon, for files without a picture.
    var icon: NSImage { Self.icons[self]! }

    private static let icons: [MediaKind: NSImage] = [
        .video: NSWorkspace.shared.icon(for: .movie), .audio: NSWorkspace.shared.icon(for: .audio),
        .image: NSWorkspace.shared.icon(for: .image), .pdf: NSWorkspace.shared.icon(for: .pdf),
    ]

    /// A file name to show where the compressed file goes before there is a file.
    var exampleName: String {
        switch self {
        case .video: "video.mp4"
        case .audio: "audio.m4a"
        case .image: "image.jpg"
        case .pdf: "document.pdf"
        }
    }

    var compareHint: String {
        switch self {
        case .video: "Play the original and the compressed video in sync"
        case .audio: "Listen to the original and the compressed audio in turns"
        case .image: "Look at the original and the compressed image closely"
        case .pdf: "Read the original and the compressed PDF side by side"
        }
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
