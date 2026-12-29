import AppKit
import SmolModules
import SwiftUI

/// A speedometer-style dial that selects how strongly to compress.
/// The levels sit at fixed, evenly spaced positions, whether or not they're customized.
struct CompressionGauge: View {
    @Environment(Workspace.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFocused: Bool
    /// Set for the duration of a drag that started on the center label, so it doesn't move the dial.
    @State private var ignoringDrag: Bool?

    private let detents = CompressionLevel.allCases
    private let startAngle = 135.0
    private let sweep = 270.0
    private let diameter = 176.0
    private let trackWidth = 10.0
    private let inset = 16.0

    private var radius: Double { diameter / 2 - inset - trackWidth / 2 }

    var body: some View {
        let profile = model.level
        let level = position(of: profile)
        let customized = model.isCustomized(profile)
        let onFire = !customized && level > 0.999
        VStack(spacing: 0) {
            ZStack {
                face
                track
                if onFire {
                    fieryProgress
                        .transition(.opacity)
                } else {
                    progress(level, custom: customized)
                }
                ticks(level)
                knob(level)
                label(profile, customized: customized, onFire: onFire)
            }
            .frame(width: diameter, height: diameter)
            .contentShape(Circle())
            .gesture(drag)
            .animation(.kindChange, value: model.kind)
            .animation(.spring(response: 0.3, dampingFraction: 0.62), value: level)
            .animation(.easeInOut(duration: 0.35), value: onFire)
            // During a run, the dial flips over to show the run's progress on its back.
            .modifier(FlipEffect(
                angle: model.isCompressing ? 180 : 0,
                rotates: !reduceMotion,
                back: backFace(profile)
            ))
            .animation(
                reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.7, dampingFraction: 0.72),
                value: model.isCompressing
            )
            endLabels
                .padding(.top, -12)
                .opacity(model.isCompressing ? 0.4 : 1)
                .animation(.easeInOut(duration: 0.3), value: model.isCompressing)
        }
        // Like NSSlider, only take key focus with Full Keyboard Access, so the dial isn't focused at launch.
        .focusable(interactions: .activate)
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .downArrow]) { _ in step(-1) }
        .onKeyPress(keys: [.rightArrow, .upArrow]) { _ in step(1) }
        .allowsHitTesting(!model.isCompressing)
        .accessibilityElement()
        .accessibilityLabel("Compression level")
        .accessibilityValue(model.isCompressing
            ? "\(profile.name), compressing, \(Format.percent(model.runProgress))"
            : profile.name)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: _ = step(1)
            case .decrement: _ = step(-1)
            @unknown default: break
            }
        }
    }

    // MARK: Parts

    private var face: some View {
        Circle()
            .fill(Color(nsColor: .controlBackgroundColor).gradient
                .shadow(.inner(color: .black.opacity(0.12), radius: 3, y: -2)))
            .overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1).blendMode(.overlay))
            .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
            .overlay {
                if isFocused {
                    Circle().strokeBorder(theme.base.opacity(0.6), lineWidth: 3)
                }
            }
    }

    private var track: some View {
        placeArc(arc(to: 1)
            .stroke(.quaternary, style: StrokeStyle(lineWidth: trackWidth, lineCap: .round)))
    }

    private func progress(_ level: Double, custom: Bool) -> some View {
        let colors: [Color] = custom ? [.gray, .secondary] : theme.gradient
        return placeArc(arc(to: level)
            .stroke(
                AngularGradient(colors: colors, center: .center, startAngle: .degrees(-20), endAngle: .degrees(290)),
                style: StrokeStyle(lineWidth: trackWidth, lineCap: .round)
            ))
    }

    /// The full arc at maximum: hot colors that swirl around the dial and a pulsing glow.
    private var fieryProgress: some View {
        swirlingProgress(1, colors: Self.fireColors, glow: .red, speed: 120)
    }

    private static let fireColors: [Color] = [.yellow, .orange, .red, .pink, .red, .orange, .yellow]
    private var themeColors: [Color] { [theme.light, theme.base, theme.deep, theme.base, theme.light] }

    /// The arc filled to `level` with colors that swirl around the dial at `speed` degrees a second,
    /// and a glow that pulses with them.
    private func swirlingProgress(_ level: Double, colors: [Color], glow: Color, speed: Double, paused: Bool = false) -> some View {
        TimelineView(.animation(paused: reduceMotion || paused)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let phase = (t * speed).truncatingRemainder(dividingBy: 360)
            placeArc(arc(to: level)
                .stroke(
                    AngularGradient(
                        colors: colors,
                        center: .center,
                        startAngle: .degrees(phase),
                        endAngle: .degrees(phase + 360)
                    ),
                    style: StrokeStyle(lineWidth: trackWidth, lineCap: .round)
                ))
                .shadow(color: glow.opacity(0.45 + 0.2 * sin(t * speed / 30)), radius: 6)
        }
    }

    private func ticks(_ level: Double) -> some View {
        ForEach(detents) { detent in
            let reached = position(of: detent) <= level + 0.001
            Capsule()
                .fill(reached ? AnyShapeStyle(.secondary) : AnyShapeStyle(.quaternary))
                .frame(width: 6, height: 2)
                .offset(x: radius - trackWidth / 2 - 7)
                .rotationEffect(angle(for: position(of: detent)))
        }
    }

    private func knob(_ level: Double) -> some View {
        Circle()
            .fill(.white)
            .overlay(Circle().strokeBorder(.black.opacity(0.1), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            .frame(width: trackWidth + 8, height: trackWidth + 8)
            .offset(x: radius)
            .rotationEffect(angle(for: level))
    }

    private func label(_ profile: CompressionLevel, customized: Bool, onFire: Bool) -> some View {
        VStack(spacing: 2) {
            Text(profile.name)
                .font(.system(size: 22, weight: .semibold, design: .rounded))
                .foregroundStyle(onFire
                    ? AnyShapeStyle(LinearGradient(colors: [.orange, .red], startPoint: .top, endPoint: .bottom))
                    : AnyShapeStyle(.primary))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.interpolate)
            Group {
                if customized {
                    Button {
                        model.reset(profile)
                    } label: {
                        Label("Customized", systemImage: "arrow.counterclockwise")
                            .labelStyle(TrailingIconLabelStyle())
                    }
                    .buttonStyle(.plain)
                    .help("Reset “\(profile.name)” to its original settings")
                    .accessibilityLabel("Reset customized profile")
                } else {
                    // The inspector below shows the details.
                    Text(model.compression.shortSummary)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .frame(width: radius * 1.25)
    }

    private var endLabels: some View {
        HStack {
            Label("Quality", systemImage: "sparkles")
            Spacer()
            Label("Size", systemImage: "arrow.down.right.and.arrow.up.left")
                .labelStyle(TrailingIconLabelStyle())
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .frame(width: diameter + 60)
    }

    // MARK: Back

    /// The dial's back, shown during a run: the run's progress fills the track with swirling colors,
    /// like the dial at maximum but a little faster, with the knob riding its tip.
    private func backFace(_ profile: CompressionLevel) -> some View {
        let fraction = min(max(model.runProgress, 0), 1)
        let maximum = !model.isCustomized(profile) && position(of: profile) > 0.999
        return ZStack {
            face
            track
            if maximum {
                swirlingProgress(fraction, colors: Self.fireColors, glow: .red, speed: 180, paused: !model.isCompressing)
            } else {
                swirlingProgress(fraction, colors: themeColors, glow: theme.base, speed: 180, paused: !model.isCompressing)
            }
            knob(fraction)
            VStack(spacing: 1) {
                Text(model.isCancelling ? "CANCELLING" : "COMPRESSING")
                    .font(.system(size: 8, weight: .semibold, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(.secondary)
                Text(Format.percent(fraction))
                    .font(.system(size: 28, weight: .semibold, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText(value: fraction))
                    .lineLimit(1)
                Text(profile.name)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(LinearGradient(
                        colors: maximum ? [.orange, .red] : [theme.base, theme.deep],
                        startPoint: .top,
                        endPoint: .bottom
                    ))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(width: radius * 1.25)
        }
        .frame(width: diameter, height: diameter)
        .animation(.kindChange, value: model.kind)
        .animation(.easeOut(duration: 0.4), value: fraction)
    }

    // MARK: Geometry

    /// A circle trimmed to `level` of the dial's sweep, starting at 3 o'clock.
    private func arc(to level: Double) -> some Shape {
        Circle().trim(from: 0, to: sweep / 360 * level)
    }

    /// Sizes a stroked arc and rotates it so it starts at the bottom left.
    private func placeArc(_ arc: some View) -> some View {
        arc
            .frame(width: radius * 2, height: radius * 2)
            .rotationEffect(.degrees(startAngle))
    }

    /// Where a profile sits on the dial, from 0 (lossless) to 1 (maximum), evenly spaced by rank.
    private func position(of profile: CompressionLevel) -> Double {
        guard let index = detents.firstIndex(of: profile) else { return 0 }
        return Double(index) / Double(detents.count - 1)
    }

    private func angle(for level: Double) -> Angle {
        .degrees(startAngle + sweep * level)
    }

    /// The dial level under a point, clamped to the ends when it falls into the gap at the bottom.
    private func level(at point: CGPoint) -> Double {
        let dx = point.x - diameter / 2, dy = point.y - diameter / 2
        var degrees = atan2(dy, dx) * 180 / .pi - startAngle
        while degrees < 0 { degrees += 360 }
        if degrees > sweep { return degrees > (sweep + 360) / 2 ? 0 : 1 }
        return degrees / sweep
    }

    // MARK: Interaction

    private var drag: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if ignoringDrag == nil {
                    let start = value.startLocation
                    let distance = hypot(start.x - diameter / 2, start.y - diameter / 2)
                    ignoringDrag = distance < radius * 0.55
                }
                guard ignoringDrag == false else { return }
                let target = level(at: value.location)
                if let nearest = detents.min(by: { abs(position(of: $0) - target) < abs(position(of: $1) - target) }) {
                    select(nearest)
                }
            }
            .onEnded { _ in ignoringDrag = nil }
    }

    private func step(_ delta: Int) -> KeyPress.Result {
        guard let index = detents.firstIndex(of: model.level) else { return .handled }
        let target = min(max(index + delta, 0), detents.count - 1)
        select(detents[target])
        return .handled
    }

    private func select(_ profile: CompressionLevel) {
        guard profile != model.level else { return }
        model.level = profile
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}

/// Turns a view over around its vertical axis to show `back`, swapping sides once it's edge-on.
/// Without `rotates`, the sides simply swap.
private struct FlipEffect<Back: View>: ViewModifier, Animatable {
    var angle: Double
    var rotates: Bool
    var back: Back

    var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func body(content: Content) -> some View {
        let showsBack = angle > 90
        // Dip back a little while edge-on, as if lifted off and turned over.
        let lift = rotates ? 1 - 0.08 * sin(angle * .pi / 180) : 1
        ZStack {
            content
                .opacity(showsBack ? 0 : 1)
            back
                .rotation3DEffect(.degrees(rotates ? 180 : 0), axis: (x: 0, y: 1, z: 0))
                .opacity(showsBack ? 1 : 0)
                .allowsHitTesting(showsBack)
        }
        .rotation3DEffect(.degrees(rotates ? angle : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
        .scaleEffect(lift)
    }
}

private struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.title
            configuration.icon
        }
    }
}
