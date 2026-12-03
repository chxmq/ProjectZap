import AppKit
import Foundation
import SwiftUI

/// macOS-native, drag-to-select region picker (Cmd+Shift+4 style).
///
/// Presents a full-display overlay across every connected screen, dims the
/// surface, lets the user click-drag a rectangle, and returns the selected
/// region in **AppKit screen coordinates** (origin: bottom-left of the
/// primary display, in points), along with the `CGDirectDisplayID` of the
/// physical display the user drew on.
///
/// Lifecycle, per pick:
/// 1. **Drawing** — user drags a rect. Esc / right-click / Cmd+. cancel.
/// 2. **Review** — after mouse-up the rect freezes and a floating toolbar
///    appears with **Use this region** / **Re-select** / **Cancel** so the
///    user can confirm before committing. Without this stage the picker
///    used to silently commit the moment the mouse came up, which gave
///    users no opportunity to verify the box was right.
/// 3. **Commit** — Use this region resolves the continuation; Re-select
///    drops back to Drawing; Cancel resolves to nil.
struct RegionPickerResult {
    let rect: CGRect
    let displayID: CGDirectDisplayID
}

@MainActor
enum RegionPicker {
    static func present() async -> RegionPickerResult? {
        await withCheckedContinuation { continuation in
            let controller = RegionPickerController(continuation: continuation)
            controller.show()
        }
    }
}

@MainActor
final class RegionPickerController {
    /// Strong keep-alive set. `RegionPicker.present()` creates a controller
    /// inside a `withCheckedContinuation` body — that body returns
    /// synchronously, so without an external strong reference the
    /// controller would be deallocated the moment `show()` returns.
    /// When that happened the `weak var controller` on every window
    /// went nil, the key monitor's `[weak self]` went nil, button
    /// callbacks all became `controller?.finish(...)` no-ops, and the
    /// continuation was dropped on the floor — i.e. the picker became
    /// an inescapable dim overlay (Esc didn't cancel, "Use this
    /// region" didn't save, await never returned).
    private static var alive: [RegionPickerController] = []

    private var windows: [RegionPickerWindow] = []
    private let continuation: CheckedContinuation<RegionPickerResult?, Never>
    private var didFinish = false
    /// Local NSEvent monitor so Esc / Cmd+. always cancel the picker, even
    /// when the picker window has lost key status (which `screenSaver`-level
    /// windows are surprisingly prone to in multi-display setups). Without
    /// this, users hit Esc and nothing happened — the original WindowKey
    /// based handler simply never received the event.
    private var keyMonitor: Any?

    init(continuation: CheckedContinuation<RegionPickerResult?, Never>) {
        self.continuation = continuation
    }

    func show() {
        // Pin self before doing anything else so the picker survives until
        // `finish()` runs. See the `alive` doc-comment above.
        Self.alive.append(self)
        let cursor = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) ?? NSScreen.main

        for screen in NSScreen.screens {
            let isActive = screen == activeScreen
            let window = RegionPickerWindow(screen: screen, isActiveScreen: isActive)
            window.controller = self
            windows.append(window)
            window.makeKeyAndOrderFront(nil)
        }
        NSApp.activate(ignoringOtherApps: true)

        // Activate AFTER windows exist so the local monitor only fires
        // while the picker is on-screen. We swallow events here too so
        // hitting Esc inside the picker never bleeds through to the app
        // sitting underneath us.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            // Esc
            if event.keyCode == 53 {
                Task { @MainActor in self.finish(with: nil) }
                return nil
            }
            // Cmd+.
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "." {
                Task { @MainActor in self.finish(with: nil) }
                return nil
            }
            // Return / Enter commits whatever's in the active window's
            // review state — keyboard-friendly path for power users.
            if event.keyCode == 36 || event.keyCode == 76 {
                Task { @MainActor in self.commitActiveSelection() }
                return nil
            }
            return event
        }
    }

    /// Active window is whichever picker window currently holds a finished
    /// selection in review mode. We forward Return on the keyboard to it.
    private func commitActiveSelection() {
        for w in windows {
            if let result = w.committedResultIfReady() {
                finish(with: result)
                return
            }
        }
    }

    func finish(with result: RegionPickerResult?) {
        guard !didFinish else { return }
        didFinish = true
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        for w in windows {
            // Drop the back-reference too so we don't lean on weak nilling
            // semantics; finish should leave nothing pointing at us.
            w.controller = nil
            w.orderOut(nil)
        }
        windows.removeAll()
        continuation.resume(returning: result)
        // Release the keep-alive so we get deallocated normally.
        Self.alive.removeAll { $0 === self }
    }
}

