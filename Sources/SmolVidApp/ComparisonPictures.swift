import AppKit
import AVFoundation
import SwiftUI

/// The two videos' pictures. Pointing at them zooms both in on the same spot; a click holds it.
struct ComparisonPictures: NSViewRepresentable {
    /// The space between the pictures when they are next to each other.
    static let gap: CGFloat = 2

    let players: SyncedPlayers
    let arrangement: CompareView.Arrangement
    let zoom: Double
    @Binding var isHeld: Bool
    @Binding var division: Double

    func makeNSView(context: Context) -> ComparisonNSView { ComparisonNSView(players: players) }

    func updateNSView(_ view: ComparisonNSView, context: Context) {
        view.setHeld = { isHeld = $0 }
        view.setDivision = { division = $0 }
        view.update(isSlider: arrangement == .slider, zoom: zoom, isHeld: isHeld, division: division)
    }

    static func dismantleNSView(_ view: ComparisonNSView, coordinator: ()) { view.stop() }
}

final class ComparisonNSView: NSView {
    var setHeld: (Bool) -> Void = { _ in }
    var setDivision: (Double) -> Void = { _ in }

    private let players: SyncedPlayers
    /// Each player's layer in one that cuts it off at the picture's edge.
    private let original = AVPlayerLayer(), compressed = AVPlayerLayer()
    private let originalClip = CALayer(), compressedClip = CALayer()
    /// Marks the pointer's spot on the other picture.
    private let marker = CAShapeLayer()
    private let handle = CALayer(), knob = CATextLayer()
    /// A small picture of the whole frame that shows where the zoomed part is.
    private let overview = CALayer(), overviewPicture = CALayer(), overviewFrame = CALayer()

    private var isSlider = false
    private var zoom = 1.0
    private var isHeld = false
    private var division = 0.5
    /// The spot being looked at, from 0 to 1 from the top left.
    private var spot = CGPoint(x: 0.5, y: 0.5)
    private var isPointedAt = false
    private var isOverCompressed = false
    private var isDraggingHandle = false
    private var overviewTimer: Timer?

    init(players: SyncedPlayers) {
        self.players = players
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        for (video, clip, player) in [(compressed, compressedClip, players.right), (original, originalClip, players.left)] {
            video.player = player
            video.videoGravity = .resize
            clip.masksToBounds = true
            clip.backgroundColor = NSColor.black.cgColor
            clip.addSublayer(video)
            layer?.addSublayer(clip)
        }
        marker.fillColor = nil
        marker.strokeColor = NSColor.black.withAlphaComponent(0.9).cgColor
        marker.lineWidth = 1.6
        marker.shadowColor = NSColor.white.cgColor
        marker.shadowOpacity = 1
        marker.shadowRadius = 1.5
        marker.shadowOffset = .zero
        layer?.addSublayer(marker)

        handle.backgroundColor = NSColor.white.cgColor
        handle.shadowOpacity = 0.35
        handle.shadowRadius = 1
        handle.shadowOffset = .zero
        layer?.addSublayer(handle)
        let circle = CALayer()
        circle.backgroundColor = NSColor.white.cgColor
        circle.cornerRadius = 18
        circle.shadowOpacity = 0.35
        circle.shadowRadius = 3
        circle.shadowOffset = CGSize(width: 0, height: -1)
        circle.bounds = CGRect(x: 0, y: 0, width: 36, height: 36)
        circle.name = "circle"
        handle.addSublayer(circle)
        knob.string = "‹ ›"
        knob.font = NSFont.systemFont(ofSize: 20, weight: .semibold)
        knob.fontSize = 20
        knob.alignmentMode = .center
        knob.foregroundColor = NSColor(white: 0.11, alpha: 1).cgColor
        knob.frame = CGRect(x: 0, y: 6, width: 36, height: 26)
        circle.addSublayer(knob)

        overview.backgroundColor = NSColor.white.cgColor
        overview.cornerRadius = 6
        overview.shadowOpacity = 0.3
        overview.shadowRadius = 6
        overview.shadowOffset = .zero
        overviewPicture.contentsGravity = .resize
        overviewPicture.masksToBounds = true
        overviewFrame.borderColor = NSColor(srgbRed: 0x7A / 255, green: 0x3F / 255, blue: 0xE4 / 255, alpha: 1).cgColor
        overviewFrame.borderWidth = 2
        overview.addSublayer(overviewPicture)
        overview.addSublayer(overviewFrame)
        overview.opacity = 0
        layer?.addSublayer(overview)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // Measured from the top left, like the pointer's spot.
    override var isFlipped: Bool { true }

    func update(isSlider: Bool, zoom: Double, isHeld: Bool, division: Double) {
        let zoomsDifferently = zoom != self.zoom || isHeld != self.isHeld
        self.isSlider = isSlider
        self.zoom = zoom
        self.isHeld = isHeld
        if !isDraggingHandle { self.division = division }
        arrange(animated: zoomsDifferently)
    }

    func stop() {
        overviewTimer?.invalidate()
        overviewTimer = nil
        original.player = nil
        compressed.player = nil
    }

    override func layout() {
        super.layout()
        arrange(animated: false)
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        knob.contentsScale = window?.backingScaleFactor ?? 2
    }

    // MARK: Arranging

    private var isZoomedIn: Bool { zoom > 1 && (isHeld || isPointedAt) }

    /// One picture's size: half of the view, or all of it with the slider.
    private var pane: CGSize {
        CGSize(width: isSlider ? bounds.width : (bounds.width - ComparisonPictures.gap) / 2, height: bounds.height)
    }

    private func arrange(animated: Bool) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.16)
        CATransaction.setDisableActions(!animated || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        defer { CATransaction.commit() }

        let pane = self.pane, factor = isZoomedIn ? zoom : 1
        let video = CGRect(
            x: -spot.x * pane.width * (factor - 1), y: -spot.y * pane.height * (factor - 1),
            width: pane.width * factor, height: pane.height * factor
        )
        original.frame = video
        for layer in [original, compressed] { layer.magnificationFilter = factor >= 3 ? .nearest : .linear }
        let cut = isSlider ? division * pane.width : 0
        if isSlider {
            originalClip.frame = CGRect(x: 0, y: 0, width: cut, height: pane.height)
            compressedClip.frame = CGRect(x: cut, y: 0, width: pane.width - cut, height: pane.height)
        } else {
            originalClip.frame = CGRect(origin: .zero, size: pane)
            compressedClip.frame = CGRect(origin: CGPoint(x: pane.width + ComparisonPictures.gap, y: 0), size: pane)
        }
        compressed.frame = video.offsetBy(dx: -cut, dy: 0)

        handle.isHidden = !isSlider
        handle.frame = CGRect(x: cut - 1.5, y: 0, width: 3, height: pane.height)
        handle.sublayers?.first { $0.name == "circle" }?.position = CGPoint(x: 1.5, y: pane.height / 2)

        marker.isHidden = isSlider || !isZoomedIn || isHeld
        let markerX = spot.x * pane.width + (isOverCompressed ? 0 : pane.width + ComparisonPictures.gap)
        marker.path = CGPath(ellipseIn: CGRect(x: markerX - 8, y: spot.y * pane.height - 8, width: 16, height: 16), transform: nil)

        let width = min(max(pane.width * 0.22, 72), 160), height = width * pane.height / pane.width
        overview.frame = CGRect(x: 10, y: 10, width: width + 4, height: height + 4)
        overviewPicture.frame = CGRect(x: 2, y: 2, width: width, height: height)
        overviewFrame.frame = CGRect(
            x: 2 + spot.x * width * (1 - 1 / factor), y: 2 + spot.y * height * (1 - 1 / factor),
            width: width / factor, height: height / factor
        )
        overview.opacity = isZoomedIn ? 1 : 0
        updateOverviewTimer()
    }

