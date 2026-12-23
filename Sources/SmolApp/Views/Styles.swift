import SwiftUI

/// A prominent capsule button in the colors of the file type, with a soft glow and a little lift on hover.
struct CompressButtonStyle: ButtonStyle {
    enum Size { case regular, large }

    var size: Size = .regular

    func makeBody(configuration: Configuration) -> some View {
        CompressButton(configuration: configuration, size: size)
    }

    private struct CompressButton: View {
        let configuration: ButtonStyleConfiguration
        let size: Size
        @Environment(\.theme) private var theme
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
                            colors: isEnabled ? theme.gradient : [.gray.opacity(0.55), .gray.opacity(0.7)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
                        .brightness(pressed ? -0.08 : isHovering ? 0.05 : 0)
                }
                .clipShape(Capsule())
                .shadow(
                    color: isEnabled ? theme.base.opacity(isHovering ? 0.6 : 0.4) : .clear,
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
    let original: MediaItem.Original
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

extension MediaItem.Original {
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
