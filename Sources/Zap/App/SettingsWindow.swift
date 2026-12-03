import AppKit
import SwiftUI

/// Zap's only window besides the notch panel.
@MainActor
enum SettingsWindow {
    private static var window: NSWindow?

    static func show(tab: SettingsTab? = nil) {
        if let tab { SettingsWindowHandle.shared.requestedTab = tab }
        if window == nil {
            let created = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            created.title = "Zap Settings"
            created.styleMask = [.titled, .closable, .miniaturizable]
            created.isReleasedWhenClosed = false
            // Dark title bar and plum backing from the first frame, so a light system theme never flashes through.
            created.appearance = NSAppearance(named: .darkAqua)
            created.backgroundColor = NSColor(ZapTheme.surface1)
            created.center()
            window = created
            SettingsWindowHandle.shared.window = created
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
