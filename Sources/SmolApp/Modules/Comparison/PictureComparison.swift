import AppKit
import SmolModules
import SwiftUI

/// Two pictures to compare, which may move.
@MainActor
protocol PictureSource: AnyObject {
    var original: CALayer { get }
    var compressed: CALayer { get }
    /// Behind pictures with transparent parts.
    var backdrop: NSColor { get }
    /// The original's picture as a layer's contents, for the overview shown while zoomed in. nil when it's
    /// the same as at the last call.
    func newPicture() -> Any?
}

extension PictureSource {
    var backdrop: NSColor { .black }
}

/// The original and the compressed picture, next to each other or on top of each other with a handle
/// between them. Both always show the same spot, also when zoomed in. For videos and images; what they
/// need besides goes into `controls`.
struct PictureComparison<Controls: View>: View {
    let item: MediaItem
    /// The size of the window it's shown over.
    let windowSize: CGSize
    /// nil until the pictures are loaded.
    let source: (any PictureSource)?
    @ViewBuilder let controls: Controls

    @Environment(\.theme) private var theme
    @AppStorage("compareArrangement") private var arrangement = ComparisonArrangement.sideBySide
    @AppStorage("compareZoom") private var zoom = 2
    /// Whether the zoomed spot stays where it is when the pointer moves.
    @State private var isHeld = false
    /// Where the handle is, from 0 to 1.
    @State private var division = 0.5

    private var width: CGFloat { ComparisonLayout.width(in: windowSize) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            let size = pictureSize
            ComparisonLabels(item: item, isApart: arrangement == .slider)
                .frame(width: arrangement == .slider ? max(size.width, 480) : width)
            ZStack {
                Color.black
                if let source {
                    ComparisonPictures(
                        source: source, arrangement: arrangement, accent: NSColor(theme.base), zoom: Double(zoom),
                        isHeld: $isHeld, division: $division
                    )
                    .frame(width: size.width, height: size.height)
                    .accessibilityElement()
                    .accessibilityLabel("Original and compressed picture, showing the same spot")
                }
                Text(source == nil ? "Loading…" : hint)
                    .font(.callout.weight(.medium))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5)
                    .background(.regularMaterial, in: .capsule)
                    .fixedSize()
                    .padding(.bottom, 12)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .allowsHitTesting(false)
            }
            .frame(width: width, height: size.height)
            controls
            Divider()
            ComparisonFooter(item: item)
        }
        .frame(width: width)
        .onChange(of: zoom) { if zoom == 1 { isHeld = false } }
    }

    // MARK: Parts

    private var header: some View {
        HStack {
            Picker("View", selection: $arrangement) {
                Text("Side by Side").tag(ComparisonArrangement.sideBySide)
                Text("Slider").tag(ComparisonArrangement.slider)
            }
            .labelsHidden()
            .fixedSize()
            Spacer()
            Picker("Zoom on hover", selection: $zoom) {
                Text("Off").tag(1)
                ForEach([2, 4, 8], id: \.self) { Text(verbatim: "\($0)×").tag($0) }
            }
            .fixedSize()
        }
        .pickerStyle(.segmented)
        .padding(12)
    }

    private var hint: String {
        if isHeld { return "\(zoom)×, spot held. Click to release" }
        if zoom > 1 { return "Hover to zoom, click to hold the spot" }
        return arrangement == .slider ? "Drag the handle to compare" : "Zoom is off"
    }

    /// The size of the picture, or of both next to each other, that fits the window.
    private var pictureSize: CGSize {
        var ratio = 16.0 / 9
        if let info = item.info ?? item.compressedInfo, let width = info.width, let height = info.height, width > 0, height > 0 {
            ratio = Double(width) / Double(height)
        }
        let tallest = max(160, windowSize.height - 270)
        if arrangement == .slider {
            let height = min(tallest, width / ratio).rounded()
            return CGSize(width: (height * ratio).rounded(), height: height)
        }
        let height = min(tallest, (width - ComparisonPictures.gap) / 2 / ratio).rounded()
        return CGSize(width: min(width, (height * ratio).rounded() * 2 + ComparisonPictures.gap), height: height)
    }
}
