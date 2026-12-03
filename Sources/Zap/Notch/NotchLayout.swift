import CoreGraphics

/// What Zap shows in the notch.
enum NotchPhase: Equatable {
    /// Nothing: on a notched Mac the shape is exactly the notch, black on black.
    case closed
    /// The pointer is on the notch: the shape swells a little so Zap can be found.
    case peek
    /// A guide is running: wings beside the notch carry the bolt and the step count.
    case live
    /// The panel: the field, an answer, the guide, or History.
    case open
}

/// Where the notch is and how big Zap's shape is in each phase, in global AppKit screen points
/// (bottom-left origin; external displays can sit at negative or offset origins).
struct NotchLayout: Equatable {
    /// The hardware notch, or a stand-in at the top centre of a screen without one.
    let notch: CGRect
    let hasNotch: Bool
    let screen: CGRect

    /// The window never resizes or moves while in use: only the shape inside it animates.
    static let canvasSize = CGSize(width: 680, height: 480)
    static let openWidth: CGFloat = 460
    static let maxOpenHeight: CGFloat = 440
    static let peekGrowth = CGSize(width: 24, height: 4)
    static let wingWidth: CGFloat = 76
    /// Pointer slop around the shape, so the edge is easy to hit and hover does not flicker.
    static let hitSlop = CGSize(width: 12, height: 8)
    static let standIn = CGSize(width: 185, height: 32)

    /// `auxLeftWidth` / `auxRightWidth` are `NSScreen.auxiliaryTopLeftArea/RightArea` widths, nil without a notch.
    init(screenFrame: CGRect, auxLeftWidth: CGFloat?, auxRightWidth: CGFloat?, safeAreaTop: CGFloat, menuBarHeight: CGFloat) {
        screen = screenFrame
        if let left = auxLeftWidth, let right = auxRightWidth, safeAreaTop > 0, screenFrame.width - left - right > 0 {
            hasNotch = true
            let size = CGSize(width: screenFrame.width - left - right, height: safeAreaTop)
            notch = CGRect(x: screenFrame.midX - size.width / 2, y: screenFrame.maxY - size.height, width: size.width, height: size.height)
        } else {
            hasNotch = false
            let height = menuBarHeight > 0 ? menuBarHeight : Self.standIn.height
            notch = CGRect(x: screenFrame.midX - Self.standIn.width / 2, y: screenFrame.maxY - height,
                           width: Self.standIn.width, height: height)
        }
    }

    /// The fixed window: top-anchored and centred, on whole points.
    var canvas: CGRect {
        CGRect(x: (screen.midX - Self.canvasSize.width / 2).rounded(.down), y: screen.maxY - Self.canvasSize.height,
               width: Self.canvasSize.width, height: Self.canvasSize.height)
    }

    /// Height of the top band the notch occupies; open content starts below it.
    var notchHeight: CGFloat { notch.height }

    func size(for phase: NotchPhase, contentHeight: CGFloat = 0) -> CGSize {
        switch phase {
        case .closed:
            // Without a notch there is nothing to blend into, so closed is invisible.
            hasNotch ? notch.size : CGSize(width: notch.width, height: 0)
        case .peek:
            CGSize(width: notch.width + Self.peekGrowth.width, height: notch.height + Self.peekGrowth.height)
        case .live:
            CGSize(width: notch.width + 2 * Self.wingWidth, height: notch.height)
        case .open:
            CGSize(width: Self.openWidth, height: min(notch.height + max(contentHeight, 0), Self.maxOpenHeight))
        }
    }

    /// The shape on screen: centred on the notch, hanging from the top edge.
    func shapeRect(for phase: NotchPhase, contentHeight: CGFloat = 0) -> CGRect {
        let size = size(for: phase, contentHeight: contentHeight)
        return CGRect(x: notch.midX - size.width / 2, y: screen.maxY - size.height, width: size.width, height: size.height)
    }

    /// Where Zap takes the pointer. Closed still answers on the notch itself, so it can be found.
    func interactiveRect(for phase: NotchPhase, contentHeight: CGFloat = 0) -> CGRect {
        let shape = phase == .closed ? notch : shapeRect(for: phase, contentHeight: contentHeight)
        return shape.insetBy(dx: -Self.hitSlop.width, dy: -Self.hitSlop.height)
    }
}
