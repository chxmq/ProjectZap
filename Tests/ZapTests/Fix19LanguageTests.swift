import XCTest
@testable import Zap

/// F19: the Settings language picker writes `LanguagePreference.defaultsKey` (via @AppStorage,
/// which stores the raw value); everything that reads `LanguagePreference.current` must see it.
final class Fix19LanguageTests: XCTestCase {
    private var saved: Any?

    override func setUp() {
        saved = UserDefaults.standard.object(forKey: LanguagePreference.defaultsKey)
    }

    override func tearDown() {
        UserDefaults.standard.set(saved, forKey: LanguagePreference.defaultsKey)
    }

    func testPickedLanguageRoundTripsThroughCurrent() {
        for language in [LanguagePreference.hindi, .punjabi, .english] {
            UserDefaults.standard.set(language.rawValue, forKey: LanguagePreference.defaultsKey)
            XCTAssertEqual(LanguagePreference.current, language)
        }
    }

    func testUnknownOrMissingValueReadsAsEnglish() {
        UserDefaults.standard.set("fr-FR", forKey: LanguagePreference.defaultsKey)
        XCTAssertEqual(LanguagePreference.current, .english)
        UserDefaults.standard.removeObject(forKey: LanguagePreference.defaultsKey)
        XCTAssertEqual(LanguagePreference.current, .english)
    }
}
