import AppKit
import SwiftUI

/// Click-through full-screen layer that boxes the lines the tutor means.
@MainActor
final class HighlightOverlay {
    private final class Window: NSPanel {
        // AppKit would otherwise push the window below the menu bar and shift every box.
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }

    private var window: NSPanel?

    func show(_ rects: [CGRect], on shot: ScreenSnapshot, tint: Color) {
        hide()
        guard !rects.isEmpty else { return }
        let local = rects.map { $0.offsetBy(dx: -shot.display.minX, dy: -shot.display.minY) }
        let panel = Window(contentRect: shot.screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        // Above open menus, which is where many guided steps point.
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: HighlightView(rects: local, tint: tint))
        panel.setFrame(shot.screen.frame, display: true)
        panel.orderFrontRegardless()
        window = panel
    }

    func hide() {
        window?.orderOut(nil)
        window = nil
    }
}

private struct HighlightView: View {
    let rects: [CGRect]
    let tint: Color
    @State private var settled = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(rects.enumerated()), id: \.offset) { _, rect in
                let box = rect.insetBy(dx: -8, dy: -5)
                RoundedRectangle(cornerRadius: 7)
                    .fill(tint.opacity(0.12))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(tint, lineWidth: 2.5))
                    .shadow(color: tint.opacity(0.8), radius: settled ? 6 : 18)
                    .frame(width: box.width, height: box.height)
                    .scaleEffect(settled ? 1 : 1.12)
                    .offset(x: box.minX, y: box.minY)
            }
        }
        .ignoresSafeArea()
        .onAppear { withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { settled = true } }
    }
}
