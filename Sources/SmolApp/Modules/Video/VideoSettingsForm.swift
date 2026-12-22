import SmolModules
import SwiftUI

struct VideoSettingsForm: View {
    @Binding var settings: VideoSettings

    private static let bitrates = [48, 64, 96, 128, 160, 192, 256, 320]

    var body: some View {
        Section("Video") {
            Toggle("Re-encode video", isOn: $settings.reencodeVideo)
            Group {
                Picker("Codec", selection: $settings.codec) {
                    ForEach(VideoCodec.allCases) { Text($0.title).tag($0) }
                }
                QualitySlider(quality: $settings.quality)
                LimitPicker(
                    "Limit resolution", limit: $settings.maxResolution,
                    values: [360, 480, 540, 720, 1080, 1440, 2160], initial: 1080
                ) { "\($0)p" }
                LimitPicker(
                    "Limit frame rate", limit: $settings.maxFrameRate, values: [15, 24, 25, 30, 50, 60], initial: 30
                ) { "\($0) fps" }
                Toggle(isOn: $settings.hardwareEncoding) {
                    Text("Hardware encoding")
                    Text("Much faster, but larger at the same quality")
                }
            }
            .disabled(!settings.reencodeVideo)
        }
        Section("Audio") {
            Toggle("Remove audio", isOn: $settings.removeAudio)
            Picker(selection: $settings.audioBitrate) {
                ForEach(Set(Self.bitrates + [settings.audioBitrate]).sorted(), id: \.self) {
                    Text(verbatim: "\($0) kbit/s").tag($0)
                }
            } label: {
                Text("Bitrate")
                Text("AAC, per stereo pair; audio at a lower bitrate is kept as it is")
            }
            .disabled(settings.removeAudio || !settings.reencodeVideo)
        }
        Section("File") {
            Toggle("Remove metadata", isOn: $settings.removeMetadata)
            Toggle("Remove chapters", isOn: $settings.removeChapters)
            Toggle("Remove subtitles", isOn: $settings.removeSubtitles)
        }
    }
}
