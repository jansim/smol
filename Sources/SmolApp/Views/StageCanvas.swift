import SwiftUI

/// Where things are on the unscaled stage: the original on the left, the compressed file on the right and
/// a funnel of dots between them.
enum StageGeometry {
    static let size = CGSize(width: 648, height: 252)
    /// The largest a picture gets.
    static let pictureLimit = CGSize(width: 224, height: 196)
    static let leftCenter = CGPoint(x: 138, y: 126)
    static let rightCenter = CGPoint(x: 510, y: 126)

    /// The size a picture of the given proportions is shown at.
    static func pictureSize(for size: CGSize?) -> CGSize {
        guard let size, size.width > 0, size.height > 0 else { return CGSize(width: 224, height: 126) }
        let scale = min(pictureLimit.width / size.width, pictureLimit.height / size.height)
        return CGSize(width: max(36, size.width * scale), height: max(36, size.height * scale))
    }

    static func rect(_ size: CGSize, around center: CGPoint) -> CGRect {
        CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }
}

/// The original turning into its compressed version. While compressing, tiles of the original switch off and
/// run through the funnel, and tiles fill the other side as far as the run is; at the end they turn into
/// the compressed file's picture. Cancelling runs it backwards.
struct StageCanvas: View {
    enum Stage: Equatable { case empty, ready, running, done }

    let stage: Stage
    /// How far the run is, from 0 to 1.
    var progress = 0.0
    var original = MediaItem.Original.present
    var before: NSImage?
    var after: NSImage?
    /// Shown when there is no picture (yet).
    var placeholder = NSImage()
    /// The size of both pictures, unscaled.
    var pictureSize = CGSize(width: 224, height: 126)
    var scale: CGFloat = 1

    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Off while another kind is shown.
    @Environment(\.isEnabled) private var isShown
    @State private var motion = StageMotion()
    @State private var isMoving = false

    var body: some View {
        TimelineView(.animation(paused: !isMoving || !isShown)) { timeline in
            Canvas { context, _ in
                if isMoving {
                    motion.advance(to: timeline.date.timeIntervalSinceReferenceDate, stage: stage, progress: progress)
                } else {
                    motion.settle(stage: stage, progress: progress)
                }
                context.scaleBy(x: scale, y: scale)
                StagePainter(
                    stage: stage, original: original, pictureSize: pictureSize, placeholder: placeholder, theme: theme,
                    done: motion.done, end: motion.end, time: motion.time, wave: motion.wave
                ).paint(&context, before: before ?? after, after: after ?? before)
            }
            // Without the animation running, a new state of the original wouldn't be drawn otherwise.
            .id(original)
        }
        .frame(width: StageGeometry.size.width * scale, height: StageGeometry.size.height * scale)
        .accessibilityHidden(true)
        .onAppear { isMoving = stage == .running && !reduceMotion }
        .onChange(of: stage) { old, new in
            // Start with the first frame of the change, not its result.
            isMoving = !reduceMotion && (new == .running || old == .running)
        }
        .task(id: stage) {
            guard stage != .running else { return }
            // Enough for the last tiles to turn into the picture.
            try? await Task.sleep(for: .seconds(2.4))
            if !Task.isCancelled { isMoving = false }
        }
    }
}

/// What the stage's animation shows right now. It follows the run's progress, which only arrives twice a
/// second, and keeps moving when that stalls.
private final class StageMotion {
    /// The share of the work that is shown as done.
    private(set) var done = 0.0
    /// 0 until the run is finished, then up to 1 while the result's picture appears.
    private(set) var end = 0.0
    private(set) var time = 0.0
    /// How strong the wave through the funnel is.
    private(set) var wave = 0.0
    private var last: TimeInterval?
    private var releasedFrom: Double?
    private var releaseTime = 0.0

    func settle(stage: StageCanvas.Stage, progress: Double) {
        done = stage == .done ? 1 : stage == .running ? min(max(progress, 0), 1) : 0
        end = stage == .done ? 1 : 0
        wave = 0
        last = nil
        releasedFrom = nil
    }

    func advance(to now: TimeInterval, stage: StageCanvas.Stage, progress: Double) {
        let step = last.map { min(max(now - $0, 0), 0.1) } ?? 0
        last = now
        time += step
        switch stage {
        case .running:
            // Compressing again starts over.
            if end > 0 { done = 0 }
            end = 0
            releasedFrom = nil
            done = max(done, 0.0001)
            done += (min(max(progress, 0), 0.999) - done) * min(1, step * 3)
            wave = min(1, wave + step * 2)
        case .done:
            releasedFrom = nil
            done = min(1, done + step * max(1.2, (1 - done) * 4))
            wave = max(0, wave - step * 4)
            if done >= 1 { end = min(1, end + step / 0.9) }
        case .ready, .empty:
            let from = releasedFrom ?? done
            if releasedFrom == nil {
                releasedFrom = from
                releaseTime = 0
            }
            releaseTime += step
            done = from * pow(max(0, 1 - releaseTime / 0.48), 2)
            end = 0
            wave = max(0, wave - step * 4)
        }
    }
}

