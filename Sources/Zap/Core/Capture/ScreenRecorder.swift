import CoreImage
import CoreMedia
import CoreVideo
import Foundation
import ScreenCaptureKit

/// Rolling ScreenCaptureKit stream (~4 fps) retaining up to 10s of copied frames for Context mode.
final class ScreenRecorder: NSObject, SCStreamOutput {
    private var stream: SCStream?
    private let captureQueue = DispatchQueue(label: "zap.scstream", qos: .userInteractive)
    private let ciContext = CIContext(options: nil)

    private var frames: [(Date, CVPixelBuffer)] = []
    private let bufferLock = NSLock()
    private let maxAge: TimeInterval = 10
    private let maxFrames = 80

    private(set) var isRunning = false

    func start() async throws {
        guard !isRunning else { return }
        PermissionChecker.requestScreenRecordingPermission()
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)

        // Honor the user's chosen quality preset and capture region.
        let (preset, region) = await MainActor.run {
            (AppSettings.shared.captureQuality, AppSettings.shared.captureRegion)
        }

        let filter: SCContentFilter
        let config = SCStreamConfiguration()
        config.minimumFrameInterval = CMTime(value: 1, timescale: 4)
        config.pixelFormat = kCVPixelFormatType_32BGRA as OSType
        config.showsCursor = true
        config.queueDepth = 8

