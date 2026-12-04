import XCTest
@testable import Zap

final class KeysProdTests: XCTestCase {
    private let cmdShift = CGEventFlags([.maskCommand, .maskShift]).rawValue

    // B1: Zap must not steal common shortcuts (⇧⌘G = Finder "Go to Folder").

    func testDefaultHotkeysAllUseControlOptionCommand() {
        for action in HotkeyAction.allCases {
            XCTAssertEqual(HotkeyManager.tapFlags(action.defaultBinding), KeyEventTap.cmdOptCtrl, action.rawValue)
        }
        XCTAssertEqual(HotkeyAction.allCases.map(\.defaultBinding.keyCode), [49, 41, 37, 5, 16])  // Space ; L G Y
    }

    func testStepObserverOnShiftCmdGPassesThroughEvenWhenAHotkeyMatches() {
        // A "Press ⇧⌘G" step must still open Finder's Go to Folder.
        let r = KeyEventTap.route(keyCode: 5, mods: cmdShift, isRepeat: false, observerMatches: true, hotkeyMatches: true)
        XCTAssertEqual(r, KeyEventTap.KeyRoute(runObservers: true, tryEscStop: false, runHotkey: false, consume: false))
    }

    func testControlOptionCommandNWithObserverIsConsumed() {
        let r = KeyEventTap.route(keyCode: 45, mods: KeyEventTap.cmdOptCtrl.rawValue, isRepeat: false,
                                  observerMatches: true, hotkeyMatches: true)
        XCTAssertEqual(r, KeyEventTap.KeyRoute(runObservers: true, tryEscStop: false, runHotkey: false, consume: true))
    }

    // B2: the recorder refuses combos that break typing, clash, or never fire.

    private let defaults = Dictionary(uniqueKeysWithValues: HotkeyAction.allCases.map { ($0, $0.defaultBinding) })
    private func combo(_ keyCode: UInt16, _ mods: NSEvent.ModifierFlags) -> HotkeyBinding {
        HotkeyBinding(keyCode: keyCode, flags: mods.rawValue)
    }

    func testShiftOrOptionOnlyComboNeedsCommandOrControl() {
        for mods: NSEvent.ModifierFlags in [[], .shift, .option, [.shift, .option]] {
            XCTAssertEqual(AppSettings.rejection(for: combo(0, mods), action: .openZap, existing: defaults), "Needs ⌘ or ⌃")
        }
        XCTAssertNil(AppSettings.rejection(for: combo(0, [.command, .shift]), action: .openZap, existing: defaults))
        XCTAssertNil(AppSettings.rejection(for: combo(0, [.control, .option]), action: .openZap, existing: defaults))
    }

    func testComboUsedByAnotherActionIsRejected() {
        let speak = HotkeyAction.speak.defaultBinding
        XCTAssertEqual(AppSettings.rejection(for: speak, action: .openZap, existing: defaults), "Used by Speak to Zap")
        // Caps lock is not part of the combo the tap matches.
        let withCaps = HotkeyBinding(keyCode: speak.keyCode, flags: speak.flags | NSEvent.ModifierFlags.capsLock.rawValue)
        XCTAssertEqual(AppSettings.rejection(for: withCaps, action: .openZap, existing: defaults), "Used by Speak to Zap")
        // Re-recording an action's own combo is fine.
        XCTAssertNil(AppSettings.rejection(for: speak, action: .speak, existing: defaults))
    }

    func testBuiltInHoldToTalkAndRedetectCombosAreReserved() {
        let ctrlOptCmd: NSEvent.ModifierFlags = [.control, .option, .command]
        XCTAssertEqual(AppSettings.rejection(for: combo(9, ctrlOptCmd), action: .openZap, existing: defaults), "Reserved by Zap")
        XCTAssertEqual(AppSettings.rejection(for: combo(45, ctrlOptCmd), action: .history, existing: defaults), "Reserved by Zap")
        // The tap matches modifiers exactly, so ⇧⌘V does not collide with ⌃⌥⌘V.
        XCTAssertNil(AppSettings.rejection(for: combo(9, [.command, .shift]), action: .openZap, existing: defaults))
    }

    // B3: Settings warns when a key does not look like the chosen provider's.

    func testKeyMissingProviderPrefixIsAMismatch() {
        XCTAssertTrue(LLMBackend.anthropic.keyMismatch("k-ant-api03-abc"))  // paste lost its first character
        XCTAssertTrue(LLMBackend.gemini.keyMismatch("sk-abc"))
        XCTAssertTrue(LLMBackend.groq.keyMismatch("sk-ant-abc"))
        XCTAssertTrue(LLMBackend.openAI.keyMismatch("gsk_abc"))
    }

    func testKeyWithProviderPrefixIsNotAMismatch() {
        XCTAssertFalse(LLMBackend.anthropic.keyMismatch("sk-ant-api03-abc"))
        XCTAssertFalse(LLMBackend.openAI.keyMismatch("sk-proj-abc"))
        XCTAssertFalse(LLMBackend.groq.keyMismatch("gsk_abc"))
        XCTAssertFalse(LLMBackend.gemini.keyMismatch("AIzaSyabc"))
        XCTAssertFalse(LLMBackend.gemini.keyMismatch("AQ.Ab8RNabc"))   // newer Google key format
        XCTAssertTrue(LLMBackend.gemini.keyMismatch("Q.Ab8RNabc"))
    }

    func testEmptyKeyAndPrefixlessProvidersNeverMismatch() {
        for backend in LLMBackend.allCases { XCTAssertFalse(backend.keyMismatch(""), backend.rawValue) }
        XCTAssertFalse(LLMBackend.ollama.keyMismatch("anything"))
        XCTAssertFalse(LLMBackend.customLocal.keyMismatch("anything"))
    }

    // B5: a corrupt stored hotkey number must fall back to the default, not trap at launch.

    func testStoredHotkeyOutOfRangeFallsBackToDefault() {
        let def = HotkeyAction.speak.defaultBinding
        XCTAssertEqual(AppSettings.decodeBinding(keyCode: -1, flags: 0, action: .speak), def)
        XCTAssertEqual(AppSettings.decodeBinding(keyCode: 70000, flags: 0, action: .speak), def)
        XCTAssertEqual(AppSettings.decodeBinding(keyCode: 5, flags: -1, action: .speak), def)
        XCTAssertEqual(AppSettings.decodeBinding(keyCode: 5, flags: 256, action: .speak),
                       HotkeyBinding(keyCode: 5, flags: 256))
    }
}
