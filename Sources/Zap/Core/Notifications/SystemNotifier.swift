import Foundation
import UserNotifications

/// Thin wrapper around `UNUserNotificationCenter` for one-off banners
/// (Capture-Context done, Live ended, etc.) so the user gets pinged even
/// when their focus is in another app and the Zap HUD isn't on screen.
///
/// We request authorization lazily — the first time we try to post — so
/// users who never trigger a notifiable action never see a permission
/// prompt. If the user denies permission we fall back to silently doing
/// nothing; the in-HUD toast still serves as the visible confirmation.
enum SystemNotifier {
    /// Memoizes the auth result so we don't pester the OS on every call.
    /// All reads/writes stay on the main actor so concurrent `notify` calls
    /// can't race through `.unknown` and double-request authorization.
    @MainActor
    private static var authState: AuthState = .unknown

    private enum AuthState {
        case unknown
        case granted
        case denied
    }

    static func notify(title: String, body: String, identifier: String = UUID().uuidString) {
        Task { @MainActor in
            await ensureAuthorized()
            guard authState == .granted else { return }

            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default

            let request = UNNotificationRequest(
                identifier: identifier,
                content: content,
                // nil trigger = deliver immediately.
                trigger: nil
            )
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    @MainActor
    private static func ensureAuthorized() async {
        if authState != .unknown { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            authState = .granted
            return
        case .denied:
            authState = .denied
            return
        case .notDetermined:
            // First time — request permission. macOS will show a prompt.
            // .alert + .sound is enough for a banner; we don't need
            // badge or critical alerts.
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            authState = granted ? .granted : .denied
        @unknown default:
            authState = .denied
        }
    }
}
