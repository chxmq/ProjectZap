import SwiftUI
import XCTest
@testable import Zap

final class NotchLayoutTests: XCTestCase {
    /// A 14-inch MacBook Pro: 1512×982 points, a 185pt-wide, 32pt-tall notch.
    private let builtIn = NotchLayout(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                      auxLeftWidth: 663.5, auxRightWidth: 663.5, safeAreaTop: 32, menuBarHeight: 32)
    /// An external display above and to the left of the main one, with no notch.
    private let external = NotchLayout(screenFrame: CGRect(x: -1920, y: 982, width: 1920, height: 1080),
                                       auxLeftWidth: nil, auxRightWidth: nil, safeAreaTop: 0, menuBarHeight: 25)

    func testNotchIsMeasuredFromTheAuxiliaryAreas() {
        XCTAssertTrue(builtIn.hasNotch)
        XCTAssertEqual(builtIn.notch, CGRect(x: 663.5, y: 950, width: 185, height: 32))
    }

    func testScreenWithoutANotchGetsACentredStandInUnderItsOwnMenuBar() {
        XCTAssertFalse(external.hasNotch)
        XCTAssertEqual(external.notch.midX, -960)
        XCTAssertEqual(external.notch.maxY, 2062)
        XCTAssertEqual(external.notch.height, 25)
    }

    func testClosedIsTheNotchOrNothing() {
        XCTAssertEqual(builtIn.size(for: .closed), CGSize(width: 185, height: 32))
        XCTAssertEqual(external.size(for: .closed).height, 0)
    }

    func testEachPhaseGrowsFromTheNotch() {
        XCTAssertEqual(builtIn.size(for: .peek), CGSize(width: 209, height: 36))
        XCTAssertEqual(builtIn.size(for: .live), CGSize(width: 185 + 2 * NotchLayout.wingWidth, height: 32))
        XCTAssertEqual(builtIn.size(for: .open, contentHeight: 200), CGSize(width: NotchLayout.openWidth, height: 232))
        XCTAssertEqual(builtIn.size(for: .open, contentHeight: 5000).height, NotchLayout.maxOpenHeight)
        XCTAssertEqual(builtIn.size(for: .open, contentHeight: -40).height, 32)
    }

    func testShapeHangsFromTheTopEdgeCentredOnTheNotch() {
        for phase in [NotchPhase.closed, .peek, .live, .open] {
            let rect = builtIn.shapeRect(for: phase, contentHeight: 180)
            XCTAssertEqual(rect.maxY, 982, "\(phase)")
            XCTAssertEqual(rect.midX, builtIn.notch.midX, accuracy: 0.001, "\(phase)")
        }
    }

    func testCanvasIsWholePointsTopCentredAndHoldsTheTallestPanel() {
        let canvas = external.canvas
        XCTAssertEqual(canvas.maxY, external.screen.maxY)
        XCTAssertEqual(canvas.minX, canvas.minX.rounded(.down))
        XCTAssertTrue(canvas.contains(external.shapeRect(for: .open, contentHeight: 5000)))
        XCTAssertTrue(builtIn.canvas.contains(builtIn.shapeRect(for: .live)))
    }

    func testPointerTargetIncludesSlopAndClosedStillAnswersOnTheNotch() {
        let closed = builtIn.interactiveRect(for: .closed)
        XCTAssertTrue(closed.contains(CGPoint(x: builtIn.notch.minX - 10, y: builtIn.notch.midY)))
        XCTAssertFalse(closed.contains(CGPoint(x: builtIn.notch.minX - 20, y: builtIn.notch.midY)))
        let open = builtIn.interactiveRect(for: .open, contentHeight: 200)
        XCTAssertTrue(open.contains(CGPoint(x: builtIn.notch.midX, y: 982 - 230)))
        XCTAssertFalse(open.contains(CGPoint(x: builtIn.notch.midX, y: 982 - 260)))
    }
}

final class NotchShapeTests: XCTestCase {
    private let rect = CGRect(x: 0, y: 0, width: 200, height: 100)

    func testShapeFillsItsRectButNotTheCurvedTopCorners() {
        let path = NotchShape(phase: .open).path(in: rect)
        XCTAssertEqual(path.boundingRect.width, 200, accuracy: 0.5)
        XCTAssertEqual(path.boundingRect.height, 100, accuracy: 0.5)
        XCTAssertTrue(path.contains(CGPoint(x: 100, y: 50)))
        XCTAssertTrue(path.contains(CGPoint(x: 100, y: 1)), "the top edge meets the screen across the width")
        XCTAssertFalse(path.contains(CGPoint(x: 2, y: 15)), "the left shoulder curves in")
        XCTAssertFalse(path.contains(CGPoint(x: 198, y: 15)), "the right shoulder curves in")
        XCTAssertFalse(path.contains(CGPoint(x: 22, y: 98)), "the bottom corner is rounded")
    }

    func testShapeIsSymmetric() {
        let path = NotchShape(phase: .live).path(in: rect)
        for y in stride(from: 2.0, through: 98.0, by: 8) {
            for x in stride(from: 1.0, through: 99.0, by: 7) {
                XCTAssertEqual(path.contains(CGPoint(x: x, y: y)), path.contains(CGPoint(x: 200 - x, y: y)), "(\(x), \(y))")
            }
        }
    }

