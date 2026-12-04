import XCTest
@testable import Zap

final class VoiceTests: XCTestCase {
    static let suiteName = "zap.voice.tests.\(UUID())"

    func testKokoroReadsOnlyEnglishAndOnlyOnceLoaded() {
        let line = "Click the File menu."
        XCTAssertTrue(Speaker.usesKokoro(line, language: "en-US", chosen: true, ready: true))
        XCTAssertFalse(Speaker.usesKokoro(line, language: "en-US", chosen: false, ready: true))
        XCTAssertFalse(Speaker.usesKokoro(line, language: "en-US", chosen: true, ready: false))
        XCTAssertFalse(Speaker.usesKokoro(line, language: "hi-IN", chosen: true, ready: true))
        XCTAssertFalse(Speaker.usesKokoro("इस लाइन को देखो", language: "en-IN", chosen: true, ready: true))
    }

    func testVoiceChoiceIsSavedAndStartsAsAppleWithHeart() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: Self.suiteName))
        defer { defaults.removePersistentDomain(forName: Self.suiteName) }
        XCTAssertFalse(OverlayPreferences.useKokoro(defaults: defaults))
        XCTAssertEqual(OverlayPreferences.kokoroVoice(defaults: defaults), "af_heart")
        defaults.set("kokoro", forKey: OverlayPreferences.voiceKey)
        defaults.set("bm_george", forKey: OverlayPreferences.kokoroVoiceKey)
        XCTAssertTrue(OverlayPreferences.useKokoro(defaults: defaults))
        XCTAssertEqual(OverlayPreferences.kokoroVoice(defaults: defaults), "bm_george")
    }

    @MainActor
    func testVoiceListIsEnglishWithPlainLabels() {
        XCTAssertTrue(KokoroVoice.voices.contains("af_heart"))
        XCTAssertTrue(KokoroVoice.voices.allSatisfy { $0.hasPrefix("a") || $0.hasPrefix("b") })
        XCTAssertEqual(KokoroVoice.label("af_heart"), "Heart · American female")
        XCTAssertEqual(KokoroVoice.label("bm_george"), "George · British male")
    }
}
