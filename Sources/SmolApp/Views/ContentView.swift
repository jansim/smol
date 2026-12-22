import SmolModules
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        WindowContent()
            .environment(app.workspace)
            .environment(\.theme, app.kind.theme)
            .tint(app.kind.theme.base)
    }
}

/// The window around the workspace of the current kind of file.
private struct WindowContent: View {
    @Environment(AppModel.self) private var app
    @Environment(Workspace.self) private var model
    @State private var showInspector = true
    @State private var inspectorMaxWidth: CGFloat = 300
    @State private var isDropTargeted = false
    @State private var windowSize = CGSize(width: 1200, height: 740)

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            FileHistorySidebar()
                .navigationSplitViewColumnWidth(min: 200, ideal: 260, max: 380)
        } detail: {
            // A split view rather than .inspector: macOS 27 counts an inspector's width twice, which makes the
            // window needlessly wide, and crashes when one is shown on a screen without room for that.
            HSplitView {
                VStack(spacing: 0) {
                    LeftoversBar()
                    if model.isMissingTool && model.items.isEmpty {
                        FFmpegMissingView()
                    } else {
                        if model.isBatch {
                            BatchView().id(model.kind)
                        } else {
                            SingleFileView(item: model.current).id(model.kind)
                        }
                        CompressControls()
                            .padding(.vertical, 16)
                    }
                }
                .animation(.easeOut(duration: 0.2), value: app.leftovers.keys.count)
                .frame(minWidth: 420, maxWidth: .infinity, maxHeight: .infinity)
                .layoutPriority(1)
                if showInspector {
                    ProfileInspector()
                        .frame(minWidth: 260, maxWidth: inspectorMaxWidth, maxHeight: .infinity)
                        // The split view opens it as wide as allowed, so it can only be made wider afterwards.
                        .task {
                            try? await Task.sleep(for: .milliseconds(300))
                            inspectorMaxWidth = 360
                        }
                        .onDisappear { inspectorMaxWidth = 300 }
                        .background(TranslucentBackground(material: .sidebar).ignoresSafeArea())
                }
            }
            // Reach under the toolbar, so its buttons float on the same background.
            .background(TranslucentBackground().ignoresSafeArea())
            .toolbarBackground(.hidden, for: .windowToolbar)
            .toolbar {
                ToolbarItem {
                    Button { app.openPanel() } label: {
                        Label("Add Files", systemImage: "plus")
                    }
                    .help("Add files or folders")
                }
                // Without a title, this keeps the other buttons on the right.
                ToolbarItem { Spacer() }
                ToolbarItem {
                    Button { model.close() } label: {
                        Label("Close", systemImage: "xmark")
                    }
                    .help(model.isBatch ? "Close these files" : "Close the current file")
                    .disabled(model.items.isEmpty || model.isCompressing)
                }
                if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
                ToolbarItem {
                    Button { showInspector.toggle() } label: {
                        Label("Profile Settings", systemImage: "sidebar.right")
                    }
                    .help("Show or hide profile settings")
                }
                if #available(macOS 26, *) { ToolbarSpacer(.fixed) }
                ToolbarItem { KindSwitcher() }
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { windowSize = $0 }
        // The whole window takes files, not just the middle.
        .dropDestination(for: URL.self) { urls, _ in
            app.add(urls)
        } isTargeted: { isDropTargeted = $0 }
        .overlay { DropOverlay(isTargeted: isDropTargeted) }
        .background(TitlelessWindow())
        .sheet(item: $model.compareItem) { CompareView(item: $0, windowSize: windowSize).environment(\.theme, model.kind.theme).tint(model.kind.theme.base) }
        .sheet(item: $model.unlockItem) { PasswordSheet(item: $0).environment(model).environment(\.theme, model.kind.theme).tint(model.kind.theme.base) }
    }
}

/// Covers the window while files are dragged over it.
private struct DropOverlay: View {
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    let isTargeted: Bool

    var body: some View {
        ZStack {
            if isTargeted {
                Rectangle().fill(.regularMaterial)
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(theme.base, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                    .padding(10)
                VStack(spacing: 18) {
                    HStack(spacing: 14) {
                        ForEach(MediaKind.allCases) { kind in
                            Image(systemName: kind.dropSymbol)
                                .font(.system(size: 52, weight: .light))
                                .foregroundStyle(kind.theme.base)
                                .symbolEffect(.bounce, value: isTargeted)
                        }
                    }
                    VStack(spacing: 6) {
                        Text(app.settings.compressOnDrop ? "Drop to Compress" : "Drop to Add")
                            .font(.title.weight(.semibold))
                        Text("Videos, audio, images or PDFs, or whole folders")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.15), value: isTargeted)
        .allowsHitTesting(false)
    }
}

/// Shown instead of the drop zone while ffmpeg, which does the compressing, isn't installed.
struct FFmpegMissingView: View {
    @Environment(AppModel.self) private var app
    @Environment(Workspace.self) private var model

    private static let command = "brew install ffmpeg"

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "shippingbox.circle.fill")
                .font(.system(size: 64, weight: .light))
                .foregroundStyle(.orange)
            VStack(spacing: 6) {
                Text("\(model.kind.pluralTitle) Need ffmpeg")
                    .font(.title2.weight(.semibold))
                Text("ffmpeg compresses videos and audio. Install it with Homebrew, in Terminal:")
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Text(Self.command)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Self.command, forType: .string)
                } label: {
                    Label("Copy", systemImage: "doc.on.doc")
                }
                .help("Copy the command")
            }
            Button("Check Again") { app.locateFFmpeg() }
                .controlSize(.large)
            Text("smol looks in /opt/homebrew/bin, /usr/local/bin and /opt/local/bin.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .multilineTextAlignment(.center)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Hides the window title and lets the toolbar buttons float without a bar behind them.
struct TitlelessWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { WindowObserver() }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class WindowObserver: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.toolbar?.showsBaselineSeparator = false
        }
    }
}

/// The desktop showing through the window, like a sidebar.
struct TranslucentBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
