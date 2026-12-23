import SmolModules
import SwiftUI

/// Picks the kind of file the window shows, and with it its colors. The selection slides between the symbols,
/// which stay where they are. A dot marks kinds that are being compressed meanwhile.
struct KindSwitcher: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: MediaKind?

    private static let segment = CGSize(width: 40, height: 28)

    var body: some View {
        let kinds = MediaKind.allCases, theme = app.kind.theme
        HStack(spacing: 0) {
            ForEach(Array(kinds.enumerated()), id: \.element) { index, kind in
                segment(kind, shortcut: index + 1)
            }
        }
        .overlay {
            // Covers the symbols, and shows them in white where it is.
            LinearGradient(colors: [theme.base, theme.deep], startPoint: .top, endPoint: .bottom)
                .overlay {
                    HStack(spacing: 0) { ForEach(kinds) { symbol($0).foregroundStyle(.white) } }
                }
                .mask(alignment: .leading) {
                    Capsule()
                        .frame(width: Self.segment.width)
                        .offset(x: Double(kinds.firstIndex(of: app.kind) ?? 0) * Self.segment.width)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .padding(4)
        .modifier(SwitcherBackground())
        .animation(reduceMotion ? nil : .snappy(duration: 0.3), value: app.kind)
        .animation(.easeOut(duration: 0.12), value: hovered)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("File type")
    }

    private func symbol(_ kind: MediaKind) -> some View {
        Image(systemName: kind.symbol)
            .font(.system(size: 13, weight: .semibold))
            .frame(width: Self.segment.width, height: Self.segment.height)
    }

    private func segment(_ kind: MediaKind, shortcut: Int) -> some View {
        let isSelected = app.kind == kind, isBusy = app[kind].isCompressing
        return Button { app.kind = kind } label: {
            symbol(kind)
                .foregroundStyle(hovered == kind ? kind.theme.text : .secondary)
                .overlay(alignment: .topTrailing) {
                    if isBusy, !isSelected {
                        Circle().fill(kind.theme.base).frame(width: 7, height: 7).offset(x: -6, y: 3)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering in
            if isHovering { hovered = kind } else if hovered == kind { hovered = nil }
        }
        .help("\(kind.title)\(isBusy ? ", compressing" : "") (⌘\(shortcut))")
        .accessibilityLabel(kind.title)
        .accessibilityValue(isBusy ? "Compressing" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Glass like that of the toolbar's own buttons.
private struct SwitcherBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content.background(Capsule().fill(.quaternary.opacity(0.6)))
        }
    }
}

/// Shows what `content` makes for the current kind, and fades when that changes. The other kinds' views are kept
/// invisibly, each with its own workspace, colors and scroll position, so that switching has nothing to build.
struct KindCrossfade<Content: View>: View {
    @Environment(AppModel.self) private var app
    /// Whether the window is up and the other kinds' views can be built.
    @State private var isReady = false
    @ViewBuilder let content: (MediaKind) -> Content

    var body: some View {
        ZStack {
            ForEach(MediaKind.allCases) { kind in
                let isShown = kind == app.kind
                if isShown || isReady {
                    content(kind)
                        .showing(app[kind])
                        .opacity(isShown ? 1 : 0)
                        // Takes no clicks or keys, and isn't animated either (see `StageCanvas`).
                        .disabled(!isShown)
                        .allowsHitTesting(isShown)
                        .accessibilityHidden(!isShown)
                        .zIndex(isShown ? 1 : 0)
                }
            }
        }
        .animation(.kindChange, value: app.kind)
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            isReady = true
        }
    }
}

extension Animation {
    /// How everything but the switcher itself turns from one kind into another.
    static let kindChange = Animation.easeInOut(duration: 0.22)
}

extension View {
    /// Works on a workspace, in the colors of its kind.
    func showing(_ workspace: Workspace) -> some View {
        environment(workspace).environment(\.theme, workspace.kind.theme).tint(workspace.kind.theme.base)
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
