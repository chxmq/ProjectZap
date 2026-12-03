import AppKit
import SwiftUI

/// Tiny floating pill anchored to the top-center of the screen during a
/// Capture-Context session. It exists so the user always sees that Zap is
/// busy, even though we hide the HUD itself to keep the screenshot clean.
///
/// The pill has two modes:
/// - `.recording` — countdown timer, "stop now" button.
/// - `.processing` — spinner, "preparing summary…" label, no stop button
///   (we can't cancel an in-flight LLM call cleanly).
/// Without the processing mode the pill used to disappear the second
/// recording stopped, leaving the user staring at nothing for the 5-15s
/// it takes the LLM to summarize.
@MainActor
final class RecordingIndicator: ObservableObject {
    enum Mode {
        case recording
        case processing
    }

    @Published var mode: Mode = .recording
    @Published var processingLabel: String = "Preparing summary…"
    @Published var remaining: Int = 0
    @Published var totalDuration: Int = 10
    @Published var isVisible: Bool = false

    private var panel: NSPanel?
    private var ticker: Task<Void, Never>?
    var onStop: (() -> Void)?

    func show(durationSeconds: Int = 10, onStop: @escaping () -> Void) {
        // Calling show() while we're already in `.processing` would clobber
        // the "preparing summary…" pill with a fresh recording countdown,
        // which is never what the caller actually wanted. The legitimate
        // way to start a new recording from a processing state is to
        // `hide()` first.
        if mode == .processing, isVisible {
            return
        }
        self.onStop = onStop
        mode = .recording
        totalDuration = durationSeconds
        remaining = durationSeconds
        isVisible = true

        if panel == nil {
            // NSHostingView (not NSHostingController): the panel retains the view,
            // and the view retains the SwiftUI hierarchy. A controller dropped
            // after show() would deallocate while its view stayed in the panel.
            let hosting = NSHostingView(rootView: RecordingIndicatorView(model: self))
            let panelSize = NSSize(width: 240, height: 48)
            let panel = NSPanel(
                contentRect: NSRect(origin: .zero, size: panelSize),
                styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .statusBar
            panel.isReleasedWhenClosed = false
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.contentView = hosting
            self.panel = panel
        }

        positionPanel()
        panel?.orderFront(nil)

        // Tick every second.
        ticker?.cancel()
        ticker = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled, self.remaining > 0 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                if self.remaining > 0 { self.remaining -= 1 }
            }
        }
    }

    /// Switch the pill from "recording / countdown" to "processing /
    /// summarizing", without hiding it. The countdown timer stops and
    /// the stop button is replaced with a spinner.
    func switchToProcessing(label: String = "Preparing summary…") {
        ticker?.cancel()
        ticker = nil
        processingLabel = label
        mode = .processing
        if !isVisible {
            isVisible = true
            panel?.orderFront(nil)
        }
    }

    func hide() {
        ticker?.cancel()
        ticker = nil
        isVisible = false
        panel?.orderOut(nil)
    }

    func stopTapped() {
        onStop?()
    }

    private func positionPanel() {
        guard let panel else { return }
        // Pick the screen the user is actually working on: prefer the screen
        // containing the cursor, fall back to the screen of the focused
        // window, fall back to main.
        let cursor = NSEvent.mouseLocation
        let cursorScreen = NSScreen.screens.first(where: { $0.frame.contains(cursor) })
        let focusedFrame = AccessibilityReader.focusedWindowFrame()
        let focusedScreen = focusedFrame.flatMap { f in
            NSScreen.screens.first(where: { $0.frame.intersects(f) })
        }
        guard let screen = cursorScreen ?? focusedScreen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = panel.frame.size
        let origin = NSPoint(
            x: visible.midX - size.width / 2,
            y: visible.maxY - size.height - 8
        )
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }
}

private struct RecordingIndicatorView: View {
    @ObservedObject var model: RecordingIndicator

    private var accent: Color {
        switch model.mode {
        case .recording: return ZapTheme.mars
        case .processing: return ZapTheme.amber
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(accent.opacity(0.25))
                    .frame(width: 28, height: 28)
                LightningBoltShape()
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 1.00, green: 0.82, blue: 0.54), accent],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 9, height: 14)
                if model.mode == .recording {
                    PulsingDot(color: accent.opacity(0.9), size: 6)
                        .offset(x: 12, y: -10)
                }
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(model.mode == .recording ? "Zap is recording…" : "Zap is thinking…")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ZapTheme.ink)
                Text(secondaryLabel)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(ZapTheme.inkSoft)
            }

            Spacer(minLength: 0)

            switch model.mode {
            case .recording:
                Button {
                    model.stopTapped()
                } label: {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ZapTheme.ink)
                        .frame(width: 26, height: 26)
                        .background(
                            Circle().fill(accent.opacity(0.6))
                        )
                }
                .buttonStyle(.plain)
                .help("Stop recording now")
            case .processing:
                ProgressView()
                    .controlSize(.small)
                    .tint(accent)
                    .frame(width: 26, height: 26)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Capsule()
                .fill(ZapTheme.surface0.opacity(0.94))
                .overlay(
                    Capsule()
                        .strokeBorder(accent.opacity(0.45), lineWidth: 1)
                )
                .shadow(color: accent.opacity(0.22), radius: 8, x: 0, y: 3)
        )
        .padding(6)
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.18), value: model.mode)
    }

    private var secondaryLabel: String {
        switch model.mode {
        case .recording: return "auto-stops in \(model.remaining)s"
        case .processing: return model.processingLabel
        }
    }
}
