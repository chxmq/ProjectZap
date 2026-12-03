import AppKit
import AVFoundation
import ApplicationServices
import Speech

enum PermissionChecker {
    /// Screen Recording permission (best-effort; ScreenCaptureKit prompts on first use).
    static var hasScreenRecordingPermission: Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func requestScreenRecordingPermission() {
        _ = CGRequestScreenCaptureAccess()
    }

    static var microphoneStatus: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    static func requestMicrophone(completion: @escaping (Bool) -> Void) {
        switch microphoneStatus {
        case .authorized:
            completion(true)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async { completion(granted) }
            }
        default:
            completion(false)
        }
    }

    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    static var speechAuthorizationStatus: SFSpeechRecognizerAuthorizationStatus {
        SFSpeechRecognizer.authorizationStatus()
    }

    static func requestSpeechRecognition(completion: @escaping (Bool) -> Void) {
        SFSpeechRecognizer.requestAuthorization { status in
            DispatchQueue.main.async {
                completion(status == .authorized)
            }
        }
    }

    static func promptAccessibilitySettings() {
        let options = [kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openAccessibilitySettings() {
        openPrivacyPane("Accessibility")
    }

    static func openScreenRecordingSettings() {
        openPrivacyPane("ScreenCapture")
    }

    static func openMicrophoneSettings() {
        openPrivacyPane("Microphone")
    }
}
