import AppKit
import SwiftUI

/// Click-through layer over every display that rings the lines the tutor means.
/// The orb flies in from the notch and becomes the rings.
@MainActor
final class HighlightOverlay {
    private final class Window: NSPanel {
        // AppKit would otherwise push the window below the menu bar and shift every box.
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    private let orb = OrbModel()
    private var window: NSPanel?

    /// `rects` are in global top-left points.
    func show(_ rects: [CGRect]) {
        guard !rects.isEmpty else { return hide() }
        let panel = window ?? makePanel()
        window = panel
        // Spans every display, so the orb can fly from the notch to any screen.
        panel.setFrame(ScreenCoordinates.globalFrame, display: true)
        orb.point(at: rects.map { $0.insetBy(dx: -8, dy: -5) }, corner: 7, caption: "", overlay: panel.frame)
        panel.orderFrontRegardless()
    }

    func hide() {
        orb.clear()
        window?.orderOut(nil)
    }

    private func makePanel() -> NSPanel {
        let panel = Window(contentRect: ScreenCoordinates.globalFrame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        // Above open menus, which is where many guided steps point.
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: OrbOverlayView(model: orb))
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }
}
