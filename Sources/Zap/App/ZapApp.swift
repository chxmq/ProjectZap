import AppKit
import SwiftUI

/// SwiftUI `MenuBarExtra` is the supported path for menu bar items on recent macOS and
/// participates correctly in Control Center / “Show in Menu Bar” toggles. A plain
/// `NSStatusItem` can stay invisible even when the toggle is on.
@main
struct ZapApplication: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            Button("Show Zap  ⌘⇧;") {
                NSApp.activate(ignoringOtherApps: true)
                appDelegate.coordinator.toggleHUD()
            }
            Button("Guide me in any app  ⌘⇧G") { WayloModule.showGuide() }
            Button("Study a doubt  ⌘⇧Space") { appDelegate.coordinator.showStudy() }
            Button("Revision Log") { appDelegate.coordinator.openRevision() }
            Button("Permissions…") { appDelegate.coordinator.openPermissionsWindow() }
            Divider()
            Button("Settings…") {
                NSApp.activate(ignoringOtherApps: true)
                appDelegate.coordinator.openSettingsWindow()
            }
            .keyboardShortcut(",", modifiers: .command)
            Divider()
            Button("Quit Zap") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: "bolt.fill")
                .symbolRenderingMode(.monochrome)
                .accessibilityLabel("Zap")
        }
        .menuBarExtraStyle(.menu)
    }
}
