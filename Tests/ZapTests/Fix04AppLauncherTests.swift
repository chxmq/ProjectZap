import XCTest
@testable import Zap

final class Fix04AppLauncherTests: XCTestCase {

    func testMatchesTrashOrBinAsWholeWord() {
        for text in ["Click the Bin in the Dock", "Open the Trash", "empty the bin."] {
            XCTAssertTrue(AppLauncher.mentionsTrash(text), text)
        }
    }

    func testIgnoresBinInsideWordsOrPaths() {
        for text in ["Open the Robin folder", "Cabinet", "combine the files", "/usr/local/bin"] {
            XCTAssertFalse(AppLauncher.mentionsTrash(text), text)
        }
    }
}
