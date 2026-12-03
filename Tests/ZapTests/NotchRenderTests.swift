import AppKit
import SwiftUI
import XCTest
@testable import Zap

/// Renders the notch panel's states to PNGs for a visual check. Opt-in: set ZAP_RENDER_DIR.
@MainActor
final class NotchRenderTests: XCTestCase {
    func testRenderNotchStates() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZAP_RENDER_DIR"] else {
            throw XCTSkip("Set ZAP_RENDER_DIR to render the notch panel.")
        }
        let expansion = NotchExpansion()
        expansion.expanded = true
        let notch = NotchModel.shared
        let engine = GuidanceEngine.shared

        notch.page = .home
        try render(NotchView(expansion: expansion), to: "\(dir)/home.png")

        notch.page = .history
        try render(NotchView(expansion: expansion), to: "\(dir)/history.png")
        notch.page = .home

        notch.session.diagnosis = ScreenAnswer(item_ids: [3], confidence: 0.9, topic: "list index out of range",
                                        question: "What does this error mean?",
                                        nudge: "The loop runs one step too far. range(len(marks) + 1) also asks for marks[3], and a list of three marks only has positions 0, 1 and 2.",
                                        direct: false)
        try render(NotchView(expansion: expansion), to: "\(dir)/answer.png")
        notch.session.reset()

        engine.isRunning = true
        engine.stepCount = 7
        engine.currentStepIndex = 2
        engine.currentInstruction = "Click File in the menu bar"
        try render(NotchView(expansion: expansion), to: "\(dir)/guide.png")
        expansion.expanded = false
        try render(NotchView(expansion: expansion), to: "\(dir)/pill.png")
        engine.isRunning = false

        try render(HStack(alignment: .top, spacing: 40) {
            HighlightBoxView(boxSize: CGSize(width: 64, height: 26), caption: "Click File")
            DotWithCaption(caption: "Click the gear")
            BannerView(text: "Planning: “make a new folder on the Desktop”…")
        }.padding(40), to: "\(dir)/overlay.png")
    }

    private func render<V: View>(_ view: V, to path: String) throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .dark))
        host.appearance = NSAppearance(named: .darkAqua)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.backgroundColor = NSColor(calibratedRed: 0.17, green: 0.2, blue: 0.24, alpha: 1)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path))
    }
}
