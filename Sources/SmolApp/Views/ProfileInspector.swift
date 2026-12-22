import SwiftUI

/// The dial, with the settings of the selected level below.
struct ProfileInspector: View {
    @Environment(Workspace.self) private var model
    @State private var gaugeHeight = 0.0
    /// How far the form is scrolled past its top, which the dial follows.
    @State private var scrolled = 0.0

    var body: some View {
        if #available(macOS 15, *) {
            // The dial can't live inside the form (macOS drops custom section headers), so it floats on top
            // of a margin reserved for it and moves along when the form scrolls.
            let kind = model.kind
            KindCrossfade {
                SettingsForm()
                    .contentMargins(.top, gaugeHeight, for: .scrollContent)
                    .onScrollGeometryChange(for: Double.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, offset in
                        if kind == model.kind { scrolled = offset }
                    }
            }
                .overlay(alignment: .top) {
                    gauge
                        .onGeometryChange(for: Double.self) { $0.size.height } action: { gaugeHeight = $0 }
                        .offset(y: -scrolled)
                }
                .onChange(of: model.kind) { scrolled = 0 }
        } else {
            VStack(spacing: 0) {
                gauge
                KindCrossfade { SettingsForm() }
            }
        }
    }

    private var gauge: some View {
        CompressionGauge()
            .animation(.kindChange, value: model.kind)
            .padding(.top, 2)
            // Leave room for the dial's shadow, which the opaque form would otherwise cover.
            .padding(.bottom, 14)
    }
}
