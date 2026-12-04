import Cocoa
import SwiftUI

/// Manages the transparent always-on-top overlay window and the orb that points.
@MainActor
final class OverlayWindowController: NSWindowController {
    static let shared = OverlayWindowController()

    private var dotHostingView: NSView?
    /// Extra overlay views (numbered candidate badges). Cleared by hideDot and
    /// whenever a new dot/banner replaces them.
    private var extraHostingViews: [NSView] = []

    private let orb = OrbModel()
    private lazy var orbHost: NSView = {
        let host = NSHostingView(rootView: OrbOverlayView(model: orb))
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        return host
    }()

    /// Clears the badges, the orb's rings, and the notch's status line (what the overhead banner was).
    private func clearExtraViews() {
        extraHostingViews.forEach { $0.removeFromSuperview() }
        extraHostingViews = []
        orb.clear()
        NotchModel.shared.clearStatus()
    }

    private var lastAnnouncement: (text: String, at: Date)?

    /// The overlay ignores the mouse and is invisible to VoiceOver, so speak the step through it.
    /// The box watcher redraws the same step: repeats within 2 s of the last call stay quiet.
    private func announce(_ text: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled, !text.isEmpty else { return }
        let now = Date()
        defer { lastAnnouncement = (text, now) }
        if let last = lastAnnouncement, last.text == text, now.timeIntervalSince(last.at) < 2 { return }
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    private convenience init() {
        let overlayWindow = OverlayWindow()
        self.init(window: overlayWindow)
    }

    override init(window: NSWindow?) {
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Fly the orb to the given point, where it becomes a ring with an optional
    /// caption just below. `axPoint` is in AX (top-left origin) global coordinates.
    func showDot(at axPoint: CGPoint, caption: String = "") {
        announce(caption) // spoken, so it ignores the on-screen captions setting
        let caption = OverlayPreferences.captions ? caption : ""
        let primary = ScreenCoordinates.primaryScreen?.frame ?? .zero

        // Clamp to the union of all displays (AX space) so a stray/out-of-bounds
        // point is never drawn off every screen. Multi-monitor points stay valid.
        let clamped = ScreenCoordinates.clampToScreens(axPoint)
        if clamped != axPoint {
            DebugLogger.log("DOT", String(format: "WARNING out-of-bounds axPoint=(%.1f,%.1f) clamped=(%.1f,%.1f) bounds=%@",
                axPoint.x, axPoint.y, clamped.x, clamped.y, "\(ScreenCoordinates.axGlobalBounds)"))
        }

        let inBounds = ScreenCoordinates.axGlobalBounds.insetBy(dx: -1, dy: -1).contains(axPoint)
        DebugLogger.logCoordinate("DOT", point: clamped,
            context: "primaryScreen=\(Int(primary.width))x\(Int(primary.height)) inBounds=\(inBounds)")
        fly(to: CGRect(x: clamped.x - 18, y: clamped.y - 18, width: 36, height: 36), corner: 18, caption: caption)
    }

    /// Show a loading spinner at the given point while a fallback is running.
    func showLoading(at axPoint: CGPoint) {
        present(view: AnyView(LoadingDotView()), at: axPoint, size: CGSize(width: 44, height: 44))
    }

    /// Show a bouncing up/down arrow at the scroll bar, prompting the user to
    /// scroll to reveal an off-screen target. `axPoint` is the scroll-bar anchor.
    func showScrollArrow(at axPoint: CGPoint, down: Bool, caption: String) {
        announce(caption)
        let clamped = ScreenCoordinates.clampToScreens(axPoint)
        DebugLogger.logCoordinate("SCROLL", point: clamped, context: "arrow down=\(down)")
        present(view: AnyView(ScrollArrowView(down: down, caption: caption)),
                at: clamped, size: CGSize(width: 240, height: 130))
    }

    /// Flies the orb to the target element and turns it into a box around its
    /// bounds, with the instruction below — a clickable AREA instead of a bare point.
    /// `axRect` is the element's frame in AX (top-left origin) global coords.
    func showHighlight(axRect: CGRect, caption: String) {
        announce(caption)
        let caption = OverlayPreferences.captions ? caption : ""
        fly(to: axRect.insetBy(dx: -6, dy: -6), corner: 9, caption: caption)
        DebugLogger.log("DOT", "highlight box \(Int(axRect.width))x\(Int(axRect.height)) at (\(Int(axRect.midX)),\(Int(axRect.midY)))")
    }

    /// Sends the orb from the notch (or from mid-air, if it is still flying) to
    /// `axRect`, where it springs into the ring.
    private func fly(to axRect: CGRect, corner: CGFloat, caption: String) {
        guard let window = window, let contentView = window.contentView else { return }
        window.setFrame(ScreenCoordinates.globalFrame, display: true)
        dotHostingView?.removeFromSuperview()
        dotHostingView = nil
        clearExtraViews()
        if orbHost.superview == nil {
            orbHost.frame = contentView.bounds
            contentView.addSubview(orbHost)
        }
        orb.point(at: [axRect], corner: corner, caption: caption, overlay: window.frame)
        window.orderFrontRegardless()
    }

    /// Shows numbered badges over several candidate matches, with the instruction in
    /// the notch. Used when detection is confident about MULTIPLE spots ("Empty"
    /// in three places) — the user clicks the correct one to continue.
    func showCandidateBadges(at axPoints: [CGPoint], caption: String) {
        guard let window = window, let contentView = window.contentView, !axPoints.isEmpty else { return }
        window.setFrame(ScreenCoordinates.globalFrame, display: true)
        dotHostingView?.removeFromSuperview()
        dotHostingView = nil
        clearExtraViews()

        let origin = window.frame.origin
        for (i, p) in axPoints.enumerated() {
            let cocoa = ScreenCoordinates.axToCocoa(ScreenCoordinates.clampToScreens(p))
            let size = CGSize(width: 56, height: 56)
            let host = NSHostingView(rootView: AnyView(CandidateBadgeView(number: i + 1, isPrimary: i == 0)))
            host.frame = CGRect(x: cocoa.x - origin.x - size.width / 2,
                                y: cocoa.y - origin.y - size.height / 2,
                                width: size.width, height: size.height)
            host.wantsLayer = true
            host.layer?.backgroundColor = .clear
            contentView.addSubview(host)
            extraHostingViews.append(host)
        }
        DebugLogger.log("DOT", "candidate badges shown: \(axPoints.count)")

        NotchModel.shared.showStatus(caption)
        announce(caption)
        window.orderFrontRegardless()
    }

    /// What was an overhead banner now shows in the notch (see NotchStatus); the dot and
    /// orb go, as they did for the banner. `autoDismissAfter` is for transient lines (errors,
    /// spoken answers); step lines stay until the next step replaces them.
    func showBanner(_ text: String, autoDismissAfter seconds: TimeInterval? = nil) {
        hideDot()
        NotchModel.shared.showStatus(text, autoDismissAfter: seconds)
        announce(text)
    }

    /// Places a SwiftUI overlay view centered horizontally on an AX point, with
    /// the dot anchored at the point and the caption flowing below.
    private func present(view: AnyView, at axPoint: CGPoint, size: CGSize) {
        guard let window = window, let contentView = window.contentView else { return }

        // Keep the overlay spanning all current displays.
        window.setFrame(ScreenCoordinates.globalFrame, display: true)

        // Remove any existing overlay view.
        dotHostingView?.removeFromSuperview()
        clearExtraViews()

        // AX (top-left) → Cocoa global (bottom-left), then relative to the
        // window origin (may be negative on multi-display setups).
        let cocoaGlobal = ScreenCoordinates.axToCocoa(axPoint)
        let windowOrigin = window.frame.origin
        let localCenter = CGPoint(
            x: cocoaGlobal.x - windowOrigin.x,
            y: cocoaGlobal.y - windowOrigin.y
        )

        // The hosting view is sized so the DOT sits at the top-center; the
        // caption extends downward. Position the view so its top-center anchor
        // lands exactly on localCenter.
        let frame = CGRect(
            x: localCenter.x - size.width / 2,
            y: localCenter.y - size.height + 22, // 22 = half the dot, keep dot on point
            width: size.width,
            height: size.height
        )

        let hostingView = NSHostingView(rootView: view)
        hostingView.frame = frame
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = .clear

        contentView.addSubview(hostingView)
        dotHostingView = hostingView
        window.orderFrontRegardless()
        DebugLogger.log("DOT", "present frame=\(frame.integral) winVisible=\(window.isVisible) winFrame=\(window.frame.integral)")
    }

    /// Hide the dot and remove the overlay window from screen.
    func hideDot() {
        dotHostingView?.removeFromSuperview()
        dotHostingView = nil
        clearExtraViews()
        window?.orderOut(nil)
    }
}
