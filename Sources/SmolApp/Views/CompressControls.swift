import SmolModules
import SwiftUI

/// Where the compressed files go, and the Compress button.
struct CompressControls: View {
    @Environment(Workspace.self) private var model
    @State private var width: CGFloat = 620

    private var isWide: Bool { width >= 600 }

    var body: some View {
        @Bindable var settings = model.settings
        VStack(spacing: 10) {
            Picker("Save compressed files", selection: $settings.destination) {
                ForEach(AppSettings.Destination.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.large)
            .fixedSize()
            .disabled(model.isCompressing)
            note
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(height: 24)
            // The Compress button in the middle, with the switch next to it.
            HStack(spacing: 18) {
                if isWide { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                mainButton
                if isWide { startAutomatically.frame(maxWidth: .infinity, alignment: .leading) }
            }
            .frame(height: 44)
            // Keeps its height when there is nothing to show, so that starting a run doesn't move anything.
            ZStack {
                if model.isCompressing {
                    VStack(spacing: 3) {
                        ProgressView(value: model.runProgress)
                            .frame(width: 220)
                        Text(progressText)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                } else if isWide {
                    revertButton
                } else {
                    startAutomatically
                }
            }
            .frame(height: 30)
            if !isWide { revertButton }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    // MARK: Destination

    /// Below the destination: the suffix, the folder, or what happens to the original.
    @ViewBuilder private var note: some View {
        if model.isMissingTool {
            Label("ffmpeg is not installed: brew install ffmpeg", systemImage: "exclamationmark.triangle.fill")
        } else if model.phase == .done, model.goneCount == model.items.count {
            Text(model.isBatch
                ? "The originals no longer exist, so this can’t be undone."
                : "The original no longer exists, so this can’t be undone.")
        } else {
            switch model.settings.destination {
            case .replace: Text(replaceNote)
            case .sameFolder: SuffixField()
            case .folder: folderPicker
            }
        }
    }

    private var replaceNote: String {
        let trashed = model.items.filter { $0.original == .inTrash }.count
        if model.phase == .done, trashed > 0 {
            if !model.isBatch { return "The original is in the Trash." }
            let count = trashed == 1 ? "1 original is" : "\(trashed) originals are"
            if model.goneCount > 0 { return "\(count) in the Trash. Deleted ones can’t be restored." }
            return trashed == model.items.count ? "The originals are in the Trash." : "\(count) in the Trash."
        }
        return model.isBatch ? "The originals are moved to the Trash." : "The original is moved to the Trash."
    }

    private var folderPicker: some View {
        let settings = model.settings
        let folders = AppSettings.suggestedFolders(for: model.kind)
        let folder = settings.outputFolder(for: model.kind)
        let isOther = !folders.contains { $0.path == folder.path }
        return HStack(spacing: 8) {
            Picker("Folder", selection: Binding(
                get: { folder.path },
                set: { settings.setOutputFolder(URL(fileURLWithPath: $0, isDirectory: true), for: model.kind) }
            )) {
                ForEach(folders + (isOther ? [folder] : []), id: \.path) {
                    Label($0.lastPathComponent, systemImage: "folder").tag($0.path)
                }
            }
            .fixedSize()
            .help(folder.path)
            Button("Choose…") { settings.chooseOutputFolder(for: model.kind) }
        }
        .disabled(model.isCompressing)
    }

    // MARK: Actions

    @ViewBuilder private var mainButton: some View {
        if model.isCompressing {
            Button(model.isCancelling ? "Cancelling…" : "Cancel") { model.cancel() }
                .controlSize(.extraLarge)
                .frame(minWidth: 140)
                .disabled(model.isCancelling)
                .keyboardShortcut(.cancelAction)
        } else {
            Button {
                model.compress()
            } label: {
                Label(compressTitle, systemImage: "wand.and.stars")
                    .frame(minWidth: 140)
            }
            .buttonStyle(CompressButtonStyle(size: .large))
            .disabled(!model.canCompress)
            .keyboardShortcut(.defaultAction)
            .fixedSize()
        }
    }

    @ViewBuilder private var revertButton: some View {
        let revertible = model.revertible
        if !revertible.isEmpty {
            Button {
                model.revert(revertible)
            } label: {
                Label(revertTitle(revertible.count), systemImage: "arrow.uturn.backward")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help(revertible.count == 1 ? "Move the compressed file to the Trash and restore the original" : "Move the compressed files to the Trash and restore the originals")
        }
    }

    private var startAutomatically: some View {
        @Bindable var settings = model.settings
        return Toggle("Start automatically", isOn: $settings.compressOnDrop)
            .fixedSize()
            .help("Compress files as soon as they are added")
    }

    private var compressTitle: String {
        guard model.isBatch else { return model.phase == .done ? "Compress Again" : "Compress" }
        let count = model.compressibleCount
        let files = model.kind.title(count)
        return model.phase == .done ? "Compress \(files) Again" : "Compress \(files)"
    }

    private func revertTitle(_ count: Int) -> String {
        guard model.isBatch else { return "Revert to Original" }
        return count == 1 ? "Revert 1 File to Original" : "Revert \(count) Files to Originals"
    }

    /// The time left once a run is projected to take a while, the percentage before.
    private var progressText: String {
        if let seconds = model.timeRemaining { return Format.timeRemaining(seconds) }
        return "Compressing… \(Format.percent(model.runProgress))"
    }
}

/// The text added to the names of compressed files.
private struct SuffixField: View {
    @Environment(Workspace.self) private var model
    @FocusState private var isFocused: Bool

    var body: some View {
        @Bindable var settings = model.settings
        HStack(spacing: 8) {
            Text("Suffix:")
            TextField("Suffix", text: Binding(
                get: { settings.suffix },
                set: { settings.suffix = AppSettings.cleanSuffix($0) }
            ), prompt: Text(AppSettings.defaultSuffix))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .foregroundStyle(.primary)
                .frame(width: 140)
                .focused($isFocused)
                .onSubmit { isFocused = false }
                .disabled(model.isCompressing)
                .help("Text added to the file name")
        }
    }
}
