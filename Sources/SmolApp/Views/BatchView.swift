import AppKit
import SmolModules
import SwiftUI

/// Several files: each original on the left with its compressed version on the right.
struct BatchView: View {
    @Environment(Workspace.self) private var model
    @State private var selection = Set<MediaItem.ID>()
    /// Where a Shift-click range starts.
    @State private var anchor: MediaItem.ID?
    @State private var isNarrow = false

    var body: some View {
        VStack(spacing: 6) {
            BatchSummary()
                .frame(height: 76)
                .padding(.horizontal, 32)
            ScrollViewReader { scroller in
                ScrollView {
                    rows
                        .padding(4)
                        .background {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(.background.opacity(0.55))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                                }
                                .shadow(color: .black.opacity(0.06), radius: 3, y: 1)
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 14)
                }
                // Only bounce when there is something to scroll to.
                .scrollBounceBehavior(.basedOnSize)
                .mask {
                    // Fade rows out under the controls instead of cutting them off.
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: 12)
                    }
                }
                .onChange(of: compressingID) { _, id in
                    if let id { withAnimation { scroller.scrollTo(id) } }
                }
            }
        }
        .environment(\.isNarrow, isNarrow)
        .onGeometryChange(for: Bool.self) { $0.size.width < 560 } action: { isNarrow = $0 }
        .frame(maxWidth: 980, maxHeight: .infinity)
        .frame(maxWidth: .infinity)
        .focusable()
        .focusEffectDisabled()
        .onDeleteCommand {
            guard !model.isCompressing else { return }
            items(selection).forEach(model.remove)
            selection = []
        }
        .onChange(of: model.items.map(\.id)) { _, ids in
            selection.formIntersection(ids)
        }
    }

    private var compressingID: MediaItem.ID? { model.items.first { $0.status == .compressing }?.id }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                if index > 0 {
                    Divider().padding(.leading, 64).padding(.trailing, 8)
                }
                BatchRow(item: item, isSelected: selection.contains(item.id))
                    .contentShape(.rect)
                    // The double-click runs alongside the single click rather than ahead of it,
                    // so selecting doesn't wait to see whether a second click follows.
                    .onTapGesture { click(item) }
                    .simultaneousGesture(TapGesture(count: 2).onEnded { open(item) })
                    .contextMenu { menu(for: item) }
                    .id(item.id)
            }
        }
    }

    /// Click selects one row, Command-click toggles a row, Shift-click selects a range.
    private func click(_ item: MediaItem) {
        // The second click of a double-click opens; the first already selected.
        guard (NSApp.currentEvent?.clickCount ?? 1) < 2 else { return }
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selection.remove(item.id) == nil { selection.insert(item.id) }
            anchor = item.id
        } else if flags.contains(.shift), let anchor,
                  let from = model.items.firstIndex(where: { $0.id == anchor }),
                  let to = model.items.firstIndex(where: { $0.id == item.id }) {
            selection = Set(model.items[min(from, to)...max(from, to)].map(\.id))
        } else {
            selection = [item.id]
            anchor = item.id
        }
    }

    /// The menu acts on the selection when the row is part of it, else on the row alone.
    @ViewBuilder private func menu(for item: MediaItem) -> some View {
        let items = selection.contains(item.id) ? items(selection) : [item]
        Button("Open") { items.forEach(open) }
        FileActions(items: items)
        Divider()
        Button("Remove from List") {
            items.forEach(model.remove)
            selection.subtract(items.map(\.id))
        }
        .disabled(model.isCompressing)
    }

    private func items(_ ids: Set<MediaItem.ID>) -> [MediaItem] {
        model.items.filter { ids.contains($0.id) }
    }

    /// Opens the compressed file once there is one, the original before.
    private func open(_ item: MediaItem) {
        NSWorkspace.shared.open(item.result?.outputURL ?? item.url)
    }
}

private extension EnvironmentValues {
    /// Whether the rows have so little space that they only show the original's picture.
    @Entry var isNarrow = false
}

/// Menu items for files that were compressed, or will be.
private struct FileActions: View {
    @Environment(Workspace.self) private var model
    let items: [MediaItem]

    var body: some View {
        let compressed = items.compactMap(\.result).filter { !$0.keptOriginal }
        let originals = items.filter { !$0.original.isGone }
        Button("Show Compressed in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting(compressed.map(\.outputURL))
        }
        .disabled(compressed.isEmpty)
        Button("Show Original in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting(originals.map { $0.result?.originalURL ?? $0.url })
        }
        .disabled(originals.isEmpty)
        Divider()
        Button("Compare") { model.compareItem = items.first }
            .disabled(items.count != 1 || !items.allSatisfy(model.canCompare))
        let revertible = items.filter(model.canRevert)
        Button(revertible.count > 1 ? "Revert \(revertible.count) Files to Originals" : "Revert to Original") {
            model.revert(revertible)
        }
        .disabled(revertible.isEmpty)
    }
}

