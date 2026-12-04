import SwiftUI
import Combine
import Speech
import AVFoundation

/// Permission setup, opened from the notch's Allow button: each permission Zap
/// uses, then whether the AI provider is ready, with LIVE status. Only Accessibility gates the Continue button.
struct OnboardingView: View {
    /// Called when the user continues (Accessibility granted).
    var onGranted: (() -> Void)?

    /// Observed so saving a key or switching provider in Settings updates the provider row.
    @ObservedObject private var settings = AppSettings.shared

    init(onGranted: (() -> Void)? = nil) {
        self.onGranted = onGranted
        // Saved keys stay unread until warmed, so a returning user's key would otherwise show as missing.
        AppSettings.shared.warmAPIKeyCache()
    }

    /// A local provider needs no key; a cloud one is ready once its key is saved.
    static func providerReady(_ backend: LLMBackend, apiKey: String?) -> Bool {
        !backend.needsAPIKey || apiKey?.isEmpty == false
    }

    @State private var axGranted = AXIsProcessTrusted()
    @State private var screenGranted = ScreenRecordingPermission.isGranted
    @State private var micGranted = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        && SFSpeechRecognizer.authorizationStatus() == .authorized

    private let refresh = Timer.publish(every: 1.0, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "cursorarrow.rays")
                .font(.system(size: 44))
                .foregroundColor(.red)

            Text("Welcome to Zap")
                .font(.largeTitle)
                .fontWeight(.bold)

            Text("Zap answers questions about your screen and points at each step of a task. It needs these permissions to see your screen and hear you.")
                .multilineTextAlignment(.center)
                .foregroundColor(.secondary)

            VStack(spacing: 10) {
                PermissionRow(
                    granted: axGranted,
                    title: "Accessibility",
                    detail: "Required. Reads an app's buttons and menus so Zap can point at them",
                    buttonTitle: "Open Settings"
                ) {
                    openPane("Privacy_Accessibility")
                }
                PermissionRow(
                    granted: screenGranted,
                    title: "Screen Recording",
                    detail: "Lets Zap see your screen to answer questions and find controls",
                    buttonTitle: "Grant"
                ) {
                    if !ScreenRecordingPermission.request() {
                        ScreenRecordingPermission.openSettings()
                    }
                }
                PermissionRow(
                    granted: micGranted,
                    title: "Microphone & Speech Recognition",
                    detail: "Lets you speak to Zap instead of typing",
                    buttonTitle: "Grant"
                ) {
                    let mic = AVCaptureDevice.authorizationStatus(for: .audio)
                    if mic == .notDetermined || SFSpeechRecognizer.authorizationStatus() == .notDetermined {
                        // A system prompt will ask; Settings would cover it.
                        MicHandler.shared.requestPermission()
                    } else {
                        // Prompts used up: open the pane for whichever is still off.
                        openPane(mic == .authorized ? "Privacy_SpeechRecognition" : "Privacy_Microphone")
                    }
                }
                PermissionRow(
                    granted: Self.providerReady(settings.llmBackend, apiKey: settings.apiKey),
                    title: "AI provider",
                    detail: Self.providerReady(settings.llmBackend, apiKey: settings.apiKey)
                        ? "Using \(settings.llmBackend.displayName)"
                        : "Add your \(settings.llmBackend.displayName) API key, or pick a local model",
                    buttonTitle: "Open Settings"
                ) {
                    SettingsWindow.show(tab: .provider)
                }
            }
            .padding(14)
            .background(Color.gray.opacity(0.1))
            .cornerRadius(12)

            Button(axGranted ? "Continue" : "Grant Accessibility to continue") {
                if axGranted { onGranted?() }
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(!axGranted)

            if !axGranted {
                Text("Turn Zap on in System Settings → Privacy & Security → Accessibility. This window updates by itself.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            } else if !screenGranted || !micGranted {
                Text("You can continue now. Without Screen Recording Zap can't see your screen; without the microphone you can still type.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(28)
        .frame(width: 460)
        .onReceive(refresh) { _ in
            axGranted = AXIsProcessTrusted()
            screenGranted = ScreenRecordingPermission.isGranted
            micGranted = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
                && SFSpeechRecognizer.authorizationStatus() == .authorized
        }
    }

    private func openPane(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }
}

/// One permission line: live status dot, name + why, and an action button
/// that disappears once granted.
struct PermissionRow: View {
    let granted: Bool
    let title: String
    let detail: String
    let buttonTitle: String
    let action: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle")
                .foregroundColor(granted ? .green : .secondary)
                .font(.system(size: 18))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body).fontWeight(.medium)
                Text(detail).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if !granted {
                Button(buttonTitle, action: action)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
        }
    }
}


