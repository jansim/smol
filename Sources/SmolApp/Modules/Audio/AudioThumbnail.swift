import AppKit
import SmolModules
import SwiftUI

extension Thumbnailer {
    /// The waveform, on a card in the color of audio files.
    static func audio(_ url: URL, size: CGFloat) -> NSImage? {
        let theme = MediaKind.audio.theme
        let card = NSSize(width: size, height: (size * 9 / 16).rounded())
        // Lists show the middle of it, which would be unreadable with this much detail.
        let detail = size < 200 ? 0.5 : 1
        guard let waveform = FFmpeg.locate()?.waveform(
            of: url, width: Int(card.width * 0.88 * detail), height: Int(card.height * 0.7), color: "#FFFFFF"
        ).flatMap(NSImage.init(data:)) else { return nil }
        return NSImage(size: card, flipped: false) { rect in
            let colors = [theme.strong[0], theme.strong[1], theme.strong[2]].map { NSColor($0.color) }
            NSGradient(colors: colors)?.draw(in: rect, angle: -60)
            waveform.draw(in: rect.insetBy(dx: rect.width * 0.06, dy: rect.height * 0.15))
            return true
        }
    }
}
