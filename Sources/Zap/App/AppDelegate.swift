import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let coordinator = AppCoordinator()

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        coordinator.setupPanels()


        HotkeyManager.shared.register(actions: [
            .study: { [weak coordinator] in coordinator?.showStudy() },
        ])

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak coordinator] in
            coordinator?.showStudy()
        }
    }
}
