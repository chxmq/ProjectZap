import XCTest
@testable import Zap

final class Fix28AxFrameTests: XCTestCase {

    func testAxFrameMatchesOldFormulaOnEveryScreen() {
        for screen in NSScreen.screens {
            let f = screen.frame
            let old = CGRect(x: f.minX, y: ScreenCoordinates.primaryHeight - f.maxY, width: f.width, height: f.height)
            XCTAssertEqual(ScreenCoordinates.axFrame(of: screen), old)
        }
    }

    func testBboxToAXIsCentreOfBboxToAXRect() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first, "needs a display")
        let vf = VisionFallback()
        let boxes: [[Double]] = [[0, 0, 1000, 1000], [100, 200, 300, 450], [999, 0, 1000, 1], [250, 600, 260, 640]]
        for crop in [nil, CGRect(x: 40, y: 80, width: 900, height: 500)] as [CGRect?] {
            for box in boxes {
                let r = vf.bboxToAXRect(box, screen: screen, crop: crop)
                let p = try XCTUnwrap(vf.bboxToAX(box, screen: screen, crop: crop))
                XCTAssertEqual(p, CGPoint(x: r.midX, y: r.midY))
                if crop == nil {
                    // Same point the old Cocoa-flip path produced.
                    let f = screen.frame
                    let cx = (box[0] + box[2]) / 2000, cy = (box[1] + box[3]) / 2000
                    XCTAssertEqual(p.x, f.minX + CGFloat(cx) * f.width, accuracy: 1e-9)
                    XCTAssertEqual(p.y, ScreenCoordinates.primaryHeight - (f.maxY - CGFloat(cy) * f.height), accuracy: 1e-9)
                }
            }
        }
        XCTAssertNil(vf.bboxToAX([500, 500, 400, 600], screen: screen))
    }
}
