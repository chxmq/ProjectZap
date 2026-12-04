import XCTest
@testable import Zap

final class Fix27TaskTitleTests: XCTestCase {
    func testVerbsWhosePastIsUnchangedStayUnchanged() {
        XCTAssertEqual(TaskTitle.make(planTitle: nil, request: "reset my password"), "Reset your password")
        // set and quit are also action verbs; the irregular form must win.
        XCTAssertEqual(TaskTitle.tidy("how do I set up my printer?"), "Set up your printer")
        XCTAssertEqual(TaskTitle.tidy("please quit Safari"), "Quit Safari")
    }
}
