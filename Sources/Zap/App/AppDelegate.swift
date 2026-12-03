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

        HotkeyManager.shared.register(actions: [
            .toggleHUD: { [weak coordinator] in
                NSApp.activate(ignoringOtherApps: true)
                coordinator?.toggleHUD()
            },
            .captureContext: { [weak coordinator] in
                NSApp.activate(ignoringOtherApps: true)
                Task { await coordinator?.toggleContextMode() }
            },
            .ask: { [weak coordinator] in
                NSApp.activate(ignoringOtherApps: true)
                coordinator?.showAskMode()
            },
            .live: { [weak coordinator] in
                NSApp.activate(ignoringOtherApps: true)
                coordinator?.toggleLiveMode()
            },
            // The guide reads the app the learner is in, so it must not take focus first.
            .liveGuide: { WayloModule.showGuide() },
            .study: { [weak coordinator] in coordinator?.showStudy() },
        ])

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak coordinator] in
            NSApp.activate(ignoringOtherApps: true)
            coordinator?.toggleHUD()
        }
    }
}
