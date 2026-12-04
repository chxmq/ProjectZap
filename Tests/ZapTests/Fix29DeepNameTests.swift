import ApplicationServices
import XCTest
@testable import Zap

/// The WhatsApp case: step "Click Sai's chat in the chat list" (name "Sai", region sidebar)
/// pointed at the "Start video call with Sai RVCE" button, the smallest element naming Sai.
final class Fix29DeepNameTests: XCTestCase {
    private func el(_ role: String, _ title: String, desc: String = "", _ frame: CGRect) -> AXElementInfo {
        AXElementInfo(role: role, title: title, description: desc, helpText: "", value: "", frame: frame,
                      center: CGPoint(x: frame.midX, y: frame.midY), axElement: AXUIElementCreateSystemWide())
    }

    func testANameAfterAnActionWordIsNotThatThing() {
        XCTAssertTrue(AXTreeReader.nameFollowsAction(["sai"], in: "Start video call with Sai RVCE"))
        XCTAssertTrue(AXTreeReader.nameFollowsAction(["sai"], in: "Voice call Sai"))
        XCTAssertTrue(AXTreeReader.nameFollowsAction(["sai"], in: "Delete chat with Sai"))
        XCTAssertFalse(AXTreeReader.nameFollowsAction(["sai"], in: "Sai RVCE"))
        XCTAssertFalse(AXTreeReader.nameFollowsAction(["sai"], in: "Chat with Sai"))
        XCTAssertFalse(AXTreeReader.nameFollowsAction(["video", "call"], in: "Start video call with Sai RVCE"),
                       "a step that wants the call button still finds it")
    }

    func testTheChatListRowWinsOverTheCallButtonAndTheHeaderTitle() {
        let callButton = el("AXButton", "", desc: "Start video call with Sai RVCE", CGRect(x: 1368, y: 47, width: 28, height: 28))
        let headerTitle = el("AXButton", "Sai RVCE", CGRect(x: 135, y: 50, width: 60, height: 20))
        let chatRow = el("AXCell", "Sai RVCE", CGRect(x: 0, y: 290, width: 300, height: 70))
        let sidebar = CGRect(x: 0, y: 90, width: 450, height: 850)
        let best = AXTreeReader.pickDeepMatch([callButton, headerTitle, chatRow], words: ["sai"], preferRect: sidebar)
        XCTAssertEqual(best?.frame, chatRow.frame)
        // Without a region the call button is still never chosen.
        let anywhere = AXTreeReader.pickDeepMatch([callButton, headerTitle, chatRow], words: ["sai"], preferRect: nil)
        XCTAssertEqual(anywhere?.frame, headerTitle.frame)
        XCTAssertNil(AXTreeReader.pickDeepMatch([callButton], words: ["sai"], preferRect: nil))
    }
}
