import AppKit
import CoreGraphics
import Foundation

enum LiveGuideAutomationExecutor {
    static func clickNormalized(
        xNorm: Double,
        yNorm: Double,
        on screen: NSScreen
    ) throws {
        let frame = screen.frame
        let x = frame.minX + (CGFloat(xNorm) * frame.width)
        // model coords are top-left origin; mac event coords are bottom-left origin.
        let y = frame.maxY - (CGFloat(yNorm) * frame.height)
        let point = CGPoint(x: x, y: y)

        guard let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left),
              let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left)
        else {
            throw NSError(domain: "Zap", code: 360, userInfo: [NSLocalizedDescriptionKey: "Unable to synthesize click event."])
        }

        move.post(tap: .cghidEventTap)
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