@MainActor
final class RegionPickerWindow: NSWindow {
    weak var controller: RegionPickerController?
    let displayID: CGDirectDisplayID
    private let pickerView: RegionPickerView
    private var toolbarHost: NSHostingView<RegionPickerToolbar>?

    init(screen: NSScreen, isActiveScreen: Bool) {
        let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) ?? CGMainDisplayID()
        self.displayID = id
        pickerView = RegionPickerView(frame: .init(origin: .zero, size: screen.frame.size), isActiveScreen: isActiveScreen)
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        contentView = pickerView
        pickerView.window_ = self
        setFrame(screen.frame, display: false)
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// Called by the view after a successful drag-release with the rect in
    /// view coordinates. We freeze the rect, redraw, and pop the toolbar.
    func presentReviewToolbar(viewRect: NSRect) {
        toolbarHost?.removeFromSuperview()
        guard let contentView else { return }

        let dims = "\(Int(viewRect.width)) × \(Int(viewRect.height))"
        let toolbar = RegionPickerToolbar(
            dimensions: dims,
            onUse: { [weak self] in self?.commitCurrentSelection() },
            onReselect: { [weak self] in self?.resetSelection() },
            onCancel: { [weak self] in self?.controller?.finish(with: nil) }
        )
        let host = NSHostingView(rootView: toolbar)
        host.wantsLayer = true
        host.layer?.cornerRadius = 14
        host.layer?.masksToBounds = false

        // Size the toolbar to its content. We give SwiftUI a generous
        // width hint (auto sizes to fit) and rely on `fittingSize` for
        // the actual frame.
        let target = host.fittingSize
        let toolbarSize = NSSize(
            width: max(target.width, 420),
            height: max(target.height, 56)
        )
        host.frame = NSRect(origin: .zero, size: toolbarSize)

        // Center under the selection when there's room, else flip above.
        // Clamp inside the screen with a 14pt margin either way so the
        // toolbar always reads even if the user dragged into a corner.
        let margin: CGFloat = 14
        var originX = viewRect.midX - toolbarSize.width / 2
        originX = max(margin, min(contentView.bounds.width - toolbarSize.width - margin, originX))

        var originY = viewRect.minY - toolbarSize.height - margin
        if originY < margin {
            originY = viewRect.maxY + margin
        }
        originY = min(contentView.bounds.height - toolbarSize.height - margin, originY)
        originY = max(margin, originY)

        host.frame = NSRect(origin: NSPoint(x: originX, y: originY), size: toolbarSize)
        host.autoresizingMask = []
        contentView.addSubview(host, positioned: .above, relativeTo: nil)
        toolbarHost = host
    }

    func dismissReviewToolbar() {
        toolbarHost?.removeFromSuperview()
        toolbarHost = nil
    }

    /// Returns the committed result iff this window is currently in review
    /// state with a valid selection. Used for the keyboard-Return shortcut.
    func committedResultIfReady() -> RegionPickerResult? {
        guard let viewRect = pickerView.committedRect else { return nil }
        return globalResult(for: viewRect)
    }

    private func commitCurrentSelection() {
        guard let viewRect = pickerView.committedRect else { return }
        guard let result = globalResult(for: viewRect) else { return }
        controller?.finish(with: result)
    }

    private func resetSelection() {
        pickerView.committedRect = nil
        pickerView.needsDisplay = true
        dismissReviewToolbar()
    }

    private func globalResult(for viewRect: NSRect) -> RegionPickerResult? {
        let global = CGRect(
            x: frame.origin.x + viewRect.origin.x,
            y: frame.origin.y + viewRect.origin.y,
            width: viewRect.width,
            height: viewRect.height
        )
        return RegionPickerResult(rect: global, displayID: displayID)
    }
}

@MainActor
final class RegionPickerView: NSView {
    private let isActiveScreen: Bool
    private var startPoint: NSPoint?
    private var currentPoint: NSPoint?
    /// Last rect committed via mouse-up. Frozen until the user clicks
    /// **Re-select** in the toolbar (which clears it) or **Use this region**
    /// (which lifts it back up to the controller).
    var committedRect: NSRect?
    private var trackingArea: NSTrackingArea?
    /// Back-pointer to our owning window so we can ask it to show the
    /// review toolbar after a successful drag. Captured via the parent's
    /// `pickerView.window_ = self` assignment in init so we don't have to
    /// rely on `self.window` being set yet.
    weak var window_: RegionPickerWindow?

