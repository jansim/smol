import AVFoundation
import SmolModules
import SwiftUI

/// The waveforms of the original and the compressed audio, one above the other. Both play in sync and one
/// is heard: a click on the other, or the Tab key, switches without a gap.
struct AudioComparison: View {
    let item: MediaItem
    let windowSize: CGSize
    @Environment(\.theme) private var theme
    @State private var players: SyncedPlayers?
    @State private var originalWave: NSImage?
    @State private var compressedWave: NSImage?
    @State private var converted: [URL] = []

    private var width: CGFloat { min(ComparisonLayout.width(in: windowSize), 900) }

    var body: some View {
        VStack(spacing: 0) {
            if let result = item.result {
                VStack(spacing: 10) {
                    lane("Original", isCompressed: false, size: result.originalSize, info: item.info, wave: originalWave)
                    lane(
                        "Compressed", isCompressed: true, size: result.compressedSize, info: item.compressedInfo,
                        saved: result.savedFraction, wave: compressedWave
                    )
                    Text("Click a waveform to hear it from there. Tab switches between them.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
            }
            if let players {
                HStack(spacing: 12) {
                    HStack(spacing: 4) {
                        PlaybackButton("Back 5 Seconds", "gobackward.5") { players.skip(-5) }
                        PlaybackButton(players.isPlaying ? "Pause" : "Play", players.isPlaying ? "pause.fill" : "play.fill") {
                            players.togglePlayback()
                        }
                        PlaybackButton("Forward 5 Seconds", "goforward.5") { players.skip(5) }
                    }
                    PlaybackPosition(players: players, time: MediaInfo.formatDuration(players.time))
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
            }
            Divider()
            ComparisonFooter(item: item)
        }
        .frame(width: width)
        .modifier(ComparisonKeys(players: players) { players?.skip(Double($0) * 5) })
        .onKeyPress(.tab) {
            players?.listensToCompressed.toggle()
            return .handled
        }
        .task { await load() }
        .onDisappear {
            players?.stop()
            for url in converted { try? FileManager.default.removeItem(at: url) }
        }
    }

    private func lane(
        _ title: String, isCompressed: Bool, size: Int64, info: MediaInfo?, saved: Double? = nil, wave: NSImage?
    ) -> some View {
        let isHeard = (players?.listensToCompressed ?? false) == isCompressed
        return VStack(spacing: 6) {
            HStack {
                ComparisonLabel(title: title, size: size, info: info, saved: saved, alignment: .leading)
                Image(systemName: isHeard ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .foregroundStyle(isHeard ? AnyShapeStyle(theme.text) : AnyShapeStyle(.tertiary))
                    .accessibilityHidden(true)
            }
            Waveform(image: wave, position: position, color: isHeard ? theme.base : .secondary) { fraction in
                guard let players else { return }
                players.listensToCompressed = isCompressed
                players.seek(to: fraction * players.duration)
            }
            .frame(height: 96)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.background.opacity(0.6)))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isHeard ? theme.base.opacity(0.8) : Color.primary.opacity(0.08), lineWidth: isHeard ? 2 : 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title)\(isHeard ? ", playing" : "")")
    }

    private var position: Double {
        guard let players, players.duration > 0 else { return 0 }
        return min(max(players.time / players.duration, 0), 1)
    }

    private func load() async {
        guard players == nil, let result = item.result else { return }
        let left = await Self.playable(result.originalURL), right = await Self.playable(result.outputURL)
        converted = [left, right].filter { $0 != result.originalURL && $0 != result.outputURL }
        guard !Task.isCancelled else {
            for url in converted { try? FileManager.default.removeItem(at: url) }
            return
        }
        players = SyncedPlayers(left: left, right: right, frameRate: nil)
        let width = Int(self.width * 2)
        originalWave = await Self.wave(result.originalURL, width)
        compressedWave = await Self.wave(result.outputURL, width)
    }

    nonisolated private static func wave(_ url: URL, _ width: Int) async -> NSImage? {
        FFmpeg.locate()?.waveform(of: url, width: width, height: 192, color: "#FFFFFF").flatMap(NSImage.init(data:))
    }

    /// The file, or for formats macOS can't play (such as Opus), an uncompressed copy in a temporary folder.
    nonisolated private static func playable(_ url: URL) async -> URL {
        if (try? await AVURLAsset(url: url).load(.isPlayable)) == true { return url }
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("smol-\(UUID().uuidString).wav")
        return FFmpeg.locate()?.decodeAudio(url, to: copy) == true ? copy : url
    }
}

/// A waveform, the part played so far in color.
private struct Waveform: View {
    /// White on transparent; used as a mask.
    let image: NSImage?
    let position: Double
    let color: Color
    /// Called with the place that was clicked or dragged to, from 0 to 1.
    let seek: (Double) -> Void

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                if let image {
                    ZStack(alignment: .leading) {
                        color.opacity(0.35)
                        color.frame(width: width * position)
                    }
                    .mask { Image(nsImage: image).resizable() }
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                }
                Capsule().fill(.primary).frame(width: 2).offset(x: width * position - 1)
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { seek(min(max($0.location.x / max(width, 1), 0), 1)) })
        }
    }
}
