import XCTest
@testable import Zap

/// F03: shortcuts must not hijack real tasks into web searches or websites.
final class Fix03IntentShortcutsTests: XCTestCase {

    func testRealTasksFallThroughToPlanner() {
        for task in ["find my file in Finder",
                     "search for my notes",
                     "send an email to raj@gmail.com",
                     "move Zap.app to Applications",
                     "rename logo.ai to icon.ai"] {
            XCTAssertNil(IntentShortcuts.match(task), task)
        }
    }

    func testOpenRequestsStillOpenWebsites() {
        let cases = ["open amazon.in": "https://amazon.in",
                     "go to www.wikipedia.org": "https://www.wikipedia.org",
                     "please open https://example.com/x": "https://example.com/x"]
        for (task, expected) in cases {
            guard case .openURL(let url, _)? = IntentShortcuts.match(task) else {
                return XCTFail("expected openURL for \(task)")
            }
            XCTAssertEqual(url.absoluteString, expected, task)
        }
    }

    func testSearchesNamingAnEngineStillSearch() {
        let cases = ["search for cats on youtube": ("cats", "youtube"),
                     "google best laptops": ("best laptops", "google"),
                     "search the web for weather": ("weather", "google")]
        for (task, expected) in cases {
            guard case .webSearch(let query, let engine, _)? = IntentShortcuts.match(task) else {
                return XCTFail("expected webSearch for \(task)")
            }
            XCTAssertEqual(query, expected.0, task)
            XCTAssertEqual(engine, expected.1, task)
        }
    }
}
