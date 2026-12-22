import SwiftUI

/// The original and the compressed video, played, paused and scrubbed in sync.
struct VideoComparison: View {
    let item: MediaItem
    let windowSize: CGSize
    @State private var players: SyncedPlayers?

    var body: some View {
        PictureComparison(item: item, windowSize: windowSize, source: players) {
            if let players {
                HStack(spacing: 12) {
                    HStack(spacing: 4) {
                        PlaybackButton("Previous Frame", "backward.frame.fill") { players.step(-1) }
                        PlaybackButton(players.isPlaying ? "Pause" : "Play", players.isPlaying ? "pause.fill" : "play.fill") {
                            players.togglePlayback()
                        }
                        PlaybackButton("Next Frame", "forward.frame.fill") { players.step(1) }
                    }
                    PlaybackPosition(players: players, time: Format.timecode(players.time, frameRate: players.frameRate))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
        .modifier(ComparisonKeys(players: players) { players?.step($0) })
        .onAppear {
            if players == nil, let result = item.result {
                players = SyncedPlayers(left: result.originalURL, right: result.outputURL, frameRate: item.info?.frameRate)
            }
        }
        .onDisappear { players?.stop() }
    }
}
