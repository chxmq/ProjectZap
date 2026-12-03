import XCTest
@testable import Zap

@MainActor
final class NotchTests: XCTestCase {
    func testTheNotchRestsOnWhatNeedsReadingThenProgressThenNothing() {
        let message = NotchStatus.message("I couldn't plan that.")
        let planning = NotchStatus.progress(label: "Planning", text: "Planning: “x”…")
        XCTAssertEqual(NotchController.resting(guideRunning: false, guideComplete: false, status: nil), .hidden)
        XCTAssertEqual(NotchController.resting(guideRunning: true, guideComplete: false, status: nil), .compact)
        XCTAssertEqual(NotchController.resting(guideRunning: false, guideComplete: true, status: nil), .expanded)
        XCTAssertEqual(NotchController.resting(guideRunning: false, guideComplete: false, status: planning), .compact)
        XCTAssertEqual(NotchController.resting(guideRunning: false, guideComplete: false, status: message), .expanded)
        XCTAssertEqual(NotchController.resting(guideRunning: true, guideComplete: false, status: .step), .expanded)
    }

    func testBannerLinesAreSortedForTheNotch() {
        func status(_ text: String, guide: Bool = false, step: String = "") -> NotchStatus? {
            NotchStatus(text, guideRunning: guide, currentInstruction: step)
        }
        XCTAssertEqual(status("Planning: “make a folder”…"), .progress(label: "Planning", text: "Planning: “make a folder”…"))
        XCTAssertEqual(status("Listening… keep holding the right ⌘ key and speak, then let go"),
                       .progress(label: "Listening", text: "Listening… keep holding the right ⌘ key and speak, then let go"))
        XCTAssertEqual(status("Got it, thinking…"), .progress(label: "Thinking", text: "Got it, thinking…"))
        // Push-to-talk's own wording: what VoiceCommandEngine sends today.
        XCTAssertEqual(status("Listening…"), .progress(label: "Listening", text: "Listening…"))
        XCTAssertEqual(status("Got it"), .progress(label: "Thinking", text: "Got it"))
        XCTAssertEqual(status("One question first: which folder?"), .message("One question first: which folder?"))
        XCTAssertEqual(status("I didn't catch that. Hold the right ⌘ key and try again."),
                       .message("I didn't catch that. Hold the right ⌘ key and try again."))
        // Mid-guide: the step Zap can't point at opens the panel; voice chatter leaves the wings alone.
        XCTAssertEqual(status("Type the folder name", guide: true, step: "Type the folder name"), .step)
        XCTAssertNil(status("Listening… hold and speak, release when done", guide: true, step: "Type the folder name"))
        XCTAssertNil(status("“wrong chat”", guide: true, step: "Type the folder name"))
    }
}