        switch region {
        case .activeWindow:
            if let window = await Self.resolveActiveWindow(in: content) {
                filter = SCContentFilter(desktopIndependentWindow: window)
                let (w, h) = Self.scaledDimensions(
                    width: Int(window.frame.width),
                    height: Int(window.frame.height),
                    longestEdge: Int(preset.maxImageDimension)
                )
                config.width = w
                config.height = h
            } else {
                let display = try Self.pickDisplay(in: content, preferring: nil)
                filter = SCContentFilter(display: display, excludingWindows: [])
                let (w, h) = Self.scaledDimensions(width: display.width, height: display.height,
                                                   longestEdge: Int(preset.maxImageDimension))
                config.width = w
                config.height = h
            }

        case let .custom(rect, displayID):
            // Look up the SCDisplay matching the displayID the rect was drawn on,
            // and convert the rect from AppKit screen coords to that display's
            // local coords.
            let display = try Self.pickDisplay(in: content, preferring: displayID)
            filter = SCContentFilter(display: display, excludingWindows: [])
            let cropped = Self.localizedCustomRect(rect, on: display)
            config.sourceRect = cropped
            let (w, h) = Self.scaledDimensions(
                width: Int(cropped.width),
                height: Int(cropped.height),
                longestEdge: Int(preset.maxImageDimension)
            )
            config.width = w
            config.height = h

        case .fullScreen:
            let display = try Self.pickDisplay(in: content, preferring: nil)
            filter = SCContentFilter(display: display, excludingWindows: [])
            let (w, h) = Self.scaledDimensions(width: display.width, height: display.height,
                                               longestEdge: Int(preset.maxImageDimension))
            config.width = w
            config.height = h
        }

        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: captureQueue)
        try await stream.startCapture()
        self.stream = stream
        isRunning = true
    }

    /// Returns the `SCDisplay` matching `preferring` if present; otherwise the main display.
    private static func pickDisplay(in content: SCShareableContent, preferring displayID: CGDirectDisplayID?) throws -> SCDisplay {
        if let displayID, let exact = content.displays.first(where: { $0.displayID == displayID }) {
            return exact
        }
        if let main = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) {
            return main
        }
        if let any = content.displays.first {
            return any
        }
        throw NSError(domain: "Zap", code: 20, userInfo: [NSLocalizedDescriptionKey: "No display available"])
    }

    /// Compute output dimensions for the SCStream config.
    ///
    /// Two old bugs we're fixing here:
    /// 1. The previous code clamped `width` and `height` to a `(640, 360)`
    ///    floor *independently*, which broke the aspect ratio for any
    ///    region narrower than 640pt or shorter than 360pt (e.g. a custom
    ///    region drawn over a tall sidebar). The result was a stretched
    ///    bitmap where the LLM saw distorted UI.
    /// 2. When `width` / `height` were already smaller than `longestEdge`,
    ///    the floor still kicked in — so a 320×240 active window was
    ///    upscaled to 640×360 with the wrong aspect.
    ///
    /// Now: scale by the longest edge only, preserve aspect ratio, and
    /// only enforce a small absolute minimum (32×32) so SCStream doesn't
    /// reject pathological inputs.
    private static func scaledDimensions(width: Int, height: Int, longestEdge: Int) -> (Int, Int) {
        let maxEdge = max(width, height)
        guard maxEdge > 0, longestEdge > 0 else { return (32, 32) }
        // Never UPSCALE a small region just to hit `longestEdge` — that
        // wastes bandwidth and gives the model nothing extra. Only scale
        // down when the source is bigger than our budget.
        let scale = min(1.0, Double(longestEdge) / Double(maxEdge))
        let w = max(32, Int((Double(width) * scale).rounded()))
        let h = max(32, Int((Double(height) * scale).rounded()))
        return (w, h)
    }

    /// Convert a saved screen-coordinates rect into ScreenCaptureKit's
    /// display-local rectangle (origin top-left, in points), using the screen
    /// the rect was drawn on rather than blindly using the main display.
    static func localizedCustomRect(_ rect: CGRect, on display: SCDisplay) -> CGRect {
        let screen = NSScreen.screens.first(where: { screen in
            (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == display.displayID
        }) ?? NSScreen.main
        let displayFrame = screen?.frame ?? .zero

        // Flip y-axis from AppKit (bottom-left) to display-local (top-left).
        let localX = max(0, rect.origin.x - displayFrame.origin.x)
        let localY = max(0, displayFrame.maxY - rect.maxY)
        let localW = min(rect.width, CGFloat(display.width) - localX)
        let localH = min(rect.height, CGFloat(display.height) - localY)
        return CGRect(x: localX, y: localY, width: max(64, localW), height: max(64, localH))
    }

    @MainActor
    private static func resolveActiveWindow(in content: SCShareableContent) -> SCWindow? {
        guard let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
        let candidates = content.windows.filter {
            $0.owningApplication?.processID == frontPID && $0.isOnScreen && $0.frame.width > 100 && $0.frame.height > 100
        }
        // Prefer the window with focus; fall back to the largest visible window.
        return candidates.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
    }

    func stop(clearBuffer: Bool = true) async throws {
        guard let stream else {
            isRunning = false
            if clearBuffer {
                clearFrames()
            }
            return
        }

        defer {
            self.stream = nil
            isRunning = false
            if clearBuffer {
                clearFrames()
            }
        }
        try await stream.stopCapture()
    }

    func clearFrames() {
        bufferLock.lock()
        frames.removeAll()
        bufferLock.unlock()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        guard outputType == .screen, sampleBuffer.isValid else { return }
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        guard let copy = copyPixelBuffer(pb) else { return }
        let now = Date()
        bufferLock.lock()
        frames.append((now, copy))
        frames.removeAll { now.timeIntervalSince($0.0) > maxAge }
        while frames.count > maxFrames {
            frames.removeFirst()
        }
        bufferLock.unlock()
    }

    func keyframes(count: Int = 3) -> [CVPixelBuffer] {
        bufferLock.lock()
        let sorted = frames.sorted { $0.0 < $1.0 }
        bufferLock.unlock()
        guard !sorted.isEmpty else { return [] }
        return Self.sampleIndexes(total: sorted.count, count: count).map { sorted[$0].1 }
    }

    static func sampleIndexes(total: Int, count: Int) -> [Int] {
        guard total > 0, count > 0 else { return [] }
        if total <= count {
            return Array(0 ..< total)
        }
        return (0 ..< count).map { i in
            Int(round(Double(i) * Double(total - 1) / Double(count - 1)))
        }
    }

    private func copyPixelBuffer(_ pb: CVPixelBuffer) -> CVPixelBuffer? {
        let w = CVPixelBufferGetWidth(pb)
        let h = CVPixelBufferGetHeight(pb)
        var out: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey: w,
            kCVPixelBufferHeightKey: h,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
        ]
        CVPixelBufferCreate(kCFAllocatorDefault, w, h, kCVPixelFormatType_32BGRA, attrs as CFDictionary, &out)
        guard let out else { return nil }
        let img = CIImage(cvPixelBuffer: pb)
        ciContext.render(img, to: out)
        return out
    }

}
