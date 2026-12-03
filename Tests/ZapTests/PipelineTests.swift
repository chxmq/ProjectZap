import XCTest
@testable import Zap

final class PipelineTests: XCTestCase {
    func testPipelineConstructs() async throws {
        _ = await MainActor.run { ContextPipeline() }
        XCTAssertTrue(true)
    }

    // MARK: - ScreenRecorder sample math

    func testScreenRecorderSamplesFramesAcrossBuffer() {
        XCTAssertEqual(ScreenRecorder.sampleIndexes(total: 10, count: 3), [0, 5, 9])
    }

    func testScreenRecorderSamplesAllFramesWhenBufferIsSmall() {
        XCTAssertEqual(ScreenRecorder.sampleIndexes(total: 2, count: 3), [0, 1])
    }

    func testScreenRecorderHandlesEmptySamplingInputs() {
        XCTAssertEqual(ScreenRecorder.sampleIndexes(total: 0, count: 3), [])
        XCTAssertEqual(ScreenRecorder.sampleIndexes(total: 3, count: 0), [])
    }

    // MARK: - Hotkey display labels

    func testHotkeyDisplayNameRendersOrderedModifiers() {
        let binding = HotkeyBinding(
            keyCode: 41, // ;
            flags: NSEvent.ModifierFlags([.command, .shift]).rawValue
        )
        XCTAssertEqual(AppSettings.displayName(for: binding), "⇧⌘;")
    }

    func testHotkeyDisplayNameForUnknownKey() {
        let binding = HotkeyBinding(keyCode: 999, flags: 0)
        XCTAssertEqual(AppSettings.displayName(for: binding), "Key 999")
    }

    // MARK: - CaptureQuality migration mapping

    func testCaptureQualityMaxImageDimensions() {
        XCTAssertEqual(CaptureQuality.standard.maxImageDimension, 1280)
        XCTAssertEqual(CaptureQuality.high.maxImageDimension, 1920)
        XCTAssertEqual(CaptureQuality.ultra.maxImageDimension, 2560)
    }

    // MARK: - CaptureRegion equality / decoding round-trip

    func testCaptureRegionCustomRectExposed() {
        let rect = CGRect(x: 100, y: 200, width: 800, height: 600)
        let region = CaptureRegion.custom(rect, displayID: 1)
        XCTAssertEqual(region.customRect, rect)
        XCTAssertEqual(region.modeID, "custom")
    }

    func testCaptureRegionFullScreenHasNoCustomRect() {
        XCTAssertNil(CaptureRegion.fullScreen.customRect)
        XCTAssertNil(CaptureRegion.activeWindow.customRect)
    }
}
