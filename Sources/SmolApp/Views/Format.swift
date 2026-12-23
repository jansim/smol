import Foundation

enum Format {
    static func bytes(_ count: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        // "0 KB" rather than "Zero KB".
        formatter.allowsNonnumericFormatting = false
        return formatter.string(fromByteCount: count)
    }

    static func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    /// "−89%", for how much smaller a file got.
    static func saved(_ fraction: Double) -> String { "−" + percent(fraction) }

    /// "0:09.04": minutes, seconds and the frame within the second.
    static func timecode(_ seconds: Double, frameRate: Double) -> String {
        let rate = max(1, Int(frameRate.rounded()))
        let frame = max(0, Int((seconds * frameRate + 0.001).rounded(.down)))
        let whole = Int(Double(frame) / frameRate)
        let rest = min(rate - 1, max(0, frame - Int((Double(whole) * frameRate).rounded(.up))))
        return String(format: "%d:%02d.%02d", whole / 60, whole % 60, rest)
    }

    /// "About 40 seconds remaining", rounded so that it doesn't change every moment.
    static func timeRemaining(_ seconds: TimeInterval) -> String {
        let rounded = seconds < 60 ? max(5, (seconds / 5).rounded(.up) * 5) : (seconds / 60).rounded() * 60
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.hour, .minute, .second]
        formatter.maximumUnitCount = 2
        formatter.includesApproximationPhrase = true
        formatter.includesTimeRemainingPhrase = true
        return formatter.string(from: rounded) ?? ""
    }
}
