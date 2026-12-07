import SwiftUI
import AppKit

@main
struct RlogsApp: App {
    @State private var store = LogStore()
    @AppStorage("zoom") private var zoom: Double = 1

    init() {
        NSApplication.shared.setActivationPolicy(.regular)
        // Set Dock icon explicitly — avoids stale/blank LaunchServices icon cache.
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let icon = NSImage(contentsOf: url) {
            NSApplication.shared.applicationIconImage = icon
        }
        DispatchQueue.main.async { NSApplication.shared.activate(ignoringOtherApps: true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { Updater.shared.check(silent: true) }
    }

    var body: some Scene {
        WindowGroup("Rlogs") {
            ContentView()
                .environment(store)
                .id(zoom)
                .frame(minWidth: 800, minHeight: 500)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1440, height: 820)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { Updater.shared.check(silent: false) }
            }
            CommandGroup(after: .toolbar) {
                Button("Zoom In") { setZoom(zoom + 0.1) }
                    .keyboardShortcut("+", modifiers: .command)
                Button("Zoom In ") { setZoom(zoom + 0.1) }   // Cmd = (same key, no Shift)
                    .keyboardShortcut("=", modifiers: .command)
                Button("Zoom Out") { setZoom(zoom - 0.1) }
                    .keyboardShortcut("-", modifiers: .command)
                Button("Actual Size") { setZoom(1) }
                    .keyboardShortcut("0", modifiers: .command)
                Divider()
            }
        }
    }

    private func setZoom(_ value: Double) {
        let v = min(max((value * 10).rounded() / 10, 0.7), 2.0)
        DT.scale = CGFloat(v)
        zoom = v
    }
}
