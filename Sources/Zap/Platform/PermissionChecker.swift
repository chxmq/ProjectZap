import AppKit
import AVFoundation
import ApplicationServices
import Speech

enum PermissionChecker {

    static var microphoneStatus: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    static func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

}