    init(frame: NSRect, isActiveScreen: Bool) {
        self.isActiveScreen = isActiveScreen
        super.init(frame: frame)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { fatalError("init(coder:) not implemented") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect, .cursorUpdate],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func cursorUpdate(with _: NSEvent) {
        NSCursor.crosshair.set()
    }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard isActiveScreen else { return }
        // Starting a new drag also discards any committed-but-not-yet-saved
        // selection on this screen — the user clearly wants to redraw.
        if committedRect != nil {
            committedRect = nil
            window_?.dismissReviewToolbar()
        }
        startPoint = event.locationInWindow
        currentPoint = startPoint
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard isActiveScreen else { return }
        currentPoint = event.locationInWindow
        needsDisplay = true
    }

    override func mouseUp(with _: NSEvent) {
        guard isActiveScreen else { return }
        defer {
            startPoint = nil
            currentPoint = nil
        }
        guard let start = startPoint, let end = currentPoint else { return }
        let viewRect = NSRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
        // Discard accidental tiny rects.
        guard viewRect.width >= 16, viewRect.height >= 16 else {
            window?.windowController?.window?.makeFirstResponder(self)
            needsDisplay = true
            return
        }
        // Freeze + present review toolbar instead of immediately committing.
        committedRect = viewRect
        needsDisplay = true
        window_?.presentReviewToolbar(viewRect: viewRect)
    }

    override func rightMouseDown(with _: NSEvent) {
        if let pickerWin = window as? RegionPickerWindow {
            pickerWin.controller?.finish(with: nil)
        }
    }

