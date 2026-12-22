import AVFoundation
import QuartzCore
import Observation

/// Two players kept at the same position. The left one leads; the right one follows it.
@Observable
@MainActor
final class SyncedPlayers: PictureSource {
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

    /// Moves by some seconds, playing or not.
    func skip(_ seconds: Double) { seek(to: min(max(time + seconds, 0), max(duration - 0.1, 0))) }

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

    // MARK: Pictures

    @ObservationIgnored private(set) lazy var original: CALayer = Self.layer(of: left)
    @ObservationIgnored private(set) lazy var compressed: CALayer = Self.layer(of: right)

    private static func layer(of player: AVPlayer) -> CALayer {
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resize
        return layer
    }

    /// The original's current picture, or nil when it's the same as at the last call.
    func newPicture() -> Any? {
        let time = left.currentTime()
        guard output.hasNewPixelBuffer(forItemTime: time) else { return nil }
        return output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil)
    }

    // MARK: Playing

    func stop() {
        left.pause()
        right.pause()
        for case let layer as AVPlayerLayer in [original, compressed] { layer.player = nil }
        if let timeObserver { left.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        timeObserver = nil
        endObserver = nil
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
