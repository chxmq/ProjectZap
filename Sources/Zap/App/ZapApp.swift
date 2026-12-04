import AppKit
import SwiftUI

/// The menu bar bolt: open Zap, see History, change Settings.
@main
struct ZapApplication: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @ObservedObject private var settings = AppSettings.shared

    var body: some Scene {
        MenuBarExtra {
            Button("Open Zap  \(settings.displayName(for: .openZap))") { NotchModel.shared.open() }
            Button("History") { NotchModel.shared.open(.history) }
            Divider()
            Button("Settings…") { SettingsWindow.show() }
                .keyboardShortcut(",", modifiers: .command)
            Button("Check for Updates…") { appDelegate.updater?.checkForUpdates(nil) }
                .disabled(appDelegate.updater == nil)
                .help(appDelegate.updater == nil ? "This build has no update feed; download new versions from the website." : "")
            Divider()
            Button("Quit Zap") { NSApp.terminate(nil) }
                .keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: "bolt.fill")
                .symbolRenderingMode(.monochrome)
                .accessibilityLabel("Zap")
        }
        .menuBarExtraStyle(.menu)
    }
}
