import XCTest
@testable import Zap

final class Fix11DetectionParseTests: XCTestCase {
    private let longLabel = #"camera icon (located to the right of "Add a caption")"#

    func testABoxUnderATrimmedKeyIsStillFound() {
        let reply = """
        ```json
        {"Camera icon": [{"bbox": [100, 200, 140, 240], "confidence": 0.8}], "container": [50, 180, 600, 260], "hint": "right of the caption"}
        ```
        """
        let r = GuideClient.parseDetection(reply, targetLabel: longLabel)
        XCTAssertTrue(r.found)
        XCTAssertEqual(r.bbox, [100, 200, 140, 240])
        XCTAssertEqual(r.confidence, 0.8)
        XCTAssertEqual(r.container, [50, 180, 600, 260])
    }

    func testTheExactKeyWinsOverOtherLists() {
        let reply = #"{"A other": [{"bbox": [1, 1, 2, 2]}], "Share": [{"bbox": [100, 200, 140, 240]}], "Z other": [{"bbox": [3, 3, 4, 4]}]}"#
        XCTAssertEqual(GuideClient.parseDetection(reply, targetLabel: "Share").bbox, [100, 200, 140, 240])
        // An exact key with an empty list means "not visible": no fallback to another list.
        XCTAssertFalse(GuideClient.parseDetection(#"{"Gear": [], "Other": [{"bbox": [1, 1, 2, 2]}]}"#, targetLabel: "Gear").found)
    }

    func testContainerAndHintAreNeverTakenAsTheTarget() {
        let reply = #"{"container": [[50, 180, 600, 260]], "hint": "top bar", "confidence": 0.9}"#
        let r = GuideClient.parseDetection(reply, targetLabel: longLabel)
        XCTAssertFalse(r.found)
        XCTAssertNil(r.bbox)
        XCTAssertEqual(r.hint, "top bar")
    }

    func testAQuotedLabelBecomesAValidJSONExampleKey() throws {
        let prompt = GuidePrompts.detection(targetLabel: longLabel + #" \ end"#, stepInstruction: "s", ocrContext: "")
        XCTAssertTrue(prompt.contains(#"{"camera icon (located to the right of \"Add a caption\") \\ end": []}"#))
        // The escaped key round-trips to the exact label, so the parser's exact lookup still matches.
        let reply = #"{"camera icon (located to the right of \"Add a caption\")": [{"bbox": [10, 10, 20, 20]}]}"#
        XCTAssertEqual(GuideClient.parseDetection(reply, targetLabel: longLabel).label, longLabel)
    }
}