    /// Keeps the overview's picture current while it's visible.
    private func updateOverviewTimer() {
        guard isZoomedIn else {
            overviewTimer?.invalidate()
            overviewTimer = nil
            return
        }
        guard overviewTimer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateOverviewPicture() }
        }
        RunLoop.main.add(timer, forMode: .common)
        overviewTimer = timer
        updateOverviewPicture()
    }

    private func updateOverviewPicture() {
        guard let picture = players.newPicture() else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        overviewPicture.contents = picture
        CATransaction.commit()
    }

    // MARK: Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self
        ))
    }

    private func isNearHandle(_ point: CGPoint) -> Bool {
        isSlider && abs(point.x - division * bounds.width) < 20
    }

    private func point(at event: NSEvent) { aim(convert(event.locationInWindow, from: nil)) }

    private func aim(_ point: CGPoint) {
        let isNear = isNearHandle(point)
        (isNear ? NSCursor.resizeLeftRight : zoom > 1 ? .crosshair : .arrow).set()
        guard !isHeld else { return }
        let wasZoomedIn = isZoomedIn
        isPointedAt = !isNear && bounds.contains(point)
        isOverCompressed = !isSlider && point.x > bounds.width / 2
        let x = isOverCompressed ? point.x - pane.width - ComparisonPictures.gap : point.x
        spot = CGPoint(x: min(max(x / pane.width, 0), 1), y: min(max(point.y / pane.height, 0), 1))
        arrange(animated: wasZoomedIn != isZoomedIn)
    }

    override func mouseEntered(with event: NSEvent) { point(at: event) }
    override func mouseMoved(with event: NSEvent) { point(at: event) }

    override func mouseExited(with event: NSEvent) {
        NSCursor.arrow.set()
        isPointedAt = false
        arrange(animated: true)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if isNearHandle(point) {
            isDraggingHandle = true
        } else if zoom > 1 {
            // Releasing goes on with the spot under the pointer.
            isHeld.toggle()
            setHeld(isHeld)
            aim(point)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard isDraggingHandle else { return point(at: event) }
        division = min(max(convert(event.locationInWindow, from: nil).x / bounds.width, 0), 1)
        arrange(animated: false)
    }

    override func mouseUp(with event: NSEvent) {
        guard isDraggingHandle else { return }
        isDraggingHandle = false
        setDivision(division)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}
