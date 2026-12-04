import XCTest
@testable import Zap

/// Hard-coded multi-display layout (Cocoa frames, bottom-left origin) so the
/// expectations don't depend on the test Mac's real displays.
final class Fix28AxFrameTests: XCTestCase {
    let primaryHeight: CGFloat = 982
    let primary = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let right = CGRect(x: 1512, y: 0, width: 1920, height: 1080)    // bottom-aligned, taller than primary
    let above = CGRect(x: -204, y: 982, width: 1920, height: 1080)  // centred over primary

    func testAxRectForPrimaryRightAndAboveDisplays() {
        XCTAssertEqual(ScreenCoordinates.axRect(primary, primaryHeight: primaryHeight),
                       CGRect(x: 0, y: 0, width: 1512, height: 982))
        XCTAssertEqual(ScreenCoordinates.axRect(right, primaryHeight: primaryHeight),
                       CGRect(x: 1512, y: -98, width: 1920, height: 1080))
        XCTAssertEqual(ScreenCoordinates.axRect(above, primaryHeight: primaryHeight),
                       CGRect(x: -204, y: -1080, width: 1920, height: 1080))
    }

    func testBboxMapsIntoSecondaryDisplayCrop() throws {
        // The screen argument is ignored when a crop is given, but the API needs one.
        guard let anyScreen = NSScreen.screens.first else { throw XCTSkip("needs a display") }
        let vf = VisionFallback()
        let crop = ScreenCoordinates.axRect(right, primaryHeight: primaryHeight)

        XCTAssertEqual(vf.bboxToAXRect([0, 0, 1000, 1000], screen: anyScreen, crop: crop),
                       CGRect(x: 1512, y: -98, width: 1920, height: 1080))
        XCTAssertEqual(vf.bboxToAX([0, 0, 1000, 1000], screen: anyScreen, crop: crop), CGPoint(x: 2472, y: 442))

        XCTAssertEqual(vf.bboxToAXRect([250, 500, 750, 750], screen: anyScreen, crop: crop),
                       CGRect(x: 1992, y: 442, width: 960, height: 270))
        XCTAssertEqual(vf.bboxToAX([250, 500, 750, 750], screen: anyScreen, crop: crop), CGPoint(x: 2472, y: 577))

        XCTAssertNil(vf.bboxToAX([500, 500, 400, 600], screen: anyScreen, crop: crop))
    }
}
