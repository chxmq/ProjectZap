import XCTest
import ApplicationServices
@testable import Zap

final class TargetingProdTests: XCTestCase {

    /// An element of an app that does not exist: every AX read fails and leaves the value nil.
    private let deadApp = AXUIElementCreateApplication(pid_t(Int32.max))

    // I2: a failed AX read must fall back (nil element, .zero frame), never force-cast nil.
    func testFailedElementReadReturnsNil() {
        XCTAssertNil(AXTreeReader.copyElementAttribute(deadApp, kAXParentAttribute))
        XCTAssertNil(AXTreeReader.copyElementAttribute(deadApp, kAXFocusedWindowAttribute))
    }

    func testFailedFrameReadReturnsZero() {
        XCTAssertEqual(AXTreeReader.shared.copyFrame(deadApp), .zero)
    }

    /// A read that returns another CF type (a role string) is not treated as an element.
    func testWrongTypeIsNotAnElement() {
        XCTAssertNil(AXTreeReader.copyElementAttribute(AXUIElementCreateSystemWide(), kAXRoleAttribute))
    }

    // I3: a spoken query with unusual characters builds a search URL that carries it intact.
    func testSearchURLCarriesUnusualQueriesIntact() {
        for query in ["best laptops 2024", "100% cotton", "pizza 🍕 near me", "tom & jerry", "c++ tutorial", "a=b #1"] {
            for engine in ["google", "youtube"] {
                guard case .webSearch(let q, _, let url)? = IntentShortcuts.match("\(engine) \(query)") else {
                    XCTFail("expected webSearch for \(engine) \(query)"); continue
                }
                XCTAssertEqual(q, query)
                let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
                XCTAssertEqual(items?.count, 1, query)          // `&` must not split the query
                XCTAssertEqual(items?.first?.value, query, query)
                XCTAssertFalse(url.absoluteString.contains("+"), query) // engines read `+` as a space
            }
        }
    }
}
