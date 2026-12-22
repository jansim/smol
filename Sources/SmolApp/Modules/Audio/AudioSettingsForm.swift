import SmolModules
import SwiftUI

struct AudioSettingsForm: View {
    @Binding var settings: AudioSettings

    private static let bitrates = [32, 48, 64, 96, 128, 160, 192, 256, 320]

    var body: some View {
        Section("Audio") {
            Picker(selection: $settings.codec) {
                ForEach(AudioCodec.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("Format")
                Text(hint)
            }
            Picker(selection: $settings.bitrate) {
                ForEach(Set(Self.bitrates + [settings.bitrate]).sorted(), id: \.self) {
                    Text(verbatim: "\($0) kbit/s").tag($0)
                }
            } label: {
                Text("Bitrate")
                Text("Per stereo pair; audio at a lower bitrate is kept as it is")
            }
            .disabled(settings.codec.isLossless)
            Toggle(isOn: $settings.mono) {
                Text("Mix to mono")
                Text("Halves the size; fine for speech")
            }
        }
        Section("File") {
            Toggle("Remove metadata", isOn: $settings.removeMetadata)
            Toggle("Remove cover art", isOn: $settings.removeCoverArt)
        }
    }

    private var hint: String {
        switch settings.codec {
        case .aac: "Better than MP3 at the same size; plays nearly everywhere"
        case .mp3: "Plays everywhere"
        case .opus: "The best at low bitrates, but not every player knows it"
        case .flac: "Keeps every detail of uncompressed audio at about half the size"
        case .alac: "Keeps every detail, for Apple’s Music app"
        }
    }
}
