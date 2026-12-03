import XCTest
@testable import Zap

/// The orb's geometry. Screens are Cocoa frames; points are AX (y down).
final class OverlayTests: XCTestCase {
    /// A 14-inch MacBook Pro: 32 pt notch.
    private let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982)

    func testOrbLaunchesFromTheNotchBottomEdge() {
        XCTAssertEqual(OrbFlight.launchPoint(toward: CGPoint(x: 100, y: 700), screens: [(laptop, 32)], primaryHeight: 982),
                       CGPoint(x: 756, y: 32))
    }

    func testOrbLaunchesFromTheNotchWhenTheTargetIsOnAnotherDisplay() {
        // External display is primary; the laptop sits to its left and lower.
        let external = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let laptop = CGRect(x: -1512, y: -300, width: 1512, height: 982)
        let start = OrbFlight.launchPoint(toward: CGPoint(x: 1280, y: 700), screens: [(external, 0), (laptop, 32)],
                                          primaryHeight: 1440)
        // Laptop top in AX: 1440 - (-300 + 982) = 758, plus the notch.
        XCTAssertEqual(start, CGPoint(x: -756, y: 790))
    }

    func testWithoutANotchTheOrbStartsAtTheTopCentreOfTheTargetsScreen() {
        let primary = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let above = CGRect(x: 200, y: 1080, width: 2560, height: 1440)
        let screens: [(frame: CGRect, notch: CGFloat)] = [(primary, 0), (above, 0)]
        XCTAssertEqual(OrbFlight.launchPoint(toward: CGPoint(x: 900, y: 500), screens: screens, primaryHeight: 1080),
                       CGPoint(x: 960, y: 0))
        // The upper display spans AX y -1440…0.
        XCTAssertEqual(OrbFlight.launchPoint(toward: CGPoint(x: 1000, y: -700), screens: screens, primaryHeight: 1080),
                       CGPoint(x: 1480, y: -1440))
    }

    func testAXRectFlipsAgainstThePrimaryDisplay() {
        // A taller display to the left of the laptop: its top is 198 pt above the laptop's.
        let left = CGRect(x: -1920, y: 100, width: 1920, height: 1080)
        XCTAssertEqual(ScreenCoordinates.axRect(left, primaryHeight: 982), CGRect(x: -1920, y: -198, width: 1920, height: 1080))
        // The overlay spans both, so its top-left (local 0,0) is AX (-1920, -198).
        let overlay = ScreenCoordinates.axRect(left.union(laptop), primaryHeight: 982)
        XCTAssertEqual(overlay.origin, CGPoint(x: -1920, y: -198))
    }

    func testArcBowsSlightlyDownward() {
        let from = CGPoint(x: 756, y: 32), to = CGPoint(x: 200, y: 600)
        let c = OrbFlight.control(from: from, to: to)
        let mid = CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
        XCTAssertGreaterThan(c.y, mid.y)
        // Off the chord's midpoint at a right angle, by at most 140 pt.
        XCTAssertEqual((c.x - mid.x) * (to.x - from.x) + (c.y - mid.y) * (to.y - from.y), 0, accuracy: 0.01)
        XCTAssertGreaterThan(hypot(c.x - mid.x, c.y - mid.y), 20)
        XCTAssertLessThanOrEqual(hypot(c.x - mid.x, c.y - mid.y), 140.001)
        // A sideways hop along the top still bows down, never up off the screen.
        XCTAssertGreaterThan(OrbFlight.control(from: CGPoint(x: 500, y: 32), to: CGPoint(x: 100, y: 32)).y, 32)
        XCTAssertEqual(OrbFlight.control(from: from, to: from), from)
    }

    func testDurationGrowsWithDistanceWithinBounds() {
        XCTAssertEqual(OrbFlight.duration(distance: 40), 0.45, accuracy: 1e-9)
        XCTAssertEqual(OrbFlight.duration(distance: 4000), 0.6, accuracy: 1e-9)
        XCTAssertLessThan(OrbFlight.duration(distance: 400), OrbFlight.duration(distance: 900))
    }

    func testFlightEndsOnTargetAndRetargetsFromWhereTheOrbIs() {
        let start = Date()
        let flight = OrbFlight(from: CGPoint(x: 756, y: 32), to: CGPoint(x: 200, y: 600), start: start)
        XCTAssertEqual(flight.point(0), flight.from)
        XCTAssertEqual(flight.point(1), flight.to)
        XCTAssertEqual(flight.fraction(at: start + flight.duration * 2), 1)

        let f = flight.fraction(at: start + flight.duration / 2)
        let here = flight.point(f)
        let turned = OrbFlight(from: here, to: CGPoint(x: 1400, y: 500), heading: flight.heading(f), start: start)
        XCTAssertEqual(turned.point(0), here)
        // It leaves along its current heading: no kink at the turn.
        let was = flight.heading(f), now = turned.heading(0)
        XCTAssertEqual(atan2(now.y, now.x), atan2(was.y, was.x), accuracy: 1e-9)
    }
}
