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
}
