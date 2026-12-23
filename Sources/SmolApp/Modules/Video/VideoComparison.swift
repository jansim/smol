import SwiftUI

/// The original and the compressed video, played, paused and scrubbed in sync.
struct VideoComparison: View {
    let item: MediaItem
    let windowSize: CGSize
    @State private var players: SyncedPlayers?

    var body: some View {
        PictureComparison(item: item, windowSize: windowSize, source: players) {
            if let players {
                PlaybackBar(
                    players: players, time: Format.timecode(players.time, frameRate: players.frameRate),
                    back: ("Previous Frame", "backward.frame.fill"), forward: ("Next Frame", "forward.frame.fill")
                ) { players.step($0) }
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
