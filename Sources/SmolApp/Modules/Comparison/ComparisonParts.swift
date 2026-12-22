import AppKit
import SmolModules
import SwiftUI

enum ComparisonArrangement: String { case sideBySide, slider }

enum ComparisonLayout {
    /// A little less than the window, but never wider than the screen, where macOS would cut it off.
    @MainActor static func width(in window: CGSize) -> CGFloat {
        let available = min(window.width, NSScreen.main?.visibleFrame.width ?? window.width)
        return min(max(available - 72, 560), 1520)
    }
}

/// What the two sides of a comparison are, above them.
struct ComparisonLabels: View {
    let item: MediaItem
    /// At the edges rather than above the middle of each half.
    var isApart = false

    var body: some View {
        if let result = item.result {
            HStack(spacing: 0) {
                ComparisonLabel(title: "Original", size: result.originalSize, info: item.info, alignment: isApart ? .leading : .center)
                ComparisonLabel(
                    title: "Compressed", size: result.compressedSize, info: item.compressedInfo, saved: result.savedFraction,
                    alignment: isApart ? .trailing : .center
                )
            }
            .padding(.vertical, 8)
        }
    }
}

struct ComparisonLabel: View {
    let title: String
    let size: Int64
    let info: MediaInfo?
    var saved: Double?
    var alignment = HorizontalAlignment.center

    var body: some View {
        VStack(alignment: alignment, spacing: 2) {
            HStack(spacing: 8) {
                Text(title).font(.headline)
                Text(Format.bytes(size)).foregroundStyle(.secondary).monospacedDigit()
                if let saved {
                    Text(Format.saved(saved))
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(.green))
                }
            }
            Text(info?.summary ?? " ").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: Alignment(horizontal: alignment, vertical: .center))
    }
}

struct ComparisonFooter: View {
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem

    var body: some View {
        HStack {
            Text(item.name)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(item.name)
            Spacer()
            Button("Show in Finder") {
                if let url = item.result?.outputURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            }
            Button("Done") { dismiss() }
                .keyboardShortcut(.defaultAction)
        }
        .padding(12)
    }
}

/// Closes a comparison with Escape, and plays it with the space bar and the arrow keys.
struct ComparisonKeys: ViewModifier {
    var players: SyncedPlayers?
    /// What the arrow keys do: -1 for left, 1 for right.
    var move: (Int) -> Void = { _ in }
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focusEffectDisabled()
            .focused($isFocused)
            .onKeyPress(.space) {
                guard let players else { return .ignored }
                players.togglePlayback()
                return .handled
            }
            .onKeyPress(keys: [.leftArrow], phases: [.down, .repeat]) { _ in press(-1) }
            .onKeyPress(keys: [.rightArrow], phases: [.down, .repeat]) { _ in press(1) }
            .onExitCommand { dismiss() }
            .onAppear { isFocused = true }
    }

    private func press(_ direction: Int) -> KeyPress.Result {
        guard players != nil else { return .ignored }
        move(direction)
        return .handled
    }
}

/// Moves through what is played; and picks which side to hear.
struct PlaybackPosition: View {
    @Bindable var players: SyncedPlayers
    /// The current time, written as suits the kind of file.
    let time: String

    var body: some View {
        Text(time)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .fixedSize()
        Slider(
            value: Binding(get: { players.time }, set: { players.seek(to: $0) }), in: 0...max(players.duration, 0.1)
        ) { Text("Position") }
            .labelsHidden()
        Text(MediaInfo.formatDuration(players.duration))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .fixedSize()
        Picker("Sound", selection: $players.listensToCompressed) {
            Text("Original").tag(false)
            Text("Compressed").tag(true)
        }
        .pickerStyle(.segmented)
        .fixedSize()
        .help("Which one to hear")
    }
}

struct PlaybackButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    init(_ title: String, _ symbol: String, action: @escaping () -> Void) {
        self.title = title
        self.symbol = symbol
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 20)
        }
        .help(title)
    }
}