/// Draws one frame of the stage.
private struct StagePainter {
    let stage: StageCanvas.Stage
    let original: MediaItem.Original
    let pictureSize: CGSize
    let placeholder: NSImage
    let theme: Theme
    let done: Double
    let end: Double
    let time: Double
    let wave: Double

    private typealias RGB = Theme.RGB
    private static let gray: RGB = RGB(204, 204, 208)
    /// How lively the colors and waves are.
    private static let intensity = 0.35
    private static let dash = StrokeStyle(lineWidth: 1.4, dash: [5, 5])

    func paint(_ context: inout GraphicsContext, before: NSImage?, after: NSImage?) {
        let left = StageGeometry.rect(pictureSize, around: StageGeometry.leftCenter)
        let right = StageGeometry.rect(pictureSize, around: StageGeometry.rightCenter)
        let beforeImage = before.map { context.resolve(Image(nsImage: $0)) }
        let afterImage = after.map { context.resolve(Image(nsImage: $0)) }

        if end < 1 { outline(context, around: right, opacity: 1 - end) }
        if stage != .empty {
            let isGone = original.isGone && done >= 1
            if done <= 0 {
                var shadowed = context
                shadowed.addFilter(.shadow(color: .black.opacity(0.16), radius: 10, y: 3))
                picture(shadowed, beforeImage, in: left, opacity: 1)
            } else if done >= 1 {
                let kept = original == .present ? 1 : 0.4
                picture(context, beforeImage, in: left, opacity: isGone ? 0.16 : lerp(0.13, kept, end))
            } else {
                picture(context, beforeImage, in: left, opacity: 0.13)
            }
            if isGone { outline(context, around: left, opacity: 1) }
            tiles(context, beforeImage, left, afterImage, right)
        }
        funnel(context, center: (left.maxX + right.minX) / 2)
    }

    private func outline(_ context: GraphicsContext, around rect: CGRect, opacity: Double) {
        var context = context
        context.opacity = opacity
        context.stroke(
            Path(roundedRect: rect.insetBy(dx: -7, dy: -7), cornerRadius: 13), with: .color(.secondary.opacity(0.6)), style: Self.dash
        )
    }

    private func picture(
        _ context: GraphicsContext, _ image: GraphicsContext.ResolvedImage?, in rect: CGRect, opacity: Double, clip: Path? = nil
    ) {
        var context = context
        context.opacity = opacity
        if let clip {
            context.clip(to: clip)
            draw(context, image, in: rect)
        } else {
            // A layer, so that a shadow is drawn around the rounded picture.
            context.drawLayer { layer in
                if image != nil { layer.clip(to: Path(roundedRect: rect, cornerRadius: 6)) }
                draw(layer, image, in: rect)
            }
        }
    }

    /// The picture, or the icon of its kind when there is none (yet).
    private func draw(_ context: GraphicsContext, _ image: GraphicsContext.ResolvedImage?, in rect: CGRect) {
        if let image { return context.draw(image, in: rect) }
        let side = min(rect.width, rect.height)
        context.draw(
            Image(nsImage: placeholder),
            in: CGRect(x: rect.midX - side / 2, y: rect.midY - side / 2, width: side, height: side)
        )
    }

