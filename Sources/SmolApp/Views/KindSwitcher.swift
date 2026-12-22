import SmolModules
import SwiftUI

/// Picks the kind of file the window shows, and with it its colors: a row of symbols, the selected one
/// with its name. A dot marks kinds that are being compressed meanwhile.
struct KindSwitcher: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(MediaKind.allCases) { kind in
                Segment(kind: kind, isSelected: app.kind == kind, isBusy: app[kind].isCompressing, namespace: namespace) {
                    app.kind = kind
                }
            }
        }
        .padding(3)
        .background { if #unavailable(macOS 26) { Capsule().fill(.quaternary.opacity(0.6)) } }
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.8), value: app.kind)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("File type")
    }

    private struct Segment: View {
        let kind: MediaKind
        let isSelected: Bool
        let isBusy: Bool
        let namespace: Namespace.ID
        let select: () -> Void
        @State private var isHovering = false

        var body: some View {
            let theme = kind.theme
            Button(action: select) {
                HStack(spacing: 5) {
                    Image(systemName: kind.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 18)
                    if isSelected {
                        Text(kind.title)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            // The same for all, so that the buttons next to the switcher stay where they are.
                            .frame(width: 44)
                    }
                }
                .foregroundStyle(isSelected ? AnyShapeStyle(.white) : isHovering ? AnyShapeStyle(theme.text) : AnyShapeStyle(.secondary))
                .padding(.horizontal, isSelected ? 10 : 7)
                .frame(height: 24)
                .background {
                    if isSelected {
                        Capsule()
                            .fill(LinearGradient(colors: [theme.base, theme.deep], startPoint: .top, endPoint: .bottom))
                            .matchedGeometryEffect(id: "selection", in: namespace)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isBusy, !isSelected {
                        Circle().fill(theme.base).frame(width: 7, height: 7).offset(x: -2, y: 1)
                    }
                }
                .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .help(isBusy ? "\(kind.title) (compressing)" : kind.title)
            .accessibilityLabel(kind.title)
            .accessibilityValue(isBusy ? "Compressing" : "")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }
}

/// Offers the files of other kinds that were dropped along with those that are shown.
struct LeftoversBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let kinds = MediaKind.allCases.filter { app.leftovers[$0]?.isEmpty == false }
        if !kinds.isEmpty {
            HStack(spacing: 8) {
                Text("Also found:")
                    .foregroundStyle(.secondary)
                    .help("Files of different types are compressed separately")
                ForEach(kinds) { kind in
                    let count = app.leftovers[kind]?.count ?? 0
                    Button { app.addLeftovers(kind) } label: {
                        Label(kind.title(count), systemImage: kind.symbol)
                            .foregroundStyle(kind.theme.text)
                    }
                    .help("Add \(count == 1 ? "it" : "them") and switch to \(kind.title)")
                }
                Button { app.dismissLeftovers() } label: {
                    Label("Dismiss", systemImage: "xmark").labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .help("Don’t add them")
            }
            .lineLimit(1)
            .padding(.leading, 14)
            .padding(.trailing, 10)
            .padding(.vertical, 7)
            .background(.regularMaterial, in: .capsule)
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5))
            .padding(.horizontal, 12)
            .padding(.bottom, 6)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}
