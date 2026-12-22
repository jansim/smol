import SwiftUI

/// SmolVid's signature purples, shared by the dial and the Compress button.
enum Theme {
    static let lavender = Color(red: 0.78, green: 0.56, blue: 1.0)
    static let violet = Color(red: 0.58, green: 0.33, blue: 0.95)
    static let grape = Color(red: 0.42, green: 0.20, blue: 0.82)

    static let purples: [Color] = [lavender, violet, grape]
}

/// A prominent, purple capsule button with a soft glow and a little lift on hover.
struct CompressButtonStyle: ButtonStyle {
    enum Size { case regular, large }

    var size: Size = .regular

    func makeBody(configuration: Configuration) -> some View {
        CompressButton(configuration: configuration, size: size)
    }

    private struct CompressButton: View {
        let configuration: ButtonStyleConfiguration
        let size: Size
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovering = false

        var body: some View {
            let pressed = configuration.isPressed
            configuration.label
                .font(.system(size: size == .large ? 17 : 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(isEnabled ? 1 : 0.7))
                .padding(.horizontal, size == .large ? 28 : 16)
                .padding(.vertical, size == .large ? 12 : 6)
                .background {
                    Capsule()
                        .fill(LinearGradient(
                            colors: isEnabled ? [Theme.lavender, Theme.violet, Theme.grape] : [.gray.opacity(0.55), .gray.opacity(0.7)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
                        .brightness(pressed ? -0.08 : isHovering ? 0.05 : 0)
                }
                .clipShape(Capsule())
                .shadow(
                    color: isEnabled ? Theme.violet.opacity(isHovering ? 0.6 : 0.4) : .clear,
                    radius: isHovering ? 9 : 5,
                    y: 2
                )
                .scaleEffect(pressed ? 0.95 : isHovering && isEnabled ? 1.04 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: pressed)
                .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isHovering)
                .animation(.easeInOut(duration: 0.2), value: isEnabled)
                .onHover { isHovering = $0 }
        }
    }
}

/// A round badge overlapping the corner of an original that was replaced: in the Trash, or gone from it.
struct OriginalBadge: View {
    let original: VideoItem.Original
    var size: CGFloat = 32

    var body: some View {
        if original != .present {
            Image(systemName: original.isGone ? "questionmark" : "trash.fill")
                .font(.system(size: size * 0.47, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .background(Circle().fill(original.color.gradient))
                .overlay(Circle().strokeBorder(.white, lineWidth: size / 16))
                .shadow(color: .black.opacity(0.3), radius: size / 16, y: size / 32)
                .help(original.label)
                .accessibilityLabel(original.label)
        }
    }
}

extension VideoItem.Original {
    /// What happened to the original, for a file that was compressed.
    var label: String {
        switch self {
        case .present: ""
        case .inTrash: "In Trash"
        case .deleted: "Original deleted"
        case .missing: "Missing"
        }
    }

    var color: Color { isGone ? .red : .orange }
}

enum Format {
    static func bytes(_ count: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        // "0 KB" rather than "Zero KB".
        formatter.allowsNonnumericFormatting = false
        return formatter.string(fromByteCount: count)
    }

    static func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    /// "−89%", for how much smaller a file got.
    static func saved(_ fraction: Double) -> String { "−" + percent(fraction) }

    /// "0:09.04": minutes, seconds and the frame within the second.
    static func timecode(_ seconds: Double, frameRate: Double) -> String {
        let rate = max(1, Int(frameRate.rounded()))
        let frame = max(0, Int((seconds * frameRate + 0.001).rounded(.down)))
        let whole = Int(Double(frame) / frameRate)
        let rest = min(rate - 1, max(0, frame - Int((Double(whole) * frameRate).rounded(.up))))
        return String(format: "%d:%02d.%02d", whole / 60, whole % 60, rest)
    }

    /// "About 40 seconds remaining", rounded so that it doesn't change every moment.
    static func timeRemaining(_ seconds: TimeInterval) -> String {
        let rounded = seconds < 60 ? max(5, (seconds / 5).rounded(.up) * 5) : (seconds / 60).rounded() * 60
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.maximumUnitCount = 2
        formatter.includesApproximationPhrase = true
        formatter.includesTimeRemainingPhrase = true
        return formatter.string(from: rounded) ?? ""
    }
}
