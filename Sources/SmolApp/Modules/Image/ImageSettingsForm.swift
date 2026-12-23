import SmolModules
import SwiftUI

struct ImageSettingsForm: View {
    @Binding var settings: ImageSettings

    var body: some View {
        Section("Image") {
            Toggle(isOn: $settings.recompress) {
                Text("Reduce quality")
                Text("When off, images are only stored more efficiently")
            }
            Group {
                QualitySlider(quality: $settings.quality)
                LimitPicker(
                    "Limit size", limit: $settings.maxSize, values: [1024, 1600, 2048, 2560, 4096, 6000], initial: 2560
                ) { "\($0) px" }
                Picker(selection: $settings.format) {
                    Text("Keep").tag(ImageFormat?.none)
                    Divider()
                    ForEach(ImageFormat.allCases) { Text($0.title).tag(ImageFormat?.some($0)) }
                } label: {
                    Text("Format")
                    Text(hint)
                }
            }
            .disabled(!settings.recompress)
        }
        Section("File") {
            Toggle(isOn: $settings.removeMetadata) {
                Text("Remove metadata")
                Text("Location, camera details and comments")
            }
        }
    }

    private var hint: String {
        switch settings.format {
        case nil: "JPEG, PNG and HEIC stay what they are"
        case .jpeg: "Opens everywhere; best for photos"
        case .png: "Best for screenshots and drawings"
        case .heic: "Smaller than JPEG, but mostly for Apple devices"
        }
    }
}