/// The columns shared by the summary and the rows: original, dots, compressed, button.
private struct BatchColumns<Original: View, Middle: View, Compressed: View, Accessory: View>: View {
    /// As wide as the rows' dots, or nil for as wide as needed.
    var middleWidth: CGFloat? = 42
    @ViewBuilder var original: Original
    @ViewBuilder var middle: Middle
    @ViewBuilder var compressed: Compressed
    @ViewBuilder var accessory: Accessory
    @Environment(\.isNarrow) private var isNarrow

    var body: some View {
        HStack(spacing: isNarrow ? 10 : 14) {
            original.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            middle.fixedSize().frame(width: middleWidth)
            compressed.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            accessory.frame(width: 24)
        }
        .monospacedDigit()
    }
}

/// How many files there are, and what compressing them saved.
private struct BatchSummary: View {
    @Environment(Workspace.self) private var model
    @Environment(\.isNarrow) private var isNarrow

    var body: some View {
        let items = model.items
        let before = items.reduce(Int64(0)) { $0 + $1.originalSize }
        let after = items.reduce(Int64(0)) { $0 + ($1.result?.compressedSize ?? $1.originalSize) }
        let phase = model.phase
        BatchColumns(middleWidth: isNarrow ? nil : 42) {
            text(model.kind.count(items.count), isMuted: false, isIndented: true) {
                let gone = phase == .done ? model.goneCount : 0
                if gone > 0 {
                    let label = gone == items.count ? "originals deleted" : "\(gone) deleted"
                    // The size gives way when there's no room for both.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 0) {
                            Text(Format.bytes(before) + ", ")
                            deleted(label)
                        }
                        deleted(label)
                    }
                } else {
                    Text(Format.bytes(before))
                }
            }
        } middle: {
            switch phase {
            case .done:
                VStack(spacing: 3) {
                    Text(Format.saved(before > 0 ? Double(max(0, before - after)) / Double(before) : 0))
                        .font(.largeTitle.weight(.bold))
                    Text("\(Format.bytes(max(0, before - after))) saved")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            case .running:
                VStack(spacing: 3) {
                    Text("\(model.runPosition) of \(model.runCount)").font(.title3.weight(.semibold))
                    if before > after {
                        Text("\(Format.bytes(before - after)) saved").font(.caption).foregroundStyle(.secondary)
                    }
                }
            default:
                SqueezeDots()
            }
        } compressed: {
            switch phase {
            case .done: text(Format.bytes(after), isMuted: false) { Text(place) }
            case .running:
                text("Compressing…", isMuted: true) { Text(place) }
            default: text("Compressed", isMuted: true) { Text(place) }
            }
        } accessory: {
            Color.clear.frame(height: 1)
        }
    }

    private func text(_ title: String, isMuted: Bool, isIndented: Bool = false, @ViewBuilder details: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(isMuted ? .secondary : .primary)
            details()
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        // Lines up with the names below, right of their pictures.
        .padding(.leading, isIndented || !isNarrow ? BatchRow.thumbnailSize.width + BatchRow.spacing : 0)
    }

    private func deleted(_ label: String) -> some View {
        Text(label)
            .fontWeight(.semibold)
            .foregroundStyle(.red)
    }

    private var place: String {
        switch model.settings.destination {
        case .replace: "In place of the originals"
        case .sameFolder: "Next to the originals"
        case .folder: "In the folder \(model.settings.outputFolder(for: model.kind).lastPathComponent)"
        }
    }
}

private struct BatchRow: View {
    static let thumbnailSize = CGSize(width: 40, height: 40)
    static let spacing: CGFloat = 12

    @Environment(Workspace.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.isNarrow) private var isNarrow
    let item: MediaItem
    let isSelected: Bool
    @State private var isHovering = false

