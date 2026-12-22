import SmolModules
import SwiftUI

struct PDFSettingsForm: View {
    @Binding var settings: PDFSettings

    var body: some View {
        Section("Images") {
            Toggle("Compress images", isOn: $settings.compressImages)
            Group {
                QualitySlider(quality: $settings.imageQuality)
                LimitPicker(
                    "Limit resolution", limit: $settings.maxResolution, values: [72, 96, 110, 150, 200, 300, 600], initial: 150
                ) { "\($0) dpi" }
                Toggle("Black & white scans as 1-bit", isOn: $settings.monochromeScans)
            }
            .disabled(!settings.compressImages)
        }
        Section("Document") {
            Toggle("Convert to grayscale", isOn: $settings.grayscale)
            Toggle("Remove metadata", isOn: $settings.removeMetadata)
            Toggle("Remove editing data & thumbnails", isOn: $settings.removeEditingData)
            Toggle("Remove annotations & form fields", isOn: $settings.removeAnnotations)
            Toggle("Remove bookmarks", isOn: $settings.removeBookmarks)
            Toggle("Remove attachments", isOn: $settings.removeAttachments)
            Toggle("Remove JavaScript", isOn: $settings.removeJavaScript)
        }
    }
}
