import Foundation
import AppKit
import CoreGraphics
import ApplicationServices

/// Keeping a shown box on its target while the screen moves under it.
extension GuidanceEngine {
    // MARK: - Keeping a shown box on its target

    /// The screen is read once per step, so without this a box stays where the screen was when it
    /// was read. While a box shows: an AX target is followed as it moves (scroll, reflow, resize),
    /// and re-found when it disappears or something covers it; any other target is re-found once
    /// the window moves, a dialog or menu opens, or the page scrolls. A switch to another app is
    /// ignored: the learner is just looking elsewhere.
    func startBoxWatch(element: AXUIElement?, frame: CGRect?) {
        stopBoxWatch()
        let token = locateToken
        let stepIndex = currentStepIndex
        let pid = TargetAppTracker.shared.targetPID
        let started = Date()
        // Window place and count, an open dialog or menu. Not the window title: a browser or mail
        // title changes by itself (unread counts) and would re-find for nothing.
        func screenState() -> String {
            let ax = AXTreeReader.shared
            return "\(String(describing: ax.targetFocusedWindowFrame()))|\(ax.targetWindowList().count)|\(ax.targetFocusedDialogFrame() != nil)|\(ax.targetHasOpenMenu())"
        }
        let shownState = screenState()
        var previousState = shownState
        var shownFrame = frame
        var ticks = 0
        watchPixels = nil
        // From the step's first box, so a re-find does not restart the window.
        let boxSince = stepBoxSince ?? Date()
        stepBoxSince = boxSince
        if Self.shouldScreenCheck(elapsed: Date().timeIntervalSince(boxSince), refinds: pixelRefinds) {
            Task { await self.screenCheck(token: token, stepIndex: stepIndex) }   // the "as shown" look
        }
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] _ in
            Task { @MainActor in self?.lastScrollAt = Date() }
        }
        boxWatch = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                guard self.isRunning, self.state == .showing, token == self.locateToken,
                      stepIndex == self.currentStepIndex else { self.stopBoxWatch(); return }
                guard TargetAppTracker.shared.targetPID == pid else { return }
                ticks += 1
                if ticks % 5 == 0, Self.shouldScreenCheck(elapsed: Date().timeIntervalSince(boxSince), refinds: self.pixelRefinds) {   // every 2.5 s
                    Task { await self.screenCheck(token: token, stepIndex: stepIndex) }
                }
                if let element {
                    guard let now = AXTreeReader.shared.liveFrame(of: element) else { self.refind("the target is gone"); return }
                    let centre = CGPoint(x: now.midX, y: now.midY)
                    // Once showTarget has handled a cover this step it shows the box anyway; re-finding again would loop.
                    if !self.coverHandled, AXTreeReader.shared.isCovered(element, at: centre) { self.refind("something covers the target"); return }
                    if let old = shownFrame, abs(now.midX - old.midX) + abs(now.midY - old.midY) + abs(now.width - old.width) > 4 {
                        shownFrame = now
                        self.followTarget(to: now, stepIndex: stepIndex)
                    }
                    return
                }
                let scrolled = self.lastScrollAt > started && Date().timeIntervalSince(self.lastScrollAt) > 0.6
                let state = screenState()
                // Changed, and the same for two ticks: the window has stopped moving.
                if scrolled || (state != shownState && state == previousState) {
                    self.refind(scrolled ? "the page scrolled" : "the window or dialog changed")
                }
                previousState = state
            }
        }
    }

    /// Every 2.5 s while a box shows: a fresh screenshot of the target's window (it stays on this
    /// Mac). A real change there that the AX checks can't see (a new page, a pop-up drawn inside
    /// it, content that moved) finds the target again. Video or animation would change it every
    /// time, so at most 3 such re-finds per step; and only in the step's first 2 minutes of
    /// showing, so a box left up for hours does not screenshot all that time.
    private func screenCheck(token: Int, stepIndex: Int) async {
        guard let capture = await ScreenCapturer.shared.captureActiveScreen(scale: 0.25),
              isRunning, state == .showing, token == locateToken, stepIndex == currentStepIndex else { return }
        let screen = ScreenCoordinates.axFrame(of: capture.screen)
        let window = AXTreeReader.shared.targetFocusedWindowFrame().flatMap { Self.normalized($0, in: screen) }
        let image = window.flatMap { capture.image.cropNormalized(x: $0.minX, y: $0.minY, w: $0.width, h: $0.height) } ?? capture.image
        guard let pixels = ScreenCapturer.tinyHash(image) else { return }
        guard let shown = watchPixels else { watchPixels = pixels; return }
        guard !ScreenCapturer.framesMatch(shown, pixels) else { return }
        pixelRefinds += 1
        refind("the screen changed (\(pixelRefinds)/3)")
    }

    /// Whether a shown box still gets screenshot checks: only for the step's first
    /// GuideConfig.screenCheckWindow seconds, and until 3 of them have re-found the target.
    static func shouldScreenCheck(elapsed: TimeInterval, refinds: Int) -> Bool {
        elapsed < GuideConfig.screenCheckWindow && refinds < 3
    }

    /// A window's place on its screen as fractions (0–1), or nil when it is mostly off that screen.
    static func normalized(_ window: CGRect, in screen: CGRect) -> CGRect? {
        let w = window.intersection(screen)
        guard !w.isNull, w.width > 40, w.height > 40, screen.width > 0, screen.height > 0 else { return nil }
        return CGRect(x: (w.minX - screen.minX) / screen.width, y: (w.minY - screen.minY) / screen.height,
                      width: w.width / screen.width, height: w.height / screen.height)
    }

    func stopBoxWatch() {
        boxWatch?.invalidate()
        boxWatch = nil
        if let monitor = scrollMonitor { NSEvent.removeMonitor(monitor) }
        scrollMonitor = nil
    }

    /// The AX target moved: move the box and the click area with it.
    private func followTarget(to frame: CGRect, stepIndex: Int) {
        guard steps.indices.contains(stepIndex) else { return }
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        currentTargetAX = centre
        lastStepCapture = nil   // the screenshot predates the move; harvest/IconMemory would pair it with the new spot
        if let box = highlightableFrame(frame) {
            OverlayWindowController.shared.showHighlight(axRect: box, caption: currentInstruction)
        } else {
            OverlayWindowController.shared.showDot(at: centre, caption: currentInstruction)
        }
        // A "pick any" step keeps its any-click advance; only a pointed-at target moves its click area.
        guard stepLayer != "choice" else { return }
        installClickMonitor(target: centre, targetRect: highlightableFrame(frame), forStep: stepIndex,
                            secondary: isSecondaryClickStep(steps[stepIndex]), strict: true)
    }

    /// The shown box went stale: hide it and find the step's target again on the screen as it is
    /// now, without reading the instruction out again.
    private func refind(_ why: String) {
        stopBoxWatch()
        guard isRunning, steps.indices.contains(currentStepIndex) else { return }
        DebugLogger.log("WATCH", "\(why) — finding step \(currentStepIndex + 1) again")
        OverlayWindowController.shared.hideDot()
        removeClickMonitor()
        let step = keystrokeRerouted(steps[currentStepIndex]) ?? steps[currentStepIndex]
        Task { await self.locateAndShow(step: step) }
    }
}
