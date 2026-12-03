import XCTest
@testable import Zap

@MainActor
final class NotchTests: XCTestCase {
    func testTheNotchRestsOnTheDoneCardTheGuidesProgressOrNothing() {
        XCTAssertEqual(NotchController.resting(guideRunning: false, guideComplete: false), .hidden)
        XCTAssertEqual(NotchController.resting(guideRunning: true, guideComplete: false), .compact)
        XCTAssertEqual(NotchController.resting(guideRunning: false, guideComplete: true), .expanded)
    }
}
