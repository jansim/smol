import PDFKit
import SwiftUI

/// The original and the compressed PDF side by side, scrolled and zoomed in sync.
struct PDFComparison: View {
    let item: MediaItem
    let windowSize: CGSize

    var body: some View {
        VStack(spacing: 0) {
            ComparisonLabels(item: item)
            Divider()
            if let result = item.result {
                SyncedPDFViews(left: result.originalURL, right: result.outputURL, password: item.password)
            }
            Divider()
            ComparisonFooter(item: item)
        }
        .frame(width: ComparisonLayout.width(in: windowSize), height: max(420, windowSize.height - 60))
    }
}

private struct SyncedPDFViews: NSViewRepresentable {
    let left: URL
    let right: URL
    let password: String?

    func makeNSView(context: Context) -> NSSplitView {
        let split = NSSplitView()
        split.isVertical = true
        split.dividerStyle = .thin
        for url in [left, right] {
            let view = PDFView()
            view.autoScales = true
            view.displayMode = .singlePageContinuous
            view.backgroundColor = .underPageBackgroundColor
            let doc = PDFDocument(url: url)
            if let password, doc?.isLocked == true { doc?.unlock(withPassword: password) }
            view.document = doc
            split.addArrangedSubview(view)
        }
        context.coordinator.attach(split.arrangedSubviews.compactMap { $0 as? PDFView })
        return split
    }

    func updateNSView(_ nsView: NSSplitView, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator: NSObject {
        private var views: [PDFView] = []
        private var isSyncing = false

        func attach(_ views: [PDFView]) {
            self.views = views
            for view in views {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(scaleChanged(_:)), name: .PDFViewScaleChanged, object: view
                )
            }
            // Scroll views only exist once the PDF views are in a window.
            DispatchQueue.main.async { [weak self] in self?.observeScrolling() }
        }

        private func observeScrolling() {
            for view in views {
                guard let clip = scrollView(in: view)?.contentView else { continue }
                clip.postsBoundsChangedNotifications = true
                NotificationCenter.default.addObserver(
                    self, selector: #selector(scrolled(_:)), name: NSView.boundsDidChangeNotification, object: clip
                )
            }
        }

        @objc private func scaleChanged(_ note: Notification) {
            guard !isSyncing, let source = note.object as? PDFView else { return }
            isSyncing = true
            for view in views where view !== source {
                view.autoScales = false
                view.scaleFactor = source.scaleFactor
            }
            isSyncing = false
        }

        @objc private func scrolled(_ note: Notification) {
            guard !isSyncing, let clip = note.object as? NSClipView else { return }
            isSyncing = true
            for view in views {
                guard let other = scrollView(in: view)?.contentView, other !== clip else { continue }
                other.scroll(to: clip.bounds.origin)
                other.enclosingScrollView?.reflectScrolledClipView(other)
            }
            isSyncing = false
        }

        private func scrollView(in view: NSView) -> NSScrollView? {
            if let scroll = view as? NSScrollView { return scroll }
            for sub in view.subviews {
                if let found = scrollView(in: sub) { return found }
            }
            return nil
        }
    }
}
