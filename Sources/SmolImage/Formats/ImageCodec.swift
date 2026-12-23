import Foundation
import SmolCore

/// Compresses images of one format.
protocol ImageCodec {
    /// Makes a file of this codec's format smaller. HEIC also takes other formats.
    static func compress(_ data: Data, settings: ImageSettings, progress: (Double) -> Void) throws -> Data
}

extension ImageFormat {
    var codec: any ImageCodec.Type {
        switch self {
        case .jpeg: JPEGCodec.self
        case .png: PNGCodec.self
        case .heic: HEICCodec.self
        }
    }

    /// The format of a file's content, by its first bytes.
    init?(of data: Data) {
        let start = [UInt8](data.prefix(12))
        if start.starts(with: [0xFF, 0xD8, 0xFF]) {
            self = .jpeg
        } else if start.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            self = .png
        } else if start.count == 12, String(decoding: start[4..<8], as: UTF8.self) == "ftyp",
                  ["heic", "heix", "heim", "heis", "mif1"].contains(String(decoding: start[8..<12], as: UTF8.self)) {
            self = .heic
        } else {
            return nil
        }
    }
}
