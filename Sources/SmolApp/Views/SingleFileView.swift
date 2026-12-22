import AppKit
import QuickLook
import SmolModules
import SwiftUI

/// The window without a file, or with one: the original turning into its compressed version, with their
/// names and sizes below.
struct SingleFileView: View {
    @Environment(AppModel.self) private var app
    @Environment(Workspace.self) private var model
    @Environment(\.theme) private var theme
    let item: MediaItem?

    /// The original or the compressed file, picked with a click; Space previews it.
    @State private var selectedFile: URL?
    @State private var quickLookURL: URL?
    @FocusState private var isFocused: Bool

    var body: some View {
        GeometryReader { proxy in
            content(in: proxy.size)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .background { if item == nil { dropFrame } }
        .contentShape(.rect)
        .onTapGesture { selectedFile = nil }
        .onChange(of: item?.id) { selectedFile = nil }
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onKeyPress(.space) { togglePreview() }
        .onDeleteCommand { if selectedFile != nil { model.close() } }
        .quickLookPreview($quickLookURL)
    }

    /// The pictures with their captions, shrunk in a small window rather than setting its minimum size.
    private func content(in size: CGSize) -> some View {
        let isTiny = size.height < 300, width = size.width
        let captionHeight: CGFloat = isTiny ? 74 : 104
        let fit = min((width - (item == nil ? 72 : 32)) / StageGeometry.size.width, (size.height - captionHeight - 16) / StageGeometry.size.height)
        let scale = min(max(fit, 0.5), 1.4)
        let columnWidth = max(276 * scale, min(218, 372 * scale - 8, width - 16 - 372 * scale))
        return VStack(spacing: 8) {
            stage(scale)
            HStack(alignment: .top, spacing: 372 * scale - columnWidth) {
                originalCaption(isTiny).frame(width: columnWidth)
                compressedCaption(isTiny).frame(width: columnWidth)
            }
            .multilineTextAlignment(.center)
            .frame(height: captionHeight, alignment: .top)
        }
    }

    private var dropFrame: some View {
        RoundedRectangle(cornerRadius: 16)
            .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            .foregroundStyle(.secondary.opacity(0.35))
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
    }

    // MARK: Stage

    private func stage(_ scale: CGFloat) -> some View {
        let picture = StageGeometry.pictureSize(for: proportions)
        return ZStack(alignment: .topLeading) {
            StageCanvas(
                stage: canvasStage, progress: item?.progress ?? 0, original: item?.original ?? .present,
                before: item?.thumbnail, after: item?.compressedThumbnail, placeholder: model.kind.icon,
                pictureSize: picture, scale: scale
            )
            .id(item?.id)
            if let item {
                hitArea(originalURL(item), picture, StageGeometry.leftCenter, scale, isAvailable: !item.original.isGone)
                if let result = item.result, !result.keptOriginal {
                    hitArea(result.outputURL, picture, StageGeometry.rightCenter, scale, isAvailable: true)
                }
                if item.result != nil {
                    OriginalBadge(original: item.original)
                        .position(
                            x: (StageGeometry.leftCenter.x + picture.width / 2) * scale - 4,
                            y: (StageGeometry.leftCenter.y + picture.height / 2) * scale - 10
                        )
                }
                middle(item, scale)
                    .position(x: StageGeometry.size.width * scale / 2, y: StageGeometry.size.height * scale / 2)
            } else {
                dropCard(scale)
                    .offset(x: 19 * scale, y: 34 * scale)
            }
        }
        .frame(width: StageGeometry.size.width * scale, height: StageGeometry.size.height * scale)
    }

    private var canvasStage: StageCanvas.Stage {
        guard let item else { return .empty }
        return switch item.status {
        case .ready, .locked, .failed: .ready
        case .waiting, .compressing: .running
        case .done: .done
        }
    }

    private var proportions: CGSize? {
        if let info = item?.info, let width = info.width, let height = info.height { return CGSize(width: width, height: height) }
        return (item?.thumbnail ?? item?.compressedThumbnail)?.size
    }

    private func originalURL(_ item: MediaItem) -> URL { item.result?.originalURL ?? item.url }

    /// Lies over a picture of the stage and makes it work like a file.
    private func hitArea(_ url: URL, _ size: CGSize, _ center: CGPoint, _ scale: CGFloat, isAvailable: Bool) -> some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(.clear)
            .strokeBorder(selectedFile == url ? theme.base : .clear, lineWidth: 3)
            .contentShape(.rect)
            .onTapGesture { select(url, isAvailable) }
            .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
            .contextMenu {
                if isAvailable {
                    Button("Quick Look") { quickLookURL = url }
                    Button("Open") { NSWorkspace.shared.open(url) }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    Divider()
                }
                if let item, model.canRevert(item) {
                    Button("Revert to Original") { model.revert([item]) }
                }
                Button("Close") { model.close() }
                    .disabled(model.isCompressing)
            }
            .help(isAvailable ? url.path : "\(url.path)\nThe file no longer exists.")
            .frame(width: size.width * scale + 10, height: size.height * scale + 10)
            .position(x: center.x * scale, y: center.y * scale)
            .accessibilityElement()
            .accessibilityLabel(url.lastPathComponent)
            .accessibilityAddTraits(.isButton)
    }

