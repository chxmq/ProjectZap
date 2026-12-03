import AVFoundation
import SwiftUI

/// Only what Zap needs: the Gemini key and three permissions.
struct StudySettingsView: View {
    @State private var key = ""
    @State private var saved = !(AppSettings.shared.apiKey(for: .gemini) ?? "").isEmpty
    @State private var error: String?
    @State private var refresh = 0

    var body: some View {
        Form {
            Section("Gemini API key") {
                SecureField(saved ? "A key is saved. Paste to replace it." : "Paste your key", text: $key)
                    .onSubmit(save)
                HStack {
                    Text(error ?? (saved ? "Saved in \(KeychainHelper.storeName)." : "No key saved yet."))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Save", action: save).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            Section("Permissions") {
                permission("Screen Recording", "to see the problem", PermissionChecker.hasScreenRecordingPermission) {
                    PermissionChecker.requestScreenRecordingPermission()
                    PermissionChecker.openScreenRecordingSettings()
                }
                permission("Accessibility", "to point at it accurately", PermissionChecker.isAccessibilityTrusted) {
                    PermissionChecker.promptAccessibilitySettings()
                    PermissionChecker.openAccessibilitySettings()
                }
                permission("Microphone", "to speak your doubt", PermissionChecker.microphoneStatus == .authorized) {
                    PermissionChecker.requestMicrophone { granted in
                        refresh += 1
                        if !granted { PermissionChecker.openMicrophoneSettings() }
                    }
                }
            }
            .id(refresh)
            Section {
                LabeledContent("Ask Zap", value: "⌘⇧Space")
            } footer: {
                Text("Screenshots and spoken doubts are sent to Google Gemini.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 420)
        // Re-read permissions after the student comes back from System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh += 1 }
    }

    private func permission(_ name: String, _ why: String, _ granted: Bool, allow: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(name)
                Text(why).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Allow", action: allow)
            }
        }
    }

    private func save() {
        guard !key.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        do {
            try AppSettings.shared.setAPIKey(key, for: .gemini)
            key = ""
            saved = true
            error = nil
        } catch {
            self.error = "Could not save: \(error.localizedDescription)"
        }
    }
}
