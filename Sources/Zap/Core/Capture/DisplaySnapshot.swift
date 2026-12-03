import AppKit
import CoreGraphics
import ScreenCaptureKit

enum DisplaySnapshot {
    /// Full display bitmap for a specific `NSScreen` (multi-monitor safe).
    ///
    /// Uses `SCScreenshotManager.captureImage` on macOS 14+; falls back to
    /// the deprecated `CGDisplayCreateImage` on older versions for safety.
    /// `CGDisplayCreateImage` is deprecated and on macOS 15+ may return nil
    /// even when Screen Recording is granted, so we deliberately prefer the
    /// SCK path everywhere it's available.
    @MainActor
    static func image(for screen: NSScreen) -> NSImage? {
        guard let id = displayID(of: screen) else { return nil }
        if let cg = sckCaptureCGImage(displayID: id) {
            return NSImage(cgImage: cg, size: screen.frame.size)
        }
        return legacyCGImage(for: id).map { NSImage(cgImage: $0, size: screen.frame.size) }
    }

    /// Resolve the `NSScreen` to its CoreGraphics `CGDirectDisplayID`.
    @MainActor
    private static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        guard let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return nil }
        return CGDirectDisplayID(truncating: num)
    }

    /// Legacy single-display capture for the (rare) macOS < 14 path. Kept
    /// because some users still launch Zap on Sonoma DP builds where SCK
    /// snapshot isn't available.
    private static func legacyCGImage(for id: CGDirectDisplayID) -> CGImage? {
        // CGDisplayCreateImage is deprecated but still functional through
        // macOS 15. Suppressing the warning intentionally; the SCK call
        // above is the preferred path and runs on every supported OS.
        CGDisplayCreateImage(id)
    }

    /// Synchronous wrapper around the async `SCScreenshotManager` API.
    /// Hops onto a background semaphore-blocked thread so existing
    /// synchronous call sites don't have to become async overnight. The
    /// blocking is bounded by SCK's internal timeout (≈2-3s); a hung
    /// capture returns nil rather than spinning forever.
    static func sckCaptureCGImage(displayID: CGDirectDisplayID, sourceRect: CGRect? = nil) -> CGImage? {
        // SCSharedContent fetch + capture. We run this on a dedicated
        // helper queue + semaphore because all of `DisplaySnapshot`'s
        // callers were originally synchronous; converting them all to
        // async would cascade through the pipeline. The helper blocks
        // for ~1s worst case in steady state.
        var result: CGImage?
        let sem = DispatchSemaphore(value: 0)
        Task.detached(priority: .userInitiated) {
            defer { sem.signal() }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
                guard let display = content.displays.first(where: { $0.displayID == displayID }) else { return }
                let filter = SCContentFilter(display: display, excludingWindows: [])
                let cfg = SCStreamConfiguration()
                cfg.width = display.width
                cfg.height = display.height
                cfg.showsCursor = true
                cfg.pixelFormat = kCVPixelFormatType_32BGRA as OSType
                if let sourceRect {
                    cfg.sourceRect = sourceRect
                    cfg.width = max(1, Int(sourceRect.width))
                    cfg.height = max(1, Int(sourceRect.height))
                }
                if #available(macOS 14.0, *) {
                    let image = try await SCScreenshotManager.captureImage(
                        contentFilter: filter,
                        configuration: cfg
                    )
                    result = image
                }
            } catch {
                // Fall through; caller's nil-fallback path will pick up the
                // legacy CGDisplayCreateImage variant.
                result = nil
            }
        }
        // Bound the wait so a hung SCK call (rare, but reported on
        // Display sleep / wake) can't lock up the UI forever.
        _ = sem.wait(timeout: .now() + .seconds(4))
        return result
    }

    /// Picks the display that contains the largest portion of `rect` (for
    /// aligning Live Guide capture + overlay on the monitor the user is
    /// actually working on).
    @MainActor
    static func screenContainingMost(of rect: CGRect) -> NSScreen? {
        guard rect.width > 1, rect.height > 1 else { return NSScreen.main }
        var best: NSScreen?
        var bestArea: CGFloat = 0
        for s in NSScreen.screens {
            let inter = s.frame.intersection(rect)
            let area = inter.width * inter.height
            if area > bestArea {
                bestArea = area
                best = s
            }
        }
        return best ?? NSScreen.main
    }

    /// Live Guide: capture the correct monitor and know which screen the
    /// fullscreen overlay must cover so normalized Gemini coords line up.
    @MainActor
    static func liveGuideSnapshot(for region: CaptureRegion) -> (image: NSImage, overlayScreen: NSScreen)? {
        switch region {
        case let .custom(_, displayID):
            guard let img = snapshot(for: region) else { return nil }
            let scr = NSScreen.screens.first { s in
                guard let n = s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
                return CGDirectDisplayID(truncating: n) == displayID
            } ?? NSScreen.main
            guard let overlayScreen = scr else { return nil }
            return (img, overlayScreen)

        case .fullScreen, .activeWindow:
            let winFrame = AccessibilityReader.focusedWindowFrame()
            let target = winFrame.flatMap { screenContainingMost(of: $0) } ?? NSScreen.main ?? NSScreen.screens.first
            guard let overlayScreen = target else { return nil }
            guard var base = image(for: overlayScreen) else { return nil }
            if case .activeWindow = region, let wf = winFrame {
                base = crop(base, toScreenRect: wf, on: overlayScreen) ?? base
            }
            return (base, overlayScreen)
        }
    }

    /// Region-aware single-frame grab. Honors the user's `CaptureRegion`
    /// setting so Ask + Live see the same slice of the screen as Capture.
    @MainActor
    static func snapshot(for region: CaptureRegion) -> NSImage? {
        switch region {
        case .fullScreen:
            return mainDisplayImage()

        case .activeWindow:
            // Best-effort: read the focused window's frame via accessibility,
            // capture the display behind it, then crop. Falls back to the full
            // primary display if AX gives us nothing.
            if let frame = AccessibilityReader.focusedWindowFrame(),
               let snap = mainDisplayImage()
            {
                return crop(snap, toScreenRect: frame, on: NSScreen.main)
            }
            return mainDisplayImage()

        case let .custom(rect, displayID):
            let screen = NSScreen.screens.first(where: { screen in
                (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == displayID
            }) ?? NSScreen.main
            let cgImage: CGImage? = sckCaptureCGImage(displayID: displayID) ?? legacyCGImage(for: displayID)
            guard let cgImage else { return mainDisplayImage() }
            let displaySize = NSSize(width: cgImage.width, height: cgImage.height)
            let full = NSImage(cgImage: cgImage, size: displaySize)
            return crop(full, toScreenRect: rect, on: screen)
        }
    }

    /// Fast single-frame grab of the main display (used when the user hasn't
    /// configured a region or when we need a fallback).
    static func mainDisplayImage() -> NSImage? {
        let id = CGMainDisplayID()
        let cgImage: CGImage? = sckCaptureCGImage(displayID: id) ?? legacyCGImage(for: id)
        guard let cgImage else { return nil }
        let size = NSScreen.main?.frame.size ?? NSSize(width: cgImage.width, height: cgImage.height)
        return NSImage(cgImage: cgImage, size: size)
    }

    /// Crop an NSImage of a full screen to a rectangle expressed in AppKit
    /// screen coordinates. The y-axis is flipped between AppKit and
    /// CGImage coordinate spaces.
    static func crop(_ image: NSImage, toScreenRect screenRect: CGRect, on screen: NSScreen?) -> NSImage? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        let backingScale = screen?.backingScaleFactor ?? 1.0
        let displayFrame = screen?.frame ?? .zero

        // AppKit (origin bottom-left) → CGImage (origin top-left).
        let localX = max(0, screenRect.origin.x - displayFrame.origin.x)
        let localY = max(0, displayFrame.maxY - screenRect.maxY)
        let pxX = localX * backingScale
        let pxY = localY * backingScale
        let pxW = max(1, screenRect.width * backingScale)
        let pxH = max(1, screenRect.height * backingScale)

        let cropRect = CGRect(x: pxX, y: pxY, width: pxW, height: pxH)
            .intersection(CGRect(x: 0, y: 0, width: CGFloat(cgImage.width), height: CGFloat(cgImage.height)))
        guard !cropRect.isEmpty, let cropped = cgImage.cropping(to: cropRect) else { return image }
        return NSImage(cgImage: cropped, size: NSSize(width: cropRect.width / backingScale, height: cropRect.height / backingScale))
    }

    /// Aspect-preserving fit inside `targetSize` with black letterboxing (Live Guide: normalized
    /// coords must match the fullscreen overlay, not a stretched bitmap).
    @MainActor
    static func letterbox(_ image: NSImage, to targetSize: NSSize) -> NSImage {
        let src = image.size
        guard src.width > 0, src.height > 0, targetSize.width > 0, targetSize.height > 0 else { return image }
        let scale = min(targetSize.width / src.width, targetSize.height / src.height)
        let fitted = NSSize(width: max(1, src.width * scale), height: max(1, src.height * scale))
        let ox = (targetSize.width - fitted.width) / 2
        let oy = (targetSize.height - fitted.height) / 2

        return NSImage(size: targetSize, flipped: false) { _ in
            NSColor.black.setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: targetSize)).fill()
            let dest = NSRect(origin: NSPoint(x: ox, y: oy), size: fitted)
            let srcRect = NSRect(origin: .zero, size: src)
            image.draw(in: dest, from: srcRect, operation: .sourceOver, fraction: 1.0, respectFlipped: false, hints: nil)
            return true
        }
    }
}
