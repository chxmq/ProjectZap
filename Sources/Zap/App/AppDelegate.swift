import AppKit
import Speech

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = AppCoordinator()

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        coordinator.setupPanels()
        WayloModule.start()

        SFSpeechRecognizer.requestAuthorization { _ in
            _ = SFSpeechRecognizer(locale: Locale.current)
        }

        // One way in. The notch panel never takes focus from the app Zap reads.
        HotkeyManager.shared.register(actions: [
            .study: { ZapNotch.shared.open() },
            .liveGuide: { ZapNotch.shared.open() },
        ])

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            ZapNotch.shared.open()
        }
    }
}