    func testRadiiAreClampedOnFlatOrTinyRects() {
        let flat = NotchShape(phase: .open).path(in: CGRect(x: 0, y: 0, width: 185, height: 0))
        XCTAssertFalse(flat.boundingRect.height > 0.5)
        let tiny = NotchShape(phase: .open).path(in: CGRect(x: 0, y: 0, width: 20, height: 10))
        XCTAssertLessThanOrEqual(tiny.boundingRect.width, 20.5)
    }
}

final class NotchStateMachineTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000)
    private var state = NotchState()

    @discardableResult
    private func send(_ event: NotchEvent, at offset: TimeInterval = 0) -> [NotchEffect] {
        NotchStateMachine.reduce(&state, event, now: t0.addingTimeInterval(offset))
    }

    func testHoverPeeksThenOpensWithoutTakingTheKeyboard() {
        XCTAssertEqual(send(.pointerEntered), [.haptic, .scheduleOpen(after: 0.3)])
        XCTAssertEqual(state.phase, .peek)
        XCTAssertEqual(send(.hoverElapsed, at: 0.3), [])
        XCTAssertEqual(state.phase, .open)
        XCTAssertTrue(state.openedByHover)
    }

    func testLeavingBeforeTheDelayCancelsTheOpen() {
        send(.pointerEntered)
        XCTAssertEqual(send(.pointerExited, at: 0.1), [.cancelTimers])
        XCTAssertEqual(send(.hoverElapsed, at: 0.3), [])
        XCTAssertEqual(state.phase, .closed)
    }

    func testHoverOpenedPanelClosesWhenThePointerLeavesUnlessTheLearnerIsTyping() {
        send(.pointerEntered); send(.hoverElapsed, at: 0.3)
        XCTAssertEqual(send(.pointerExited, at: 1), [.scheduleClose(after: 0.1)])
        send(.closeElapsed, at: 1.1)
        XCTAssertEqual(state.phase, .closed)

        send(.pointerEntered, at: 2); send(.hoverElapsed, at: 2.3)
        send(.keepOpenChanged(true), at: 2.5)
        XCTAssertEqual(send(.pointerExited, at: 3), [])
        send(.closeElapsed, at: 3.1)
        XCTAssertEqual(state.phase, .open)
        XCTAssertEqual(send(.keepOpenChanged(false), at: 4), [.scheduleClose(after: 0.1)])
    }

    func testClickingIntoAHoverPanelKeepsItAndTakesTheKeyboard() {
        send(.pointerEntered); send(.hoverElapsed, at: 0.3)
        XCTAssertEqual(send(.clicked, at: 0.5), [.cancelTimers, .takeKeyboard])
        XCTAssertFalse(state.openedByHover)
        XCTAssertEqual(send(.pointerExited, at: 1), [])
        XCTAssertEqual(state.phase, .open)
    }

    func testHotkeyOpensWithTheKeyboardAndStaysUntilDismissed() {
        XCTAssertEqual(send(.summoned), [.cancelTimers, .takeKeyboard])
        XCTAssertEqual(state.phase, .open)
        send(.pointerExited, at: 1)
        XCTAssertEqual(state.phase, .open)
        XCTAssertEqual(send(.escape, at: 2), [.cancelTimers, .releaseKeyboard])
        XCTAssertEqual(state.phase, .closed)
    }

    func testTheClickThatOpenedThePanelIsNotAnOutsideClick() {
        send(.summoned)
        XCTAssertEqual(send(.outsideClick, at: 0.1), [])
        XCTAssertEqual(state.phase, .open)
        XCTAssertEqual(send(.outsideClick, at: 0.2), [.cancelTimers, .releaseKeyboard])
        XCTAssertEqual(state.phase, .closed)
    }

    func testToggleOpensAndCloses() {
        send(.toggled)
        XCTAssertEqual(state.phase, .open)
        send(.toggled, at: 1)
        XCTAssertEqual(state.phase, .closed)
    }

    func testAGuideLivesInTheWingsAndEndsOnTheDoneCard() {
        send(.summoned)
        XCTAssertEqual(send(.guideStarted, at: 1), [.cancelTimers, .releaseKeyboard])
        XCTAssertEqual(state.phase, .live)
        XCTAssertEqual(send(.pointerEntered, at: 2), [.haptic])
        XCTAssertEqual(state.phase, .live, "hovering the wings does not cover the learner's app")
        send(.clicked, at: 3)
        XCTAssertEqual(state.phase, .open)
        send(.escape, at: 4)
        XCTAssertEqual(state.phase, .live, "closing during a guide returns to the wings")
        XCTAssertEqual(send(.guideEnded(completed: true), at: 5), [.cancelTimers], "the Done card shows without taking the keyboard")
        XCTAssertEqual(state.phase, .open)
        XCTAssertFalse(state.guideRunning)
        XCTAssertEqual(send(.clicked, at: 5.5), [.takeKeyboard], "clicking into it does")
        send(.escape, at: 6)
        XCTAssertEqual(state.phase, .closed)
    }

    func testStoppingAGuideJustCloses() {
        send(.guideStarted)
        send(.guideEnded(completed: false), at: 1)
        XCTAssertEqual(state.phase, .closed)
    }
}
