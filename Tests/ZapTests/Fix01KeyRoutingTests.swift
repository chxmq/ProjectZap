import XCTest
@testable import Zap

/// F01: the current step's own key listener must win over the bare-Esc stop and
/// a same-combo consuming hotkey.
final class Fix01KeyRoutingTests: XCTestCase {
    private let esc: CGKeyCode = 53
    private let n: CGKeyCode = 45
    private let cmdOptCtrl = KeyEventTap.cmdOptCtrl.rawValue

    func testEscWithEscObserverRunsObserverDoesNotStopAndPassesThrough() {
        let r = KeyEventTap.route(keyCode: esc, mods: 0, isRepeat: false, observerMatches: true, hotkeyMatches: false)
        XCTAssertEqual(r, KeyEventTap.KeyRoute(runObservers: true, tryEscStop: false, runHotkey: false, consume: false))
    }

    func testEscWithoutObserverTriesStop() {
        // The stop handler decides consumption: it consumes only when a guide was running.
        let r = KeyEventTap.route(keyCode: esc, mods: 0, isRepeat: false, observerMatches: false, hotkeyMatches: false)
        XCTAssertEqual(r, KeyEventTap.KeyRoute(runObservers: false, tryEscStop: true, runHotkey: false, consume: false))
    }

    func testModifiedEscNeverTriesStop() {
        let r = KeyEventTap.route(keyCode: esc, mods: CGEventFlags.maskCommand.rawValue, isRepeat: false,
                                  observerMatches: false, hotkeyMatches: false)
        XCTAssertFalse(r.tryEscStop)
    }

    func testRedetectComboWithObserverRunsObserverNotHotkeyAndConsumes() {
        let r = KeyEventTap.route(keyCode: n, mods: cmdOptCtrl, isRepeat: false, observerMatches: true, hotkeyMatches: true)
        XCTAssertEqual(r, KeyEventTap.KeyRoute(runObservers: true, tryEscStop: false, runHotkey: false, consume: true))
    }

    func testRedetectComboWithoutObserverRunsHotkeyAndConsumes() {
        let r = KeyEventTap.route(keyCode: n, mods: cmdOptCtrl, isRepeat: false, observerMatches: false, hotkeyMatches: true)
        XCTAssertEqual(r, KeyEventTap.KeyRoute(runObservers: false, tryEscStop: false, runHotkey: true, consume: true))
    }

    func testAutoRepeatDoesNotRerunObserversOrHotkeyOrStopTheStep() {
        let escRepeat = KeyEventTap.route(keyCode: esc, mods: 0, isRepeat: true, observerMatches: true, hotkeyMatches: false)
        XCTAssertEqual(escRepeat, KeyEventTap.KeyRoute(runObservers: false, tryEscStop: false, runHotkey: false, consume: false))

        let nRepeat = KeyEventTap.route(keyCode: n, mods: cmdOptCtrl, isRepeat: true, observerMatches: true, hotkeyMatches: true)
        XCTAssertEqual(nRepeat, KeyEventTap.KeyRoute(runObservers: false, tryEscStop: false, runHotkey: false, consume: true))

        let hotkeyRepeat = KeyEventTap.route(keyCode: n, mods: cmdOptCtrl, isRepeat: true, observerMatches: false, hotkeyMatches: true)
        XCTAssertEqual(hotkeyRepeat, KeyEventTap.KeyRoute(runObservers: false, tryEscStop: false, runHotkey: false, consume: true))
    }

    func testObserverOnlyComboRunsAndPassesThrough() {
        // e.g. a "press ⌘Space" step: Spotlight must still open.
        let r = KeyEventTap.route(keyCode: 49, mods: CGEventFlags.maskCommand.rawValue, isRepeat: false,
                                  observerMatches: true, hotkeyMatches: false)
        XCTAssertEqual(r, KeyEventTap.KeyRoute(runObservers: true, tryEscStop: false, runHotkey: false, consume: false))
    }
}