    /// The tiles leaving the original and filling the other side.
    private func tiles(
        _ context: GraphicsContext, _ before: GraphicsContext.ResolvedImage?, _ left: CGRect,
        _ after: GraphicsContext.ResolvedImage?, _ right: CGRect
    ) {
        guard done > 0 else { return }
        if end >= 1 { return picture(context, after, in: right, opacity: 1) }
        let columns = max(2, Int((pictureSize.width / 18).rounded())), rows = max(2, Int((pictureSize.height / 18).rounded()))
        let width = pictureSize.width / Double(columns), height = pictureSize.height / Double(rows)
        func cell(_ rect: CGRect, _ column: Int, _ row: Int, _ size: Double) -> Path {
            Path(roundedRect: CGRect(
                x: rect.minX + (Double(column) + 0.5 - size / 2) * width,
                y: rect.minY + (Double(row) + 0.5 - size / 2) * height,
                width: width * size + 0.3, height: height * size + 0.3
            ), cornerRadius: 4 * (1 - size))
        }
        for row in 0..<rows {
            for column in 0..<columns {
                let noise = random(column * 13 + row * 71)
                let shade = Int(random(column * 5 + row * 37) * 3)
                let y = (Double(row) + 0.5) * height
                if end == 0 {
                    // A tile of the original shrinks, takes on a light tint and is gone.
                    let at = (Double(columns - 1 - column) / Double(columns) * 0.74 + noise * 0.26) * 0.87
                    let gone = smooth(ramp(done, at, at + 0.13)), size = 1 - 0.8 * gone
                    if gone < 1 {
                        picture(context, before, in: left, opacity: 1 - ramp(gone, 0.35, 0.8), clip: cell(left, column, row, size))
                    }
                    if gone > 0, gone < 1 {
                        tile(
                            context, x: left.minX + (Double(column) + 0.5) * width, y: left.minY + y,
                            width: width * size - 1, height: height * size - 1, color: tint(shade, heat: 0.3),
                            opacity: ramp(gone, 0.15, 0.6) * (1 - ramp(gone, 0.75, 1))
                        )
                    }
                }
                // The other side grows outward from the funnel's tip.
                let far = hypot(
                    (Double(column) + 0.5) / Double(columns),
                    (Double(row) + 0.5 - Double(rows) / 2) / Double(rows) * 0.9
                ) / 1.1
                let at = (far * 0.86 + noise * 0.14) * 0.86 + 0.04
                let arrived = ramp(done, at, at + 0.1), shown = ramp(end, far * 0.55, far * 0.55 + 0.45)
                if arrived > 0, shown < 0.5 {
                    let size = lerp(0.2, 1, 1 - pow(1 - arrived, 3)) * (1 - 0.85 * ramp(shown, 0, 0.5))
                    tile(
                        context, x: right.minX + (Double(column) + 0.5) * width, y: right.minY + y,
                        width: width * size - 2 * size, height: height * size - 2 * size,
                        color: tint(shade, heat: 1 - ramp(done, at + 0.04, at + 0.2)), opacity: min(1, arrived * 3)
                    )
                }
                if shown >= 0.5 {
                    let size = lerp(0.25, 1, smooth(ramp(shown, 0.5, 1)))
                    picture(context, after, in: right, opacity: 1, clip: cell(right, column, row, size))
                }
            }
        }
    }

    /// Four columns of 8, 7, 6 and 5 dots, with soft waves running through them.
    private func funnel(_ context: GraphicsContext, center: Double) {
        let opacity = 1 - min(1, end * 6)
        guard opacity > 0 else { return }
        for column in 0..<4 {
            let x = center + (Double(column) - 1.5) * 21, count = 8 - column
            for row in 0..<count {
                let offset = Double(row) - Double(count - 1) / 2
                let phase = time * lerp(2.6, 5, Self.intensity) - Double(column) * 0.82 - abs(offset) * 0.34
                let lift = wave * pow(0.5 + 0.5 * sin(phase), 3) * (0.6 + 0.4 * random(column * 3 + row * 11))
                let size = 6 * (1 + lift * 1.05 * (0.7 + 0.6 * Self.intensity))
                tile(
                    context, x: x, y: StageGeometry.leftCenter.y + offset * 17, width: size, height: size,
                    color: mix(Self.gray, theme.strong[(column + row) % 3], lift * lerp(0.6, 1, Self.intensity)),
                    opacity: opacity, radius: 2.5
                )
            }
        }
    }

    private func tile(
        _ context: GraphicsContext, x: Double, y: Double, width: Double, height: Double,
        color: Color, opacity: Double, radius: Double = 3.5
    ) {
        guard opacity > 0, width > 0, height > 0 else { return }
        let rect = CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height)
        context.fill(Path(roundedRect: rect, cornerRadius: min(radius, width / 3)), with: .color(color.opacity(opacity)))
    }

    private func tint(_ shade: Int, heat: Double) -> Color {
        let amount = Self.intensity * 0.7 + heat * (0.35 + 0.5 * Self.intensity)
        return mix(theme.pale[shade % 3], theme.strong[shade % 3], min(max(amount, 0), 1))
    }

    private func mix(_ a: RGB, _ b: RGB, _ t: Double) -> Color {
        a.mixed(with: b, t).color
    }

    /// Always the same "random" number, from 0 to 1, for the same `n`.
    private func random(_ n: Int) -> Double {
        let x = sin(Double(n) * 127.1 + 311.7) * 43758.5453
        return x - x.rounded(.down)
    }

    private func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
    private func ramp(_ x: Double, _ a: Double, _ b: Double) -> Double { max(0, min(1, (x - a) / (b - a))) }
    private func smooth(_ x: Double) -> Double { x * x * (3 - 2 * x) }
}
