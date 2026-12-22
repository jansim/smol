import AppKit
import AVFoundation
import SmolVidCore
import SwiftUI

/// The original and the compressed video, played, paused and scrubbed in sync: next to each other, or on top
/// of each other with a handle between them. Both always show the same frame and the same spot, also when
/// zoomed in.
struct CompareView: View {
    enum Arrangement: String { case sideBySide, slider }

    @Environment(\.dismiss) private var dismiss
    let item: VideoItem
    /// The size of the window it's shown over.
    let windowSize: CGSize
    @State private var players: SyncedPlayers?
    @AppStorage("compareArrangement") private var arrangement = Arrangement.sideBySide
    @AppStorage("compareZoom") private var zoom = 2
    /// Whether the zoomed spot stays where it is when the pointer moves.
    @State private var isHeld = false
    /// Where the handle is, from 0 to 1.
    @State private var division = 0.5
    @FocusState private var isFocused: Bool

    /// A little less than the window, but never wider than the screen, where macOS would cut it off.
    private var width: CGFloat {
        let available = min(windowSize.width, NSScreen.main?.visibleFrame.width ?? windowSize.width)
        return min(max(available - 72, 560), 1520)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            let size = pictureSize
            labels.frame(width: arrangement == .slider ? max(size.width, 480) : width)
            ZStack {
                Color.black
                if let players {
                    ComparisonPictures(
                        players: players, arrangement: arrangement, zoom: Double(zoom),
                        isHeld: $isHeld, division: $division
                    )
                    .frame(width: size.width, height: size.height)
                    .accessibilityElement()
                    .accessibilityLabel("Original and compressed picture, showing the same spot")
                }
                Text(hint)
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
            if let players { PlaybackControls(players: players) }
            Divider()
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
        .frame(width: width)
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onKeyPress(.space) { players?.togglePlayback(); return .handled }
        .onKeyPress(keys: [.leftArrow], phases: [.down, .repeat]) { _ in players?.step(-1); return .handled }
        .onKeyPress(keys: [.rightArrow], phases: [.down, .repeat]) { _ in players?.step(1); return .handled }
        .onExitCommand { dismiss() }
        .onChange(of: zoom) { if zoom == 1 { isHeld = false } }
        .onAppear {
            isFocused = true
            if players == nil, let result = item.result {
                players = SyncedPlayers(left: result.originalURL, right: result.outputURL, frameRate: item.info?.video?.frameRate)
            }
        }
        .onDisappear { players?.stop() }
    }

    // MARK: Parts

    private var header: some View {
        HStack {
            Picker("View", selection: $arrangement) {
                Text("Side by Side").tag(Arrangement.sideBySide)
                Text("Slider").tag(Arrangement.slider)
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

    @ViewBuilder private var labels: some View {
        if let result = item.result {
            HStack(spacing: 0) {
                label("Original", size: result.originalSize, info: item.info)
                label("Compressed", size: result.compressedSize, info: item.compressedInfo, saved: result.savedFraction)
            }
            .padding(.vertical, 8)
        }
    }

    private func label(_ title: String, size: Int64, info: VideoInfo?, saved: Double? = nil) -> some View {
        let isSlider = arrangement == .slider, isRight = saved != nil
        return VStack(alignment: isSlider ? (isRight ? .trailing : .leading) : .center, spacing: 2) {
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
        .frame(maxWidth: .infinity, alignment: isSlider ? (isRight ? .trailing : .leading) : .center)
    }

    private var hint: String {
        if isHeld { return "\(zoom)×, spot held. Click to release" }
        if zoom > 1 { return "Hover to zoom, click to hold the spot" }
        return arrangement == .slider ? "Drag the handle to compare" : "Zoom is off"
    }

    /// The size of the picture, or of both next to each other, that fits the window.
    private var pictureSize: CGSize {
        var ratio = 16.0 / 9
        if let size = item.info?.displaySize ?? item.compressedInfo?.displaySize, size.width > 0, size.height > 0 {
            ratio = Double(size.width) / Double(size.height)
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

/// Play, frame steps, a scrubber and which side to listen to.
private struct PlaybackControls: View {
    @Bindable var players: SyncedPlayers

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                button("Previous Frame", "backward.frame.fill") { players.step(-1) }
                button(players.isPlaying ? "Pause" : "Play", players.isPlaying ? "pause.fill" : "play.fill") {
                    players.togglePlayback()
                }
                button("Next Frame", "forward.frame.fill") { players.step(1) }
            }
            Text(Format.timecode(players.time, frameRate: players.frameRate))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()
            Slider(
                value: Binding(get: { players.time }, set: { players.seek(to: $0) }),
                in: 0...max(players.duration, 0.1)
            ) { Text("Position in the video") }
                .labelsHidden()
            Text(VideoInfo.formatDuration(players.duration))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .fixedSize()
            Picker("Sound", selection: $players.listensToCompressed) {
                Text("Original").tag(false)
                Text("Compressed").tag(true)
            }
            .pickerStyle(.segmented)
            .fixedSize()
            .help("Which video to hear")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func button(_ title: String, _ image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: image)
                .labelStyle(.iconOnly)
                .frame(width: 20)
        }
        .help(title)
    }
}

/// Two players kept at the same position. The left one leads; the right one follows it.
@Observable
@MainActor
final class SyncedPlayers {
    let left: AVPlayer
    let right: AVPlayer
    let frameRate: Double
    private(set) var isPlaying = false
    private(set) var time = 0.0
    private(set) var duration = 0.0
    var listensToCompressed = false { didSet { updateSound() } }

    /// Reads the original's current picture, for the overview shown while zoomed in.
    @ObservationIgnored private let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
    ])
    @ObservationIgnored private var timeObserver: Any?
    @ObservationIgnored private var endObserver: NSObjectProtocol?

    init(left leftURL: URL, right rightURL: URL, frameRate: Double?) {
        left = AVPlayer(url: leftURL)
        right = AVPlayer(url: rightURL)
        self.frameRate = frameRate.flatMap { $0 > 0 ? $0 : nil } ?? 30
        left.currentItem?.add(output)
        updateSound()
        timeObserver = left.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: left.currentItem, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.isPlaying = false
                self?.right.pause()
            }
        }
        Task { [weak self] in
            guard let asset = self?.left.currentItem?.asset,
                  let length = try? await asset.load(.duration) else { return }
            self?.duration = length.seconds.isFinite ? length.seconds : 0
        }
    }

    func togglePlayback() {
        if isPlaying {
            pause()
            right.seek(to: left.currentTime(), toleranceBefore: .zero, toleranceAfter: .zero)
        } else {
            if duration > 0, time >= duration - 0.05 { seek(to: 0) }
            right.seek(to: left.currentTime(), toleranceBefore: .zero, toleranceAfter: .zero) { [right] _ in
                Task { @MainActor in right.play() }
            }
            left.play()
            isPlaying = true
        }
    }

    /// Pauses and moves by whole frames.
    func step(_ frames: Int) {
        if isPlaying { pause() }
        let frame = (time * frameRate + 0.001).rounded(.down) + Double(frames)
        // The middle of the frame, so that rounding never shows the one before.
        let target = (frame + 0.5) / frameRate
        guard target > 0, duration <= 0 || frame / frameRate < duration else { return }
        seek(to: target)
    }

    func seek(to seconds: Double) {
        time = seconds
        let target = CMTime(seconds: seconds, preferredTimescale: 6000)
        for player in [left, right] {
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    func stop() {
        left.pause()
        right.pause()
        if let timeObserver { left.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        timeObserver = nil
        endObserver = nil
    }

    /// The original's current picture, or nil when it's the same as at the last call.
    func newPicture() -> CVPixelBuffer? {
        let time = left.currentTime()
        guard output.hasNewPixelBuffer(forItemTime: time) else { return nil }
        return output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
    }

    private func pause() {
        left.pause()
        right.pause()
        isPlaying = false
    }

    private func tick(_ current: CMTime) {
        guard isPlaying, current.seconds.isFinite else { return }
        time = current.seconds
        // Nudge the follower back when it drifts.
        if abs(right.currentTime().seconds - current.seconds) > 0.25 {
            right.seek(to: current, toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }

    private func updateSound() {
        left.isMuted = listensToCompressed
        right.isMuted = !listensToCompressed
    }
}
