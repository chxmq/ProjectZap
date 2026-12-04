import XCTest
@testable import Zap

@MainActor
final class EngineProdTests: XCTestCase {
    /// A recovery relabel is kept in the step so a later re-find looks for the corrected label;
    /// nothing else about the step changes.
    func testRelabelledStepChangesOnlyTheLabel() throws {
        let step = Step(index: 3, instruction: "Click Empty Trash", findDescription: "the empty button",
                        targetLabel: "Empty Trash", elementDescription: "Empty button in the Trash window",
                        action: .click, key: "return", screenRegion: .dialog, targetType: .icon,
                        controlKind: "button", anchorText: "Trash", anchorPosition: "below",
                        autoAdvanceSeconds: 2, silent: true, advanceOnAnyClick: true,
                        accessibleName: "Empty", awaitURL: "example.com")
        let copy = GuidanceEngine.relabelled(step, label: "Empty")
        XCTAssertEqual(copy.targetLabel, "Empty")

        func fields(_ s: Step) throws -> NSDictionary {
            var d = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any])
            d["targetLabel"] = nil
            return d as NSDictionary
        }
        XCTAssertEqual(try fields(copy), try fields(step))
    }

    /// A re-planned run (e.g. a cookie banner step inserted) must not become the remembered plan.
    func testShouldRememberOnlyRunsThatWereNotReplanned() {
        XCTAssertTrue(GuidanceEngine.shouldRemember(runLog: []))
        XCTAssertTrue(GuidanceEngine.shouldRemember(runLog: ["1. Click File → clicked", "2. Click Save → clicked"]))
        XCTAssertFalse(GuidanceEngine.shouldRemember(runLog: ["1. Click File → clicked",
                                                              "↻ Zap re-planned from step 2: 1 new step"]))
    }

    /// screenCheck and settleAfterAction capture at 0.25 scale just to hash: the 16x16 hash of a
    /// downscaled frame must still match the full-size one, and a real change must still show.
    func testTinyHashSurvivesQuarterScaleCapture() throws {
        func screen(_ w: Int, _ h: Int, dialog: Bool) throws -> CGImage {
            let ctx = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            let s = CGFloat(w) / 1000
            ctx.setFillColor(gray: 0.95, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.setFillColor(gray: 0.3, alpha: 1); ctx.fill(CGRect(x: 0, y: 560 * s, width: 1000 * s, height: 40 * s))
            ctx.setFillColor(gray: 0.1, alpha: 1)
            for row in 0..<20 { ctx.fill(CGRect(x: 220 * s, y: CGFloat(40 + row * 25) * s, width: 700 * s, height: 6 * s)) }
            if dialog { ctx.setFillColor(gray: 0.6, alpha: 1); ctx.fill(CGRect(x: 300 * s, y: 150 * s, width: 400 * s, height: 300 * s)) }
            return try XCTUnwrap(ctx.makeImage())
        }
        let full = try XCTUnwrap(ScreenCapturer.tinyHash(screen(2000, 1200, dialog: false)))
        let quarter = try XCTUnwrap(ScreenCapturer.tinyHash(screen(500, 300, dialog: false)))
        let quarterDialog = try XCTUnwrap(ScreenCapturer.tinyHash(screen(500, 300, dialog: true)))
        XCTAssertTrue(ScreenCapturer.framesMatch(full, quarter))
        XCTAssertFalse(ScreenCapturer.framesMatch(quarter, quarterDialog))
    }

    /// Pixel checks while a box shows stop after the step's window or its 3 screen re-finds.
    func testScreenCheckStopsAfterWindowOrThreeRefinds() {
        XCTAssertEqual(GuideConfig.screenCheckWindow, 120)
        XCTAssertTrue(GuidanceEngine.shouldScreenCheck(elapsed: 0, refinds: 0))
        XCTAssertTrue(GuidanceEngine.shouldScreenCheck(elapsed: 119, refinds: 2))
        XCTAssertFalse(GuidanceEngine.shouldScreenCheck(elapsed: 120, refinds: 0))
        XCTAssertFalse(GuidanceEngine.shouldScreenCheck(elapsed: 3600, refinds: 0))
        XCTAssertFalse(GuidanceEngine.shouldScreenCheck(elapsed: 10, refinds: 3))
    }
}
