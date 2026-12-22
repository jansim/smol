import AppKit
import SmolModules
import SwiftUI

@main
struct SmolApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var app = AppModel.shared

    /// What the menus act on.
    private var model: Workspace { app.workspace }

    var body: some Scene {
        Window("smol", id: "main") {
            ContentView()
                .environment(app)
                .frame(minHeight: 500)
        }
        .defaultSize(width: 1200, height: 740)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Open…") { app.openPanel() }
                    .keyboardShortcut("o")
            }
            CommandGroup(before: .toolbar) {
                ForEach(Array(MediaKind.allCases.enumerated()), id: \.element) { index, kind in
                    Toggle(kind.title, isOn: Binding(get: { app.kind == kind }, set: { _ in app.kind = kind }))
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                }
                Divider()
            }
            CommandMenu("Compression") {
                Button("Compress") { model.compress() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!model.canCompress)
                Button("Stop Compressing") { model.cancel() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!model.isCompressing || model.isCancelling)
                Divider()
                Picker("Profile", selection: Binding(get: { model.level }, set: { model.level = $0 })) {
                    ForEach(CompressionLevel.allCases) { Text(model.displayName(of: $0)).tag($0) }
                }
                .disabled(model.isCompressing)
                Button("Reset Profile") { model.reset(model.level) }
                    .disabled(!model.isCustomized(model.level) || model.isCompressing)
                Button(model.isBatch ? "Revert All to Originals" : "Revert to Original") {
                    model.revert(model.revertible)
                }
                .keyboardShortcut("z", modifiers: [.command, .option])
                .disabled(model.revertible.isEmpty)
                Divider()
                Button("Compare Before and After") { model.compareItem = model.current }
                    .keyboardShortcut("y", modifiers: [.command, .option])
                    .disabled(!(model.current.map(model.canCompare) ?? false))
                Button("Close") { model.close() }
                    .keyboardShortcut(.delete, modifiers: [.command, .shift])
                    .disabled(model.items.isEmpty || model.isCompressing)
            }
        }

        Settings {
            SettingsView()
                .environment(app)
                .tint(app.kind.theme.base)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched from `swift run` rather than as a bundled app.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    /// ffmpeg may have been installed meanwhile, or the Trash emptied.
    func applicationDidBecomeActive(_ notification: Notification) {
        MainActor.assumeIsolated {
            AppModel.shared.refresh()
        }
    }

    /// Files dropped onto the Dock icon or opened with "Open With".
    func application(_ application: NSApplication, open urls: [URL]) {
        // Not right away: while it handles this event, macOS 27 draws the window in the middle of every change to the
        // model. What it draws then still has the old value, and isn't updated anymore.
        DispatchQueue.main.async { _ = AppModel.shared.add(urls) }
    }

    /// Closing the window during a run lets it finish; the Dock icon brings the window back.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        MainActor.assumeIsolated { !AppModel.shared.isCompressing }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { AppModel.shared.shouldTerminate() }
    }
}