    private func dropCard(_ scale: CGFloat) -> some View {
        VStack(spacing: 8) {
            if scale > 0.75 {
                Image(systemName: model.kind.dropSymbol)
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(theme.base)
            }
            Text("Drop \(model.kind.pluralTitle) or\nFolders Anywhere")
                .font(scale > 0.75 ? .title3.weight(.semibold) : .headline)
                .multilineTextAlignment(.center)
            Button("Choose Files…") { app.openPanel() }
                .controlSize(scale > 0.75 ? .large : .regular)
        }
        .frame(width: 238 * scale, height: 184 * scale)
    }

    /// What compressing did, once it's done; before, how to unlock a protected file.
    @ViewBuilder private func middle(_ item: MediaItem, _ scale: CGFloat) -> some View {
        if item.status == .locked {
            Button { model.unlockItem = item } label: { Label("Unlock…", systemImage: "lock.fill") }
                .controlSize(scale < 0.75 ? .regular : .large)
                .help("The file is protected with a password")
        } else if let result = item.result {
            VStack(spacing: 4) {
                if let name = item.profileName {
                    Label(name, systemImage: "gauge.with.dots.needle.50percent")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help("Compressed with the “\(name)” profile")
                }
                if result.keptOriginal {
                    Text("Already optimal").font(.callout.weight(.medium))
                    Text("The original was kept.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(Format.saved(result.savedFraction))
                        .font((scale < 0.75 ? Font.title : .largeTitle).weight(.bold))
                        .fixedSize()
                    Text("\(Format.bytes(result.savedBytes)) saved")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Compare") { model.compareItem = item }
                        .controlSize(scale < 0.75 ? .small : .regular)
                        .disabled(!model.canCompare(item))
                        .padding(.top, 4)
                        .help(model.kind.compareHint)
                }
            }
            .monospacedDigit()
            .multilineTextAlignment(.center)
            .frame(width: max(132 * scale, 96))
            .transition(.opacity.animation(.easeIn(duration: 0.3).delay(0.5)))
        }
    }

    // MARK: Captions

    @ViewBuilder private func originalCaption(_ isTiny: Bool) -> some View {
        VStack(spacing: 4) {
            if let item {
                name(Text(item.name), isTiny).help(item.url.path)
                size(item.originalSize)
                if let info = item.info, !(isTiny && item.original != .present) { details(info.summary) }
                if item.original != .present {
                    Text(item.original.label)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(item.original.color)
                }
            } else {
                name(Text("Original"), isTiny).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func compressedCaption(_ isTiny: Bool) -> some View {
        let url = item?.url ?? URL(fileURLWithPath: "/" + model.kind.exampleName)
        VStack(spacing: 4) {
            name(outputName(for: url), isTiny).foregroundStyle(item?.result == nil ? .secondary : .primary)
            if let item, let result = item.result {
                size(result.compressedSize)
                if let info = item.compressedInfo, !result.keptOriginal, !isTiny { details(info.summary) }
            }
            if let failure = item?.failure {
                Label(failure, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(3)
                    .help(failure)
            } else {
                details(place)
            }
        }
    }

    private func size(_ bytes: Int64) -> some View {
        Text(Format.bytes(bytes)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
    }

    private func name(_ text: Text, _ isTiny: Bool) -> some View {
        text
            .font(.callout.weight(.medium))
            .lineLimit(isTiny ? 1 : 2)
            .truncationMode(.middle)
    }

    private func details(_ text: String) -> some View {
        Text(text)
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
            .lineLimit(2)
    }

    /// The compressed file's name, with what is added to the original's in color.
    private func outputName(for url: URL) -> Text {
        if let result = item?.result {
            let file = result.outputURL.lastPathComponent
            let base = url.deletingPathExtension().lastPathComponent
            let ext = result.outputURL.pathExtension.isEmpty ? "" : ".\(result.outputURL.pathExtension)"
            guard file.hasPrefix(base), file.hasSuffix(ext), file.count > base.count + ext.count else { return Text(file) }
            return named(base, String(file.dropFirst(base.count).dropLast(ext.count)), ext)
        }
        let parts = model.outputNameParts(for: url, info: item?.info)
        return named(parts.base, parts.suffix, parts.ext)
    }

    private func named(_ base: String, _ suffix: String, _ ext: String) -> Text {
        Text(base) + Text(suffix).foregroundColor(theme.text) + Text(ext)
    }

    /// Where the compressed file is, or will be.
    private var place: String {
        if model.isCompressing { return "Compressing…" }
        if let result = item?.result {
            if result.keptOriginal { return "The original was kept" }
            if result.trashedURL != nil || result.outputURL == result.inputURL { return "In place of the original" }
            let folder = result.outputURL.deletingLastPathComponent().standardizedFileURL
            return folder == result.inputURL.deletingLastPathComponent().standardizedFileURL
                ? "Next to the original" : "In the folder \(folder.lastPathComponent)"
        }
        return switch model.settings.destination {
        case .replace: "In place of the original"
        case .sameFolder: "Next to the original"
        case .folder: "In the folder \(model.settings.outputFolder(for: model.kind).lastPathComponent)"
        }
    }

    // MARK: Files

    private func select(_ url: URL, _ isAvailable: Bool) {
        selectedFile = url
        isFocused = true
        if NSApp.currentEvent?.clickCount == 2, isAvailable { NSWorkspace.shared.open(url) }
    }

    private func togglePreview() -> KeyPress.Result {
        if quickLookURL != nil {
            quickLookURL = nil
            return .handled
        }
        guard let selectedFile, FileManager.default.fileExists(atPath: selectedFile.path) else { return .ignored }
        quickLookURL = selectedFile
        return .handled
    }
}