    var body: some View {
        BatchColumns {
            original
        } middle: {
            SqueezeDots(state: item.status == .compressing ? .active : item.result != nil ? .done : .idle)
        } compressed: {
            compressed
        } accessory: {
            accessory
        }
        .padding(.horizontal, 8)
        .frame(height: 56)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? theme.base.opacity(0.18) : isHovering ? Color.primary.opacity(0.05) : .clear)
        }
        .onHover { isHovering = $0 }
    }

    private var original: some View {
        HStack(spacing: Self.spacing) {
            Thumbnail(image: item.thumbnail ?? item.compressedThumbnail, kind: item.kind)
                .opacity(item.original.isGone ? 0.25 : item.original == .inTrash ? 0.45 : 1)
                .overlay(alignment: .bottomTrailing) {
                    if item.result != nil {
                        OriginalBadge(original: item.original, size: 18).offset(x: 6, y: 4)
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(item.original.isGone ? .secondary : .primary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.url.path(percentEncoded: false))
                // The size gives way when there's no room for both.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 9) {
                        Text([Format.bytes(item.originalSize), item.info?.detail]
                            .compactMap { $0 }.joined(separator: " · "))
                        goneText
                    }
                    goneText
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
        }
    }

    @ViewBuilder private var goneText: some View {
        if item.result != nil, item.original.isGone {
            Text(item.original == .deleted ? "Deleted" : "Missing")
                .fontWeight(.semibold)
                .foregroundStyle(.red)
        }
    }

    private var compressed: some View {
        HStack(spacing: Self.spacing) {
            if isNarrow {
                EmptyView()
            } else if item.result != nil {
                Thumbnail(image: item.compressedThumbnail ?? item.thumbnail, kind: item.kind)
            } else {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                    .frame(width: Self.thumbnailSize.width, height: Self.thumbnailSize.height)
            }
            VStack(alignment: .leading, spacing: 2) {
                outputName
                    .font(.body.weight(.medium))
                    .foregroundStyle(item.result == nil ? .secondary : .primary)
                status
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }

    /// The new name, whose ending stays visible when it's cut short.
    @ViewBuilder private var outputName: some View {
        if let result = item.result {
            Text(result.outputURL.lastPathComponent)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(result.outputURL.path(percentEncoded: false))
        } else {
            let parts = model.outputNameParts(for: item.url, info: item.info)
            HStack(spacing: 0) {
                Text(parts.base).lineLimit(1).truncationMode(.tail)
                Text(parts.suffix + parts.ext).lineLimit(1).truncationMode(.middle).layoutPriority(1)
            }
            .help(parts.base + parts.suffix + parts.ext)
        }
    }

    @ViewBuilder private var status: some View {
        switch item.status {
        case .ready:
            // Files from several folders may have the same name.
            Text((item.url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                .truncationMode(.head)
        case .locked:
            Button { model.unlockItem = item } label: { Label("Unlock…", systemImage: "lock.fill") }
                .buttonStyle(.plain)
                .foregroundStyle(theme.text)
                .help("The file is protected with a password")
        case .waiting:
            Label("Waiting", systemImage: "clock").foregroundStyle(.tertiary)
        case .compressing:
            HStack(spacing: 8) {
                ProgressView(value: item.progress)
                    .progressViewStyle(.linear)
                    .tint(theme.base)
                    .frame(maxWidth: 110)
                Text(Format.percent(item.progress))
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).help(message)
        case .done(let result) where result.keptOriginal:
            Text("Already optimal, original kept")
        case .done(let result):
            HStack(spacing: 8) {
                Text(Format.bytes(result.compressedSize))
                Text(Format.saved(result.savedFraction))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.text)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(theme.base.opacity(0.15)))
                    .fixedSize()
            }
        }
    }

    @ViewBuilder private var accessory: some View {
        if model.isCompressing {
            if item.result != nil {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(theme.text)
                    .accessibilityLabel("Done")
            } else {
                Color.clear.frame(height: 1)
            }
        } else if item.result != nil {
            Menu {
                FileActions(items: [item])
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 28)
                    .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel("More for \(item.name)")
        } else {
            Button { model.remove(item) } label: {
                Label("Remove \(item.name)", systemImage: "xmark")
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Remove from the list")
        }
    }
}

/// A file's picture, cropped to a square tile; the icon of its kind as it is when there is none.
struct Thumbnail: View {
    let image: NSImage?
    let kind: MediaKind
    var size = BatchRow.thumbnailSize

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size.width, height: size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
                    }
            } else {
                Image(nsImage: kind.icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: size.width, height: size.height)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Two rows of dots that get smaller from left to right, with a soft wave while a file is compressed.
struct SqueezeDots: View {
    enum State { case idle, active, done }

    var state = State.idle
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let sizes: [CGFloat] = [8, 6.5, 5]

    var body: some View {
        TimelineView(.animation(paused: state != .active || reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { column in
                    if column > 0 { Spacer(minLength: 0) }
                    VStack(spacing: Self.sizes[column]) {
                        dot(column, 0, time)
                        dot(column, 1, time)
                    }
                }
            }
            .frame(width: 42)
        }
        .accessibilityHidden(true)
    }

    private func dot(_ column: Int, _ row: Int, _ time: TimeInterval) -> some View {
        let size = Self.sizes[column]
        let wave = reduceMotion ? 1 : pow(0.5 + 0.5 * sin(time * 3.4 - Double(column) * 0.95 - Double(row) * 0.5), 2)
        return RoundedRectangle(cornerRadius: size * 0.28)
            .fill(state == .done ? theme.light.opacity(0.7) : Color.secondary.opacity(0.35))
            .overlay {
                if state == .active {
                    RoundedRectangle(cornerRadius: size * 0.28).fill(theme.base).opacity(wave)
                }
            }
            .frame(width: size, height: size)
    }
}
