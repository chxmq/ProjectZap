import XCTest
@testable import Zap

final class Fix09OnDeviceTests: XCTestCase {
    func testOnlyLoopbackAddressesCountAsThisMac() {
        XCTAssertTrue(ModelRoute.isOnThisMac("http://localhost:11434"))
        XCTAssertTrue(ModelRoute.isOnThisMac("http://127.0.0.1:8080/v1"))
        XCTAssertTrue(ModelRoute.isOnThisMac("http://[::1]:1234"))
        XCTAssertFalse(ModelRoute.isOnThisMac("https://openrouter.ai/api/v1"))
        XCTAssertFalse(ModelRoute.isOnThisMac("http://192.168.1.20:11434"))
        XCTAssertFalse(ModelRoute.isOnThisMac("not a url"))
    }

    func testRouteOnDeviceFollowsTheAddressNotTheProvider() {
        func route(_ p: LLMBackend, ollama: String = "http://localhost:11434", custom: String = "http://127.0.0.1:8080/v1") -> ModelRoute {
            ModelRoute(provider: p, chosenModel: "", apiKey: "", ollamaBaseURL: ollama, customBaseURL: custom)
        }
        XCTAssertFalse(route(.anthropic).onDevice)
        XCTAssertTrue(route(.ollama).onDevice)
        XCTAssertTrue(route(.customLocal).onDevice)
        XCTAssertFalse(route(.customLocal, custom: "https://openrouter.ai/api/v1").onDevice)
        XCTAssertFalse(route(.ollama, ollama: "http://192.168.1.20:11434").onDevice)
    }

    func testPasswordManagerBlockFollowsOnDevice() {
        XCTAssertTrue(GuideConfig.blocksCloud(bundleID: "com.1password.1password", onDevice: false))
        XCTAssertFalse(GuideConfig.blocksCloud(bundleID: "com.1password.1password", onDevice: true))
    }
}
