import AppKit
import SwiftUI
import XCTest
@testable import Zap

/// Renders the notch's phases to PNGs for a visual check. Opt-in: set ZAP_RENDER_DIR.
@MainActor
final class NotchRenderTests: XCTestCase {
    func testRenderNotchStates() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZAP_RENDER_DIR"] else {
            throw XCTSkip("Set ZAP_RENDER_DIR to render the notch panel.")
        }
        // A 14-inch MacBook Pro's notch.
        let stage = NotchStage(layout: NotchLayout(screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
                                                   auxLeftWidth: 663.5, auxRightWidth: 663.5, safeAreaTop: 32, menuBarHeight: 32))
        let notch = NotchModel.shared
        let engine = GuidanceEngine.shared
        let view = NotchView(stage: stage)

        stage.phase = .peek
        try render(view, to: "\(dir)/peek.png")

        stage.phase = .open
        notch.page = .home
        try render(view, to: "\(dir)/home.png")

        notch.page = .history
        try render(view, to: "\(dir)/history.png")
        notch.page = .home

        notch.session.diagnosis = ScreenAnswer(item_ids: [3], confidence: 0.9, topic: "list index out of range",
                                        question: "What does this error mean?",
                                        nudge: "The loop runs one step too far. range(len(marks) + 1) also asks for marks[3], and a list of three marks only has positions 0, 1 and 2.",
                                        direct: false)
        try render(view, to: "\(dir)/answer.png")
        notch.session.reset()

        engine.isRunning = true
        engine.stepCount = 7
        engine.currentStepIndex = 2
        engine.currentInstruction = "Click File in the menu bar"
        try render(view, to: "\(dir)/guide.png")
        stage.phase = .live
        try render(view, to: "\(dir)/live.png")
        engine.isRunning = false

        try render(BannerView(text: "Planning: “make a new folder on the Desktop”…").padding(40), to: "\(dir)/overlay.png")
    }

    /// The orb mid-flight from the notch, then landed as the ring around "File".
    func testRenderOrb() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZAP_RENDER_DIR"] else {
            throw XCTSkip("Set ZAP_RENDER_DIR to render the orb.")
        }
        let file = CGRect(x: 70, y: 220, width: 52, height: 22)
        let ring = file.insetBy(dx: -6, dy: -6)
        let gear = CGPoint(x: 330, y: 160)
        let flight = OrbFlight(from: CGPoint(x: 210, y: 32), to: CGPoint(x: ring.midX, y: ring.midY))
        func stage(_ scene: OrbScene) -> some View {
            ZStack(alignment: .topLeading) {
                UnevenRoundedRectangle(bottomLeadingRadius: 12, bottomTrailingRadius: 12).fill(.black)
                    .frame(width: 180, height: 32).offset(x: 120)
                Text("File").font(.system(size: 13)).foregroundColor(.white)
                    .frame(width: file.width, height: file.height).offset(x: file.minX, y: file.minY)
                Image(systemName: "gearshape").foregroundColor(.white).offset(x: gear.x - 8, y: gear.y - 8)
                scene
            }
            .frame(width: 420, height: 320, alignment: .topLeading)
        }
        try render(HStack(spacing: 2) {
            stage(OrbScene(rings: [ring], corner: 9, caption: "Click File", arrived: false, flight: flight, fraction: 0.12))
            stage(OrbScene(rings: [ring], corner: 9, caption: "Click File", arrived: false, flight: flight, fraction: 0.3))
        }, to: "\(dir)/orb-flight.png")
        try render(HStack(spacing: 2) {
            stage(OrbScene(rings: [ring], corner: 9, caption: "Click File", arrived: true, flight: flight, fraction: 1))
            stage(OrbScene(rings: [CGRect(x: gear.x - 18, y: gear.y - 18, width: 36, height: 36)], corner: 18,
                           caption: "Click the gear", arrived: true, flight: flight, fraction: 1))
            stage(OrbScene(rings: [file.insetBy(dx: -8, dy: -5), CGRect(x: 250, y: 250, width: 120, height: 24)], corner: 7,
                           caption: "", arrived: true, flight: flight, fraction: 1))
        }, to: "\(dir)/orb-ring.png")
    }

    /// Every Settings tab as it opens.
    func testRenderSettingsTabs() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZAP_RENDER_DIR"] else {
            throw XCTSkip("Set ZAP_RENDER_DIR to render Settings.")
        }
        for tab in SettingsTab.allCases {
            SettingsWindowHandle.shared.requestedTab = tab
            try render(SettingsView(), to: "\(dir)/settings-\(tab.rawValue).png")
        }
    }

    /// Zap's button feedback in each state: rest, hover, pressed, disabled. Rows are the shapes Zap uses.
    func testRenderButtonStates() throws {
        guard let dir = ProcessInfo.processInfo.environment["ZAP_RENDER_DIR"] else {
            throw XCTSkip("Set ZAP_RENDER_DIR to render the buttons.")
        }
        let labels: [AnyView] = [
            AnyView(Text("Save").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(ZapTheme.onMars)
                .padding(.horizontal, 13).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(ZapTheme.marsGradient))
                .shadow(color: ZapTheme.mars.opacity(0.35), radius: 7, x: 0, y: 3)),
            AnyView(Text("Next").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(ZapTheme.ink)
                .padding(.horizontal, 13).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.06)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))),
            AnyView(Text("Stop").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(ZapTheme.inkSoft)
                .padding(.horizontal, 10).frame(height: 32)),
            AnyView(Image(systemName: "mic.fill").font(.system(size: 12, weight: .medium)).foregroundStyle(ZapTheme.inkSoft)
                .frame(width: 28, height: 28).background(Circle().fill(Color.white.opacity(0.07)))),
        ]
        let grid = VStack(alignment: .leading, spacing: 14) {
            ForEach(labels.indices, id: \.self) { i in
                HStack(spacing: 18) {
                    ZapButtonFeedback(pressed: false) { labels[i] }
                    ZapButtonFeedback(hovering: true, pressed: false) { labels[i] }
                    ZapButtonFeedback(hovering: true, pressed: true) { labels[i] }
                    ZapButtonFeedback(pressed: false) { labels[i] }.disabled(true)
                }
            }
        }
        .padding(24)
        .background(ZapBackground(compact: true))
        // ImageRenderer draws the blend and scale the hover and press use; cacheDisplay skips them.
        let renderer = ImageRenderer(content: grid.environment(\.colorScheme, .dark))
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            .write(to: URL(fileURLWithPath: "\(dir)/buttons.png"))
    }

    private func render<V: View>(_ view: V, to path: String) throws {
        let host = NSHostingView(rootView: view.background(Color(red: 0.17, green: 0.2, blue: 0.24)).environment(\.colorScheme, .dark))
        host.appearance = NSAppearance(named: .darkAqua)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.backgroundColor = NSColor(calibratedRed: 0.17, green: 0.2, blue: 0.24, alpha: 1)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        // The open height is measured, then springs into place.
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: path))
    }
}