    /// Backstop: even though the controller installs a local NSEvent
    /// monitor for keyDown, we still respond to Esc here in case some
    /// unusual responder chain delivers the event to the view directly.
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            (window as? RegionPickerWindow)?.controller?.finish(with: nil)
            return
        }
        super.keyDown(with: event)
    }

    override func draw(_: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Dim the entire screen.
        ctx.setFillColor(NSColor.black.withAlphaComponent(isActiveScreen ? 0.32 : 0.55).cgColor)
        ctx.fill(bounds)

        let drawingRect: NSRect?
        let isReviewing: Bool
        if let committedRect {
            drawingRect = committedRect
            isReviewing = true
        } else if let start = startPoint, let end = currentPoint {
            drawingRect = NSRect(
                x: min(start.x, end.x),
                y: min(start.y, end.y),
                width: abs(end.x - start.x),
                height: abs(end.y - start.y)
            )
            isReviewing = false
        } else {
            drawingRect = nil
            isReviewing = false
        }

        if let rect = drawingRect {
            // Clear the dim within the selection.
            ctx.setBlendMode(.clear)
            ctx.fill(rect)
            ctx.setBlendMode(.normal)

            // Stroke a bright border. Reviewed selections use a brighter,
            // amber stroke so the user can tell at a glance that they're
            // looking at a frozen rect, not a live drag.
            let primaryStroke = isReviewing
                ? NSColor(red: 1.0, green: 0.74, blue: 0.27, alpha: 1.0)
                : NSColor(red: 1.0, green: 0.36, blue: 0.24, alpha: 1.0)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.85).cgColor)
            ctx.setLineWidth(1.5)
            ctx.stroke(rect)
            ctx.setStrokeColor(primaryStroke.cgColor)
            ctx.setLineWidth(2)
            ctx.stroke(rect.insetBy(dx: 1.5, dy: 1.5))

            // Corner handles in review mode so the rect looks "selected"
            // and obviously interactive (toolbar tells you what to do).
            if isReviewing {
                drawCornerHandles(in: rect, ctx: ctx, color: primaryStroke)
            }

            // Live size label — only when actively drawing; in review the
            // toolbar shows dimensions instead, so a label here would be
            // redundant clutter overlapping the toolbar.
            if !isReviewing {
                let label = "\(Int(rect.width)) × \(Int(rect.height))"
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: NSFont.systemFont(ofSize: 12, weight: .semibold),
                    .foregroundColor: NSColor.white,
                ]
                let labelSize = (label as NSString).size(withAttributes: attrs)
                let pad: CGFloat = 6
                var labelOrigin = CGPoint(x: rect.minX + 4, y: rect.maxY + 6)
                if labelOrigin.y + labelSize.height + pad > bounds.height {
                    labelOrigin.y = rect.maxY - labelSize.height - 6
                }
                let bgRect = CGRect(
                    x: labelOrigin.x - pad,
                    y: labelOrigin.y - pad / 2,
                    width: labelSize.width + pad * 2,
                    height: labelSize.height + pad
                )
                ctx.setFillColor(NSColor.black.withAlphaComponent(0.7).cgColor)
                ctx.fill(bgRect)
                (label as NSString).draw(at: labelOrigin, withAttributes: attrs)
            }
        }

        // Hint text at the top of the active screen tells the user what to
        // do depending on which stage they're in. We always show some hint
        // so a confused user can't get stuck staring at a dimmed screen.
        if isActiveScreen {
            let hint: String
            if drawingRect == nil {
                hint = "Click and drag to select a region.    Esc to cancel."
            } else if isReviewing {
                hint = "Click anywhere to redraw.    Return to confirm.    Esc to cancel."
            } else {
                hint = "Release to review your selection."
            }
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: .medium),
                .foregroundColor: NSColor.white.withAlphaComponent(0.85),
            ]
            let size = (hint as NSString).size(withAttributes: attrs)
            let origin = CGPoint(x: bounds.midX - size.width / 2, y: bounds.maxY - size.height - 60)
            // Background pill so the hint reads on bright wallpapers too.
            let bgPad: CGFloat = 10
            let bg = CGRect(
                x: origin.x - bgPad,
                y: origin.y - bgPad / 2,
                width: size.width + bgPad * 2,
                height: size.height + bgPad
            )
            let path = CGPath(roundedRect: bg, cornerWidth: 8, cornerHeight: 8, transform: nil)
            ctx.addPath(path)
            ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
            ctx.fillPath()
            (hint as NSString).draw(at: origin, withAttributes: attrs)
        }
    }

    private func drawCornerHandles(in rect: NSRect, ctx: CGContext, color: NSColor) {
        let s: CGFloat = 6
        let corners = [
            CGPoint(x: rect.minX, y: rect.minY),
            CGPoint(x: rect.maxX, y: rect.minY),
            CGPoint(x: rect.minX, y: rect.maxY),
            CGPoint(x: rect.maxX, y: rect.maxY),
        ]
        for c in corners {
            let r = CGRect(x: c.x - s / 2, y: c.y - s / 2, width: s, height: s)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: r)
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokeEllipse(in: r)
        }
    }
}

// MARK: - Floating review toolbar

/// SwiftUI toolbar shown after the user releases their drag, on top of
/// the dimmed picker overlay. Hosts the **Use this region** / **Re-select**
/// / **Cancel** decisions plus a live readout of the chosen dimensions.
struct RegionPickerToolbar: View {
    let dimensions: String
    let onUse: () -> Void
    let onReselect: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "square.dashed.inset.filled")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.orange)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Custom region")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(dimensions + " px")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
            .padding(.trailing, 4)

            HStack(spacing: 8) {
                Button(action: onCancel) {
                    HStack(spacing: 4) {
                        Image(systemName: "xmark")
                        Text("Cancel")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.white.opacity(0.10))
                    )
                    .foregroundStyle(.white.opacity(0.9))
                }
                .buttonStyle(.plain)
                .help("Cancel — Esc")

                Button(action: onReselect) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.counterclockwise")
                        Text("Re-select")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(Color.white.opacity(0.10))
                    )
                    .foregroundStyle(.white.opacity(0.9))
                }
                .buttonStyle(.plain)
                .help("Drag a different rectangle")

                Button(action: onUse) {
                    HStack(spacing: 4) {
                        Image(systemName: "checkmark")
                        Text("Use this region")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 1.00, green: 0.55, blue: 0.20),
                                        Color(red: 0.92, green: 0.30, blue: 0.20),
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    )
                    .foregroundStyle(Color(red: 0.10, green: 0.05, blue: 0.06))
                    .shadow(color: Color.orange.opacity(0.45), radius: 10, x: 0, y: 3)
                }
                .buttonStyle(.plain)
                .help("Save this region — Return")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(.black.opacity(0.78))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(.white.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.5), radius: 18, x: 0, y: 6)
    }
}
