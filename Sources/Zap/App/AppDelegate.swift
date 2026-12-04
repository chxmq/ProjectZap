import AppKit
import MetricKit
import Sparkle
import Speech

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, MXMetricManagerSubscriber {
    /// Sparkle, created at launch only when the build carries a feed and its key (scripts/build-app.sh); nil = updates off.
    let updater: SPUStandardUpdaterController? = {
        let info = Bundle.main.infoDictionary ?? [:]
        guard info["SUFeedURL"] != nil, info["SUPublicEDKey"] != nil else { return nil }
        return SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }()

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    /// Log lines are written on a background queue; keep the last ones on a normal quit.
    func applicationWillTerminate(_ notification: Notification) { DebugLogger.flush() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // AX calls and the key event tap share the main thread; set on the system-wide
        // element this is the global AX timeout (default ~6 s), so a hung app cannot stall all input.
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.5)
        MXMetricManager.shared.add(self)
        GuideModule.start()
        // Load Kokoro now so the first line is not read by the Apple voice while it loads.
        if OverlayPreferences.speak, OverlayPreferences.useKokoro() { KokoroVoice.shared.prepare() }
        SFSpeechRecognizer.requestAuthorization { _ in }
        // Every way in lands in the notch panel, which never takes focus from the app Zap reads.
        HotkeyManager.shared.register(actions: [
            .openZap: { NotchModel.shared.open() },
            .toggleZap: { NotchController.shared.toggle() },
            .speak: {
                NotchModel.shared.open()
                NotchModel.shared.toggleListening()
            },
            .nextStep: {
                if GuidanceEngine.shared.isRunning { GuidanceEngine.shared.nextStep() } else { NotchModel.shared.open() }
            },
            .history: { NotchModel.shared.open(.history) },
        ])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { NotchModel.shared.open() }
    }

    /// Crash and hang reports from MetricKit (the OS sends them on a later launch); kept on this Mac only.
    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        DebugLogger.saveDiagnostics(payloads.map { $0.jsonRepresentation() },
                                    in: DebugLogger.logFolder.appendingPathComponent("diagnostics", isDirectory: true))
    }

    /// Clicking Zap in the Dock opens the notch panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NotchModel.shared.open()
        return false
    }
}
