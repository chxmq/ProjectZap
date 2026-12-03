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
            Button("Ask ZAP Study  ⌘⇧Space") { appDelegate.coordinator.showStudy() }
            Button("Revision Log") { appDelegate.coordinator.openRevision() }
            Divider()
            Button("Settings…") {
                NSApp.activate(ignoringOtherApps: true)
                appDelegate.coordinator.openSettingsWindow()
            }
            .keyboardShortcut(",", modifiers: .command)
            Divider()
            Button("Quit ZAP Study") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: "bolt.fill")
                .symbolRenderingMode(.monochrome)
                .accessibilityLabel("ZAP Study")
        }
        .menuBarExtraStyle(.menu)
    }
}
