import XCTest
@testable import Zap

/// L03: dialect swaps must replace whole words only, not substrings.
@MainActor
final class Fix24LabelVariantsTests: XCTestCase {
    func testTrashSwapsToBin() {
        XCTAssertTrue(CoordinateResolver.labelVariants("Empty Trash").contains("Empty Bin"))
    }

    func testWordContainingBinIsLeftAlone() {
        XCTAssertEqual(CoordinateResolver.labelVariants("Combine"), ["Combine"])
        XCTAssertEqual(CoordinateResolver.labelVariants("Robin"), ["Robin"])
    }

    func testDialogueDoesNotGrowAnotherUe() {
        let variants = CoordinateResolver.labelVariants("Dialogue")
        XCTAssertFalse(variants.contains { $0.contains("Dialogueue") }, "\(variants)")
        XCTAssertTrue(variants.contains("Dialog"), "\(variants)")
    }

    func testPreferencesSwapsToSettings() {
        XCTAssertTrue(CoordinateResolver.labelVariants("System Preferences").contains("System Settings"))
    }

    func testPluralStillSwaps() {
        XCTAssertTrue(CoordinateResolver.labelVariants("Show Colors…").contains("Show Colours…"))
    }
}
