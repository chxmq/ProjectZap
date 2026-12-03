import AppKit
import SwiftUI

/// The orb's path: a slight arc from the launch point to the target, eased out.
/// Points are y-down: AX global, or local to an overlay that spans every display.
struct OrbFlight: Equatable {
    var from: CGPoint
    var control: CGPoint
    var to: CGPoint
    var start: Date
    var duration: TimeInterval

    init(from: CGPoint, to: CGPoint, heading: CGPoint? = nil, start: Date = Date()) {
        self.from = from
        self.to = to
        self.start = start
        control = Self.control(from: from, to: to, heading: heading)
        duration = Self.duration(distance: hypot(to.x - from.x, to.y - from.y))
    }

    /// Share of the flight time gone by at `date`, 0…1.
    func fraction(at date: Date) -> CGFloat {
        CGFloat(min(max(date.timeIntervalSince(start) / duration, 0), 1))
    }

    /// Where the orb is after `fraction` of the flight time: cubic ease-out along a quadratic Bézier.
    func point(_ fraction: CGFloat) -> CGPoint {
        let t = Self.ease(fraction), u = 1 - t
        return CGPoint(x: u * u * from.x + 2 * u * t * control.x + t * t * to.x,
                       y: u * u * from.y + 2 * u * t * control.y + t * t * to.y)
    }

    /// Direction of travel after `fraction` of the flight time.
    func heading(_ fraction: CGFloat) -> CGPoint {
        let t = Self.ease(fraction)
        return CGPoint(x: (1 - t) * (control.x - from.x) + t * (to.x - control.x),
                       y: (1 - t) * (control.y - from.y) + t * (to.y - control.y))
    }

    private static func ease(_ fraction: CGFloat) -> CGFloat {
        1 - pow(1 - min(max(fraction, 0), 1), 3)
    }

    /// The Bézier control point. A fresh flight bows downward, which keeps a launch
    /// from the top edge on screen; a retarget leaves along the current heading, so
    /// the turn has no kink.
    static func control(from: CGPoint, to: CGPoint, heading: CGPoint? = nil) -> CGPoint {
        let dx = to.x - from.x, dy = to.y - from.y
        let length = hypot(dx, dy)
        guard length > 0 else { return from }
        if let heading {
            let h = hypot(heading.x, heading.y)
            if h > 0 { return CGPoint(x: from.x + heading.x / h * length * 0.4, y: from.y + heading.y / h * length * 0.4) }
        }
        // Of the two perpendiculars to the chord, the one pointing down (y grows down).
        var n = CGPoint(x: -dy / length, y: dx / length)
        if n.y < 0 || (n.y == 0 && n.x < 0) { n = CGPoint(x: -n.x, y: -n.y) }
        let bow = min(length * 0.2, 140)
        return CGPoint(x: (from.x + to.x) / 2 + n.x * bow, y: (from.y + to.y) / 2 + n.y * bow)
    }

    /// 0.45 s for a short hop, up to 0.6 s across a large display.
    static func duration(distance: CGFloat) -> TimeInterval {
        0.45 + 0.15 * Double(min(max((distance - 150) / 1250, 0), 1))
    }

    /// Launch point in AX global points: the centre of the hardware notch's bottom
    /// edge, on the screen with a non-zero top safe-area inset. With no notch, the top
    /// centre of the screen holding `target`. `screens` are Cocoa frames.
    static func launchPoint(toward target: CGPoint, screens: [(frame: CGRect, notch: CGFloat)],
                            primaryHeight: CGFloat) -> CGPoint {
        let ax = screens.map { (rect: ScreenCoordinates.axRect($0.frame, primaryHeight: primaryHeight), notch: $0.notch) }
        guard let home = ax.first(where: { $0.notch > 0 }) ?? ax.first(where: { $0.rect.contains(target) }) ?? ax.first
        else { return target }
        return CGPoint(x: home.rect.midX, y: home.rect.minY + home.notch)
    }
}

/// The one orb an overlay shows. Each new target launches it from the notch, or turns
/// it mid-air if the last flight has not landed; on landing it springs into a ring
/// around every target rect.
@MainActor
final class OrbModel: ObservableObject {
    @Published private(set) var flight: OrbFlight?
    /// Target rects, local to the overlay (top-left origin).
    @Published private(set) var rings: [CGRect] = []
    @Published private(set) var corner: CGFloat = 9
    @Published private(set) var caption = ""
    @Published private(set) var arrived = false
    /// Bumped to cross-fade in place of a flight (Reduce Motion).
    @Published private(set) var generation = 0

