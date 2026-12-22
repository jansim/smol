import QuickLookThumbnailing
import SmolModules
import SwiftUI

struct FileHistorySidebar: View {
    @Environment(Workspace.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Not a section's header: with one, the list ends at a hard edge under the window's buttons.
            Text("File History")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 16)
                .padding(.vertical, 4)
            // Selecting an entry shows it in the window.
            List(selection: Binding(get: { model.selectedHistoryID }, set: { model.showHistory($0) })) {
                ForEach(model.entries) { HistoryRow(entry: $0).tag($0.id) }
            }
        }
        .overlay {
            if model.entries.isEmpty {
                ContentUnavailableView(
                    "No History Yet", systemImage: "clock",
                    description: Text("Compressed \(model.kind.pluralNoun) will show up here.")
                )
            }
        }
        .contextMenu(forSelectionType: HistoryEntry.ID.self) { ids in
            let entries = entries(ids)
            if !entries.isEmpty {
                Button("Open") { entries.forEach(open) }
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting(entries.map(\.outputURL))
                }
                Divider()
                Button("Revert to Original") { model.revertHistory(ids) }
                    .disabled(!entries.contains { !$0.keptOriginal })
                    .help("Move the compressed file to the Trash and restore the original")
                Button("Remove from History") { model.removeHistory(ids) }
            }
        } primaryAction: { ids in
            entries(ids).forEach(open)
        }
        .onDeleteCommand {
            if let id = model.selectedHistoryID { model.removeHistory([id]) }
        }
        // The window shows the files being compressed until the run ends.
        .disabled(model.isCompressing)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                if !model.entries.isEmpty {
                    Text("\(Format.bytes(model.savedBytes)) saved in total")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button("Clear History") { model.clearHistory() }
                    .disabled(model.entries.isEmpty)
            }
            .buttonStyle(.borderless)
            .font(.caption)
            .padding(8)
        }
    }

    private func entries(_ ids: Set<HistoryEntry.ID>) -> [HistoryEntry] {
        model.entries.filter { ids.contains($0.id) }
    }

    private func open(_ entry: HistoryEntry) {
        NSWorkspace.shared.open(entry.outputURL)
    }
}

struct HistoryRow: View {
    let entry: HistoryEntry

    @Environment(\.displayScale) private var displayScale
    @State private var thumbnail: NSImage?

    private static let thumbnailSize = CGSize(width: 28, height: 28)

    var body: some View {
        let exists = entry.fileExists
        HStack(spacing: 8) {
            Image(nsImage: thumbnail ?? entry.kind.icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: Self.thumbnailSize.width, height: Self.thumbnailSize.height)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(details)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .opacity(exists ? 1 : 0.45)
        .padding(.vertical, 2)
        .help(exists ? "\(entry.outputURL.path)\n\(entry.profileName) · \(entry.date.formatted())"
                     : "File no longer exists")
        .task(id: entry.outputURL) { await loadThumbnail(exists: exists) }
    }

    /// The file via Quick Look, which caches thumbnails; formats it can't read keep their kind's icon.
    private func loadThumbnail(exists: Bool) async {
        guard exists else { thumbnail = nil; return }
        let request = QLThumbnailGenerator.Request(
            fileAt: entry.outputURL, size: Self.thumbnailSize, scale: displayScale, representationTypes: .thumbnail
        )
        thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
    }

    private var details: String {
        if entry.keptOriginal { return "\(Format.bytes(entry.originalSize)) · already optimal" }
        return "\(Format.bytes(entry.originalSize)) → \(Format.bytes(entry.compressedSize)) (\(Format.saved(entry.savedFraction)))"
    }
}
