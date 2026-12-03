import AppKit
import XCTest
@testable import Zap

final class ContextBundleTests: XCTestCase {
    func testPlainTextContainsSummary() {
        let bundle = ContextBundle(
            summary: "sum",
            voiceTranscript: "voice",
            onScreenText: "screen",
            appName: "App",
            windowTitle: "Title",
            screenshots: [],
            llmError: nil
        )
        XCTAssertTrue(bundle.plainText.contains("sum"))
        XCTAssertTrue(bundle.plainText.contains("voice"))
        XCTAssertTrue(bundle.plainText.contains("App"))
    }

    func testPlainTextSurfacesLLMError() {
        let bundle = ContextBundle(
            summary: "fallback",
            voiceTranscript: "",
            onScreenText: "",
            appName: nil,
            windowTitle: nil,
            screenshots: [],
            llmError: "401 invalid api key"
        )
        XCTAssertTrue(bundle.plainText.contains("Zap LLM call failed"))
        XCTAssertTrue(bundle.plainText.contains("401 invalid api key"))
    }
}