    /// Points at `axRects` (AX global points). The orb lands on the first one.
    /// `overlay` is the Cocoa frame of the window the orb is drawn in.
    func point(at axRects: [CGRect], corner: CGFloat, caption: String, overlay: CGRect) {
        guard let first = axRects.first else { return clear() }
        // The view's (0,0) is the window's top-left corner, in AX terms.
        let origin = ScreenCoordinates.axRect(overlay, primaryHeight: ScreenCoordinates.primaryHeight).origin
        let local = axRects.map { $0.offsetBy(dx: -origin.x, dy: -origin.y) }

        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            withAnimation(.easeInOut(duration: 0.3)) {
                generation += 1
                flight = nil
                arrived = true
                rings = local; self.corner = corner; self.caption = caption
            }
            return
        }

        let now = Date()
        let to = CGPoint(x: local[0].midX, y: local[0].midY)
        let next: OrbFlight
        if let old = flight, !arrived, now < old.start + old.duration {
            let f = old.fraction(at: now)
            next = OrbFlight(from: old.point(f), to: to, heading: old.heading(f), start: now)
        } else {
            let screens = NSScreen.screens.map { (frame: $0.frame, notch: $0.safeAreaInsets.top) }
            let launch = OrbFlight.launchPoint(toward: CGPoint(x: first.midX, y: first.midY), screens: screens,
                                               primaryHeight: ScreenCoordinates.primaryHeight)
            next = OrbFlight(from: CGPoint(x: launch.x - origin.x, y: launch.y - origin.y), to: to, start: now)
        }
        flight = next
        arrived = false
        rings = local; self.corner = corner; self.caption = caption
        DispatchQueue.main.asyncAfter(deadline: .now() + next.duration) { [weak self] in
            guard let self, self.flight == next else { return }
            withAnimation(.spring(response: 0.42, dampingFraction: 0.68)) { self.arrived = true }
        }
    }

    /// Hides the rings. The flight is kept, so a quick re-point turns the orb mid-air.
    func clear() { rings = [] }
}

/// Hosts the orb over a whole overlay window; y-down, origin at the window's top-left.
struct OrbOverlayView: View {
    @ObservedObject var model: OrbModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            TimelineView(.animation(paused: model.arrived || model.flight == nil)) { context in
                OrbScene(rings: model.rings, corner: model.corner, caption: model.caption, arrived: model.arrived,
                         flight: model.flight, fraction: model.flight?.fraction(at: context.date) ?? 1)
            }
            .id(model.generation)
            .transition(.opacity)
        }
        .ignoresSafeArea()
    }
}

/// One frame of the orb: `fraction` of the way along `flight`, or landed as rings.
struct OrbScene: View {
    var rings: [CGRect]
    var corner: CGFloat
    var caption: String
    var arrived: Bool
    var flight: OrbFlight?
    var fraction: CGFloat

    static let size: CGFloat = 24

    var body: some View {
        let head = flight?.point(fraction) ?? CGPoint(x: rings.first?.midX ?? 0, y: rings.first?.midY ?? 0)
        let orb = CGRect(x: head.x - Self.size / 2, y: head.y - Self.size / 2, width: Self.size, height: Self.size)
        ZStack(alignment: .topLeading) {
            Color.clear
            if let flight, !arrived, !rings.isEmpty {
                // Trail: where the orb just was, smaller and fainter.
                ForEach(1..<4) { k in
                    let p = flight.point(fraction - CGFloat(k) * 0.05)
                    let d = Self.size - CGFloat(k) * 4
                    Circle()
                        .stroke(ZapTheme.amber.opacity(0.42 - Double(k) * 0.12), lineWidth: 2)
                        .frame(width: d, height: d)
                        .offset(x: p.x - d / 2, y: p.y - d / 2)
                }
            }
            // In flight every ring rides on the orb (only the first shows); on landing each springs to its rect.
            ForEach(rings.indices, id: \.self) { i in
                let r = arrived ? rings[i] : orb
                let radius = arrived ? corner : Self.size / 2
                RoundedRectangle(cornerRadius: radius)
                    .fill(ZapTheme.mars.opacity(arrived ? 0.07 : 0))
                    .overlay(RoundedRectangle(cornerRadius: radius)
                        .strokeBorder(ZapTheme.marsGradient, lineWidth: arrived ? 2.5 : 3))
                    .shadow(color: ZapTheme.mars.opacity(0.85), radius: arrived ? 5 : 8)
                    .frame(width: r.width, height: r.height)
                    .opacity(arrived || i == 0 ? 1 : 0)
                    .offset(x: r.minX, y: r.minY)
            }
            if let first = rings.first, !caption.isEmpty {
                Text(caption)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(ZapTheme.ink)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(ZapCaptionBackground(radius: 10))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 320)
                    .offset(x: first.midX - 160, y: first.maxY + 8)
                    .opacity(arrived ? 1 : 0)
                    // The caption follows the ring in; it leaves at once.
                    .animation(arrived ? .easeOut(duration: 0.25).delay(0.2) : nil, value: arrived)
            }
        }
    }
}
