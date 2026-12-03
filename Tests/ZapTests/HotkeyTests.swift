import AppKit
import XCTest
@testable import Zap

final class HotkeyTests: XCTestCase {
    func testHotkeyDisplayNameRendersOrderedModifiers() {
        let binding = HotkeyBinding(keyCode: 41, flags: NSEvent.ModifierFlags([.command, .shift]).rawValue)
        XCTAssertEqual(AppSettings.displayName(for: binding), "⇧⌘;")
    }

    func testHotkeyDisplayNameForUnknownKey() {
        XCTAssertEqual(AppSettings.displayName(for: HotkeyBinding(keyCode: 999, flags: 0)), "Key 999")
    }

    func testEveryActionHasItsOwnDefaultAndOldBindingsCarryOver() {
        let defaults = HotkeyAction.allCases.map { "\($0.defaultBinding.keyCode)-\($0.defaultBinding.flags)" }
        XCTAssertEqual(Set(defaults).count, HotkeyAction.allCases.count)
        XCTAssertEqual(HotkeyAction(rawValue: "study"), .openZap)
        XCTAssertEqual(HotkeyAction(rawValue: "toggleHUD"), .toggleZap)
    }

    // MARK: Right ⌘ push-to-talk

    func testCleanHoldStartsAfterThresholdAndSubmitsOnRelease() {
        var hold = CommandHold()
        XCTAssertEqual(hold.press(at: 0, alone: true), .none)
        XCTAssertEqual(hold.tick(at: 0.2), .none)
        XCTAssertEqual(hold.tick(at: 0.4), .start)
        XCTAssertEqual(hold.tick(at: 0.8), .none)
        XCTAssertEqual(hold.release(), .submit)
    }

    func testShortcutNeverStartsTalking() {
        var hold = CommandHold()
        _ = hold.press(at: 0, alone: true)
        XCTAssertEqual(hold.otherInput(), .none)   // ⌘C
        XCTAssertEqual(hold.otherInput(), .none)   // ⌘C again, still holding
        XCTAssertEqual(hold.tick(at: 0.4), .none)
        XCTAssertEqual(hold.release(), .none)
    }

    func testKeyAfterTalkingStartedCancelsOnceAndReleaseSubmitsNothing() {
        var hold = CommandHold()
        _ = hold.press(at: 0, alone: true)
        XCTAssertEqual(hold.tick(at: 0.5), .start)
        XCTAssertEqual(hold.otherInput(), .cancel)  // slow ⌘C: the learner found the key late
        XCTAssertEqual(hold.otherInput(), .none)
        XCTAssertEqual(hold.release(), .none)
    }

    func testPressWithAnotherModifierHeldIsAShortcut() {
        var hold = CommandHold()
        XCTAssertEqual(hold.press(at: 0, alone: false), .none)  // ⇧ then right ⌘
        XCTAssertEqual(hold.tick(at: 1), .none)
        XCTAssertEqual(hold.release(), .none)
    }

    func testQuickTapAndStaleTimersDoNothing() {
        var hold = CommandHold()
        _ = hold.press(at: 0, alone: true)
        XCTAssertEqual(hold.release(), .none)
        XCTAssertEqual(hold.tick(at: 0.4), .none)          // timer of a hold already released
        _ = hold.press(at: 0.3, alone: true)
        XCTAssertEqual(hold.tick(at: 0.37), .none)         // first press's timer, second press too short
        XCTAssertEqual(hold.tick(at: 0.67), .start)
    }

    func testMissedReleaseCancelsTheStuckTalkAndStartsFresh() {
        var hold = CommandHold()
        _ = hold.press(at: 0, alone: true)
        XCTAssertEqual(hold.tick(at: 0.4), .start)
        XCTAssertEqual(hold.press(at: 5, alone: true), .cancel)
        XCTAssertEqual(hold.tick(at: 5.4), .start)
        XCTAssertEqual(hold.release(), .submit)
    }

    // MARK: Mic capture ending itself

    @MainActor
    func testTapCaptureStopsOnSilenceOrNothingHeard() {
        func next(_ heard: TimeInterval?, _ now: TimeInterval) -> MicHandler.Next {
            MicHandler.next(hold: false, startedAt: 0, lastWordsAt: heard, stoppedAt: nil, now: now)
        }
        XCTAssertEqual(next(nil, 7.9), .wait)
        XCTAssertEqual(next(nil, 8), .stop)
        XCTAssertEqual(next(3, 4.9), .wait)
        XCTAssertEqual(next(3, 5), .stop)
        XCTAssertEqual(next(29.5, 30), .stop)    // hard cap even mid-sentence
    }

    @MainActor
    func testHoldCaptureWaitsForReleaseUpToTheCap() {
        XCTAssertEqual(MicHandler.next(hold: true, startedAt: 0, lastWordsAt: 1, stoppedAt: nil, now: 20), .wait)
        XCTAssertEqual(MicHandler.next(hold: true, startedAt: 0, lastWordsAt: nil, stoppedAt: nil, now: 30), .stop)
    }

    @MainActor
    func testStoppedCaptureAlwaysFinishesEvenWithoutAFinalResult() {
        XCTAssertEqual(MicHandler.next(hold: true, startedAt: 0, lastWordsAt: 2, stoppedAt: 10, now: 10.5), .wait)
        XCTAssertEqual(MicHandler.next(hold: false, startedAt: 0, lastWordsAt: 2, stoppedAt: 10, now: 11), .finish)
    }
}
