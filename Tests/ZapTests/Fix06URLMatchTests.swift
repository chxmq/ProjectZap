import XCTest
@testable import Zap

@MainActor
final class Fix06URLMatchTests: XCTestCase {
    private var target: String { GuidanceEngine.normalizeURLMatch("https://www.leetcode.com/") }

    func testSearchQueryContainingDomainDoesNotMatch() {
        XCTAssertFalse(GuidanceEngine.urlMatches("https://www.google.com/search?q=leetcode.com", target: target))
    }

    func testLookalikeHostDoesNotMatch() {
        XCTAssertFalse(GuidanceEngine.urlMatches("https://notleetcode.com", target: target))
    }

    func testTargetHostMatches() {
        XCTAssertTrue(GuidanceEngine.urlMatches("https://leetcode.com/problems", target: target))
        XCTAssertTrue(GuidanceEngine.urlMatches("https://www.leetcode.com/", target: target))
        XCTAssertTrue(GuidanceEngine.urlMatches("https://sub.leetcode.com", target: target))
    }

    func testHostlessStringFallsBackToSubstring() {
        XCTAssertTrue(GuidanceEngine.urlMatches("leetcode.com/problems", target: target))
    }
}
