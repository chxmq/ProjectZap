import XCTest
@testable import Zap

/// F12: modifier words are matched as whole words, so "Options", "Control Centre",
/// "shifted" or "alternatively" never turn a plain key step into a combo.
@MainActor
final class Fix12KeyComboTests: XCTestCase {
    private func combo(_ instruction: String, key: String? = nil) -> (keyCode: CGKeyCode, flags: CGEventFlags)? {
        let step = Step(index: 0, instruction: instruction, findDescription: "", targetLabel: "",
                        elementDescription: "", action: .key, key: key, screenRegion: .dialog)
        return GuidanceEngine.keyComboForStep(step)
    }

    private func assertCombo(_ instruction: String, key: String? = nil, code: CGKeyCode, flags: CGEventFlags,
                             file: StaticString = #filePath, line: UInt = #line) {
        guard let c = combo(instruction, key: key) else {
            return XCTFail("no combo for '\(instruction)'", file: file, line: line)
        }
        XCTAssertEqual(c.keyCode, code, file: file, line: line)
        XCTAssertEqual(c.flags, flags, file: file, line: line)
    }

    func testTabNearOptionsWordHasNoModifier() {
        assertCombo("Press Tab to reach the Options field", key: "tab", code: 48, flags: [])
    }

    func testCommandS() {
        assertCombo("Press Command+S", code: 1, flags: .maskCommand)
    }

    func testShiftCommand3() {
        assertCombo("Press Shift+Command+3", code: 20, flags: [.maskCommand, .maskShift])
    }

    func testOptionCommandEsc() {
        assertCombo("Press Option+Command+Esc", code: 53, flags: [.maskCommand, .maskAlternate])
    }

    func testControlCentreIsNotControl() {
        assertCombo("Open Control Centre, then press Return", key: "return", code: 36, flags: [])
    }

    func testControlSpace() {
        assertCombo("Press Control+Space", code: 49, flags: .maskControl)
    }
}
