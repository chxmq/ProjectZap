import XCTest
@testable import Zap

/// The 2.5 s screen check looks only at the target's window, so changes elsewhere don't count.
@MainActor
final class ScreenWatchTests: XCTestCase {
    func testTheWindowIsCutOutAsFractionsOfItsScreen() throws {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let r = try XCTUnwrap(GuidanceEngine.normalized(CGRect(x: 100, y: 80, width: 500, height: 400), in: screen))
        XCTAssertEqual(r, CGRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5))
        // Hanging off the left edge: only the visible part.
        let off = try XCTUnwrap(GuidanceEngine.normalized(CGRect(x: -200, y: 0, width: 600, height: 800), in: screen))
        XCTAssertEqual(off, CGRect(x: 0, y: 0, width: 0.4, height: 1))
        // On another screen (a second monitor to the right): fall back to the whole screenshot.
        XCTAssertNil(GuidanceEngine.normalized(CGRect(x: 1200, y: 0, width: 400, height: 400), in: screen))
    }
}

final class TestLogFolderTests: XCTestCase {
    func testTestsNeverWriteTheAppsOwnLog() {
        XCTAssertFalse(DebugLogger.logFileURL.path.contains("Library/Logs/Zap"), "a test run would wipe the app's trace")
    }
}
