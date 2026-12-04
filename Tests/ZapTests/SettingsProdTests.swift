import XCTest
@testable import Zap

final class SettingsProdTests: XCTestCase {
    func testVersionLineShowsVersionAndBuild() {
        let info: [String: Any] = ["CFBundleShortVersionString": "1.0.0", "CFBundleVersion": "1"]
        XCTAssertEqual(SettingsView.versionLine(info), "Version 1.0.0 (build 1)")
    }

    func testVersionLineFallsBackWhenMissing() {
        XCTAssertEqual(SettingsView.versionLine(nil), "development build")
        XCTAssertEqual(SettingsView.versionLine([:]), "development build")
        XCTAssertEqual(SettingsView.versionLine(["CFBundleVersion": "1"]), "development build")
    }

    func testVersionLineWithoutBuildShowsVersionOnly() {
        XCTAssertEqual(SettingsView.versionLine(["CFBundleShortVersionString": "1.2"]), "Version 1.2")
    }
}
