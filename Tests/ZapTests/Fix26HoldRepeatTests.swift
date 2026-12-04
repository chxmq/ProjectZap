import XCTest
@testable import Zap

/// L05: once push-to-talk ⌃⌥⌘V is held, the V auto-repeats must never reach the
/// app, even after the user lifts the modifiers before the V.
final class Fix26HoldRepeatTests: XCTestCase {
    private let v: CGKeyCode = 9

    func testHeldKeyRepeatWithoutModifiersIsConsumed() {
        let r = KeyEventTap.route(keyCode: v, mods: 0, isRepeat: true,
                                  observerMatches: false, hotkeyMatches: false, heldKey: v)
        XCTAssertEqual(r, KeyEventTap.KeyRoute(runObservers: false, tryEscStop: false, runHotkey: false, consume: true))
    }

    func testVWithNoActiveHoldPassesThrough() {
        for isRepeat in [false, true] {
            let r = KeyEventTap.route(keyCode: v, mods: 0, isRepeat: isRepeat,
                                      observerMatches: false, hotkeyMatches: false, heldKey: nil)
            XCTAssertFalse(r.consume)
        }
    }

    func testOtherKeyRepeatWhileHoldingVPassesThrough() {
        let r = KeyEventTap.route(keyCode: 0, mods: 0, isRepeat: true,
                                  observerMatches: false, hotkeyMatches: false, heldKey: v)
        XCTAssertFalse(r.consume)
    }
}
