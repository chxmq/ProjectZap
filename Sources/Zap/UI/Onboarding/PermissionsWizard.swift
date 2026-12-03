import SwiftUI

struct PermissionsWizard: View {
    @State private var refresher = UUID()
    @State private var micStatus = PermissionChecker.microphoneStatus
    @State private var speechStatus = PermissionChecker.speechAuthorizationStatus
    @State private var refreshTimer: Timer?
    @State private var resetMessage: String?

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZapBackground()
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        ZapWordmark(size: .medium)
                        Text("permissions")
                            .font(.system(size: 18, weight: .regular, design: .serif))
                            .italic()
                            .foregroundStyle(ZapTheme.amber)
                    }
                    Text("macOS handles the privacy switches. Zap needs all four to capture screen + voice context.")
                        .font(.system(size: 12))
                        .foregroundStyle(ZapTheme.inkSoft)
                }

                VStack(spacing: 10) {
                    row(
                        title: "Screen Recording",
                        subtitle: "Capture window/display contents.",
                        granted: PermissionChecker.hasScreenRecordingPermission,
                        grantAction: {
                            PermissionChecker.requestScreenRecordingPermission()
                            PermissionChecker.openScreenRecordingSettings()
                        }
                    )
                    row(
                        title: "Accessibility",
                        subtitle: "Read focused window text + register hotkey.",
                        granted: PermissionChecker.isAccessibilityTrusted,
                        grantAction: {
                            PermissionChecker.promptAccessibilitySettings()
                            PermissionChecker.openAccessibilitySettings()
                        }
                    )
                    row(
                        title: "Microphone",
                        subtitle: "Record short voice notes.",
                        granted: micStatus == .authorized,
                        grantAction: {
                            PermissionChecker.requestMicrophone { _ in
                                micStatus = PermissionChecker.microphoneStatus
                            }
                            PermissionChecker.openMicrophoneSettings()
                        }
                    )
                    row(
                        title: "Speech Recognition",
                        subtitle: "Transcribe voice notes locally.",
                        granted: speechStatus == .authorized,
                        grantAction: {
                            PermissionChecker.requestSpeechRecognition { granted in
                                speechStatus = granted ? .authorized : PermissionChecker.speechAuthorizationStatus
                            }
                            PermissionChecker.openPrivacyPane("SpeechRecognition")
                        }
                    )
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("If a switch was already off, toggle it twice in System Settings → Privacy & Security to re-grant. Zap may need to be relaunched.")
                        .font(.system(size: 11))
                        .foregroundStyle(ZapTheme.inkFaint)

                    HStack(spacing: 8) {
                        Button {
                            resetAllSystemPermissions()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.counterclockwise.circle")
                                Text("Reset System Permissions")
                            }
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(ZapTheme.ink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)

                        if let resetMessage {
                            Text(resetMessage)
                                .font(.system(size: 11))
                                .foregroundStyle(ZapTheme.aurora)
                        }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(24)
        }
        .frame(width: 560, height: 460)
        .preferredColorScheme(.dark)
        .id(refresher)
        .onAppear { startPolling() }
        .onDisappear { stopPolling() }
    }

    @ViewBuilder
    private func row(title: String, subtitle: String, granted: Bool, grantAction: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle()
                    .fill(granted ? ZapTheme.aurora.opacity(0.18) : ZapTheme.amber.opacity(0.18))
                    .frame(width: 28, height: 28)
                Image(systemName: granted ? "checkmark" : "exclamationmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(granted ? ZapTheme.aurora : ZapTheme.amber)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(ZapTheme.ink)
                Text(subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ZapTheme.inkSoft)
            }
            Spacer()
            Button {
                grantAction()
            } label: {
                Text(granted ? "Open Settings" : "Grant")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(granted ? ZapTheme.inkSoft : Color(red: 0.1, green: 0.05, blue: 0.06))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        Group {
                            if granted {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.white.opacity(0.07))
                            } else {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(ZapTheme.marsGradient)
                            }
                        }
                    )
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(ZapTheme.surfaceStroke, lineWidth: 1)
        )
    }

    private func startPolling() {
        refreshTimer?.invalidate()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { _ in
            Task { @MainActor in
                micStatus = PermissionChecker.microphoneStatus
                speechStatus = PermissionChecker.speechAuthorizationStatus
                refresher = UUID()
            }
        }
    }

    private func stopPolling() {
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    private func resetAllSystemPermissions() {
        let services = ["ScreenCapture", "Accessibility", "Microphone", "SpeechRecognition", "AppleEvents"]
        let bundleID = Bundle.main.bundleIdentifier ?? "com.zap.app"
        let tccutil = URL(fileURLWithPath: "/usr/bin/tccutil")
        for service in services {
            let task = Process()
            task.executableURL = tccutil
            task.arguments = ["reset", service, bundleID]
            task.standardOutput = Pipe()
            task.standardError = Pipe()
            try? task.run()
            task.waitUntilExit()
        }
        micStatus = PermissionChecker.microphoneStatus
        speechStatus = PermissionChecker.speechAuthorizationStatus
        refresher = UUID()
        resetMessage = "Reset. Quit Zap and reopen, then grant fresh."
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(6))
            if resetMessage?.hasPrefix("Reset") == true { resetMessage = nil }
        }
    }
}
