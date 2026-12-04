import CoreGraphics
import Foundation

/// One thing on screen the tutor can point at. `rect` is in global
/// top-left-origin points (the space CoreGraphics and Accessibility share).
struct ScreenItem: Equatable, Sendable {
    let id: Int
    let text: String
    let rect: CGRect
}

enum ScreenItems {
    /// Vision boxes are normalized with a bottom-left origin.
    static func globalRect(visionBox b: CGRect, display: CGRect) -> CGRect {
        CGRect(x: display.minX + b.minX * display.width,
               y: display.minY + (1 - b.maxY) * display.height,
               width: b.width * display.width,
               height: b.height * display.height)
    }

    /// Merges OCR lines with accessibility controls, drops duplicates and
    /// off-screen entries, and numbers the rest in reading order. OCR lines
    /// are capped at `limit`; controls are always kept (the caller caps them).
    static func build(ocr: [(String, CGRect)], controls: [(String, CGRect)], display: CGRect, limit: Int = 220) -> [ScreenItem] {
        var kept: [(String, CGRect)] = []
        for (index, (text, rect)) in (ocr + controls).enumerated() {
            // OCR comes first, so `kept` holds only lines until the controls start.
            if index < ocr.count, kept.count >= limit { continue }
            let label = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !label.isEmpty, rect.width > 3, rect.height > 3, display.intersects(rect) else { continue }
            // A control that mostly covers an already-listed line adds nothing.
            let duplicate = kept.contains { overlap($0.1, rect) > 0.6 }
            if !duplicate { kept.append((label, rect)) }
        }
        let ordered = kept.sorted {
            abs($0.1.midY - $1.1.midY) > 6 ? $0.1.midY < $1.1.midY : $0.1.minX < $1.1.minX
        }
        return ordered.enumerated().map { ScreenItem(id: $0.offset + 1, text: $0.element.0, rect: $0.element.1) }
    }

    /// Intersection area as a fraction of the smaller rectangle.
    static func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let i = a.intersection(b)
        guard !i.isNull else { return 0 }
        let smaller = min(a.width * a.height, b.width * b.height)
        return smaller > 0 ? (i.width * i.height) / smaller : 0
    }

    static func promptList(_ items: [ScreenItem]) -> String {
        items.map { "\($0.id)| \($0.text.prefix(120))" }.joined(separator: "\n")
    }
}
