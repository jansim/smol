import SmolModules
import SwiftUI

/// Picks the kind of file the window shows, and with it its colors. The selection slides between the symbols,
/// which stay where they are. A dot marks kinds that are being compressed meanwhile.
struct KindSwitcher: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let kinds = MediaKind.allCases, theme = app.kind.theme
        HStack(spacing: 0) {
            ForEach(Array(kinds.enumerated()), id: \.element) { index, kind in
                KindSegment(kind: kind, shortcut: index + 1)
            }
        }
        .overlay {
            // Covers the symbols, and shows them in white where it is.
            LinearGradient(colors: [theme.base, theme.deep], startPoint: .top, endPoint: .bottom)
                .overlay {
                    HStack(spacing: 0) { ForEach(kinds) { KindSymbol(kind: $0).foregroundStyle(.white) } }
                }
                .mask(alignment: .leading) {
                    Capsule()
                        .frame(width: KindSymbol.size.width)
                        .offset(x: Double(kinds.firstIndex(of: app.kind) ?? 0) * KindSymbol.size.width)
                        // Without motion, it only changes its color.
                        .animation(reduceMotion ? nil : .kindChange, value: app.kind)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .animation(.kindChange, value: app.kind)
        .padding(4)
        .modifier(SwitcherBackground())
        .accessibilityElement(children: .contain)
        .accessibilityLabel("File type")
    }
}

private struct KindSymbol: View {
    static let size = CGSize(width: 40, height: 28)
    let kind: MediaKind

    var body: some View {
        Image(systemName: kind.symbol)
            .font(.system(size: 13, weight: .semibold))
            .frame(width: Self.size.width, height: Self.size.height)
    }
}

/// One of the switcher's buttons. It keeps track of the pointer itself, so that hovering doesn't update the
/// switcher and its glass.
private struct KindSegment: View {
    @Environment(AppModel.self) private var app
    @State private var isHovering = false
    let kind: MediaKind
    let shortcut: Int

    var body: some View {
        let isSelected = app.kind == kind, isBusy = app[kind].isCompressing
        Button { app.kind = kind } label: {
            KindSymbol(kind: kind)
                .foregroundStyle(.secondary)
                .overlay {
                    // Fades in on top: on glass, the gray is blended with what is behind it, and flickers when
                    // it's animated into a plain color.
                    KindSymbol(kind: kind)
                        .foregroundStyle(kind.theme.text)
                        .opacity(isHovering ? 1 : 0)
                        .animation(.easeOut(duration: 0.12), value: isHovering)
                        .accessibilityHidden(true)
                }
                .overlay(alignment: .topTrailing) {
                    if isBusy, !isSelected {
                        Circle().fill(kind.theme.base).frame(width: 7, height: 7).offset(x: -6, y: 3)
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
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
    /// How everything turns from one kind into another, the switcher included. Views that also animate something
    /// else that can differ between kinds need this one inside of those, as the innermost animation wins.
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
