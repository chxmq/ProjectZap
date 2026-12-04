import XCTest
@testable import Zap
import AppKit

/// F13: the Settings hotkeys are consuming event-tap hotkeys, so the focused app
/// no longer also reacts to the combo (e.g. Finder's ⇧⌘G "Go to Folder").
final class Fix13HotkeyTests: XCTestCase {
    private let tap = KeyEventTap.shared

    func testShiftCmdGBindingConvertsToTapFlags() {
        // Caps lock (1<<16) is not a significant modifier and must be masked off.
        let flags = NSEvent.ModifierFlags([.command, .shift, .capsLock]).rawValue
        let tapFlags = HotkeyManager.tapFlags(HotkeyBinding(keyCode: 5, flags: flags))
        XCTAssertEqual(tapFlags, [.maskCommand, .maskShift])
        XCTAssertEqual(HotkeyManager.tapFlags(HotkeyBinding(keyCode: 5, flags: NSEvent.ModifierFlags([.control, .option]).rawValue)),
                       [.maskControl, .maskAlternate])
    }

    func testRebindingLeavesOneHotkeyAndKeepsOtherNames() {
        let settings = AppSettings.shared
        let original = settings.binding(for: .nextStep)
        tap.register(keyCode: 45, name: "fix13-other") {}
        defer {
            settings.setBinding(original, for: .nextStep)
            tap.unregister(name: "fix13-other")
        }
        let name = HotkeyAction.nextStep.rawValue
        let cmdShift = NSEvent.ModifierFlags([.command, .shift]).rawValue

        settings.setBinding(HotkeyBinding(keyCode: 5, flags: cmdShift), for: .nextStep)
        HotkeyManager.shared.register(actions: [.nextStep: {}])
        settings.setBinding(HotkeyBinding(keyCode: 6, flags: cmdShift), for: .nextStep)
        drainMainQueue()   // the rebind lands via a main-queue sink

        let mine = tap.hotkeys.filter { $0.name == name }
        XCTAssertEqual(mine.count, 1)
        XCTAssertEqual(mine.first?.keyCode, 6)
        XCTAssertEqual(mine.first?.flags, [.maskCommand, .maskShift])
        XCTAssertFalse(tap.hotkeys.contains { $0.keyCode == 5 && $0.flags == [.maskCommand, .maskShift] })
        XCTAssertEqual(tap.hotkeys.filter { $0.name == "fix13-other" }.count, 1)
        // Registering again (e.g. a second launch path) must not stack duplicates.
        HotkeyManager.shared.register(actions: [.nextStep: {}])
        XCTAssertEqual(tap.hotkeys.filter { $0.name == name }.count, 1)
    }

    private func drainMainQueue() {
        let done = expectation(description: "main queue drained")
        DispatchQueue.main.async { done.fulfill() }
        wait(for: [done], timeout: 2)
    }
}
