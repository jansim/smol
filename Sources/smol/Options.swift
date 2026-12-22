import SmolModules

/// A setting given on the command line. Each applies to the kinds of files that have it.
enum Option {
    case quality(Double)
    case resolution(Int)
    case fullResolution
    case format(String)
    case frameRate(Int)
    case hardware
    case audioBitrate(Int)
    case mono
    case grayscale
    case strip(String)
}

/// Settings that can be changed with options.
protocol Configurable {
    /// Applies an option, or returns false when it means nothing for these settings.
    mutating func apply(_ option: Option) -> Bool
}

extension VideoSettings: Configurable {
    mutating func apply(_ option: Option) -> Bool {
        switch option {
        case .quality(let value): quality = value
        case .resolution(let value): maxResolution = value
        case .fullResolution:
            maxResolution = nil
            return true
        case .format(let name):
            guard let codec = VideoCodec(rawValue: name == "h265" ? "hevc" : name) else { return false }
            self.codec = codec
        case .frameRate(let value): maxFrameRate = value
        case .hardware: hardwareEncoding = true
        case .audioBitrate(let value):
            audioBitrate = value
            return true
        case .strip("metadata"):
            removeMetadata = true
            return true
        case .strip("chapters"):
            removeChapters = true
            return true
        case .strip("subtitles"):
            removeSubtitles = true
            return true
        case .strip("audio"):
            removeAudio = true
            return true
        default: return false
        }
        // Changes to the picture mean that it's encoded again.
        reencodeVideo = true
        return true
    }
}

extension AudioSettings: Configurable {
    mutating func apply(_ option: Option) -> Bool {
        switch option {
        case .format(let name):
            guard let codec = AudioCodec(rawValue: name) else { return false }
            self.codec = codec
        case .audioBitrate(let value):
            bitrate = value
            if codec.isLossless { codec = .aac }
        case .mono: mono = true
        case .strip("metadata"): removeMetadata = true
        case .strip("cover"): removeCoverArt = true
        default: return false
        }
        return true
    }
}

extension ImageSettings: Configurable {
    mutating func apply(_ option: Option) -> Bool {
        switch option {
        case .quality(let value): quality = value
        case .resolution(let value): maxSize = value
        case .fullResolution:
            maxSize = nil
            return true
        case .format(let name):
            guard let format = ImageFormat(fileExtension: name) else { return false }
            self.format = format
        case .strip("metadata"):
            removeMetadata = true
            return true
        default: return false
        }
        recompress = true
        return true
    }
}

extension PDFSettings: Configurable {
    mutating func apply(_ option: Option) -> Bool {
        switch option {
        case .quality(let value):
            imageQuality = value
            compressImages = true
        case .resolution(let value):
            maxResolution = value
            compressImages = true
        case .fullResolution: maxResolution = nil
        case .grayscale: grayscale = true
        case .strip("metadata"): removeMetadata = true
        case .strip("editing-data"): removeEditingData = true
        case .strip("annotations"): removeAnnotations = true
        case .strip("bookmarks"): removeBookmarks = true
        case .strip("attachments"): removeAttachments = true
        case .strip("javascript"): removeJavaScript = true
        default: return false
        }
        return true
    }
}
