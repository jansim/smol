@_exported import SmolAudio
@_exported import SmolCore
@_exported import SmolFFmpeg
@_exported import SmolImage
@_exported import SmolPDF
@_exported import SmolVideo

extension MediaKind {
    /// The module that compresses this kind of file. This is the one place that lists them all.
    public var module: any CompressionSettings.Type {
        switch self {
        case .video: VideoSettings.self
        case .audio: AudioSettings.self
        case .image: ImageSettings.self
        case .pdf: PDFSettings.self
        }
    }
}
