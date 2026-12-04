import XCTest
@testable import Zap

final class Fix05ColorDetectorTests: XCTestCase {

    func testColourInsideAnotherWordIsNotAMatch() {
        for text in ["Bluetooth icon", "Starred messages", "Shared albums icon", "credit card"] {
            XCTAssertNil(ColorDetector.colorMentioned(in: text), text)
        }
    }

    func testWholeWordColourMatches() {
        XCTAssertEqual(ColorDetector.colorMentioned(in: "red record button"), "red")
        XCTAssertEqual(ColorDetector.colorMentioned(in: "green tick"), "green")
    }

    func testEarliestColourWinsEveryTime() {
        XCTAssertEqual(ColorDetector.colorMentioned(in: "the Blue and red badge"), "blue")
    }
}
