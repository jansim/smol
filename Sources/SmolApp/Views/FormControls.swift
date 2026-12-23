import SwiftUI

/// A slider for a quality from 5 to 100%.
struct QualitySlider: View {
    @Binding var quality: Double

    var body: some View {
        VStack(alignment: .leading) {
            LabeledContent("Quality", value: Format.percent(quality))
            // Round in the binding instead of passing `step:`, which draws a tick mark per step on macOS.
            Slider(value: Binding(get: { quality }, set: { quality = ($0 * 20).rounded() / 20 }), in: 0.05...1) {
                Text("Quality")
            } minimumValueLabel: {
                Image(systemName: "tortoise")
            } maximumValueLabel: {
                Image(systemName: "sparkles")
            }
            .labelsHidden()
        }
    }
}

/// Picks an audio bitrate.
struct BitratePicker: View {
    @Binding var bitrate: Int
    let hint: String

    var body: some View {
        Picker(selection: $bitrate) {
            // One that was set in another way is added.
            ForEach(Set([32, 48, 64, 96, 128, 160, 192, 256, 320, bitrate]).sorted(), id: \.self) {
                Text(verbatim: "\($0) kbit/s").tag($0)
            }
        } label: {
            Text("Bitrate")
            Text(hint)
        }
    }
}

/// A switch for a limit, and what to limit it to.
struct LimitPicker: View {
    let title: String
    @Binding var limit: Int?
    /// The values offered; one that was set in another way is added.
    let values: [Int]
    /// The limit to start with when it's switched on.
    let initial: Int
    let label: (Int) -> String

    init(_ title: String, limit: Binding<Int?>, values: [Int], initial: Int, label: @escaping (Int) -> String) {
        self.title = title
        _limit = limit
        self.values = values
        self.initial = initial
        self.label = label
    }

    var body: some View {
        Toggle(title, isOn: Binding(get: { limit != nil }, set: { limit = $0 ? initial : nil }))
        if let value = limit {
            Picker("Maximum", selection: Binding(get: { value }, set: { limit = $0 })) {
                ForEach(Set(values + [value]).sorted(), id: \.self) { Text(verbatim: label($0)).tag($0) }
            }
        }
    }
}
