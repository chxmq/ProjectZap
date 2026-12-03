import AppKit
import ScreenCaptureKit

struct StudySnapshot {
    let image: CGImage
    let screen: NSScreen
    /// Display bounds in global top-left points.
    let display: CGRect
    let items: [ScreenItem]
    let appName: String
    /// The app under the panel, for hit-testing its controls.
    var pid: pid_t? = nil
}

@MainActor
enum StudyCapture {
    /// Captures the display under the pointer at full pixel resolution,
    /// leaving Zap's own windows out, and lists what can be pointed at.
    static func capture() async throws -> StudySnapshot {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { throw StudyError("No screen found.") }
        let displayID = CGDirectDisplayID(truncating: number)
        // Read the front app and its controls before anything of ours changes focus.
        let front = NSWorkspace.shared.frontmostApplication
        let appName = front?.localizedName ?? "Unknown app"
        let controls = AccessibilityReader.collectInteractableElements(on: screen, maxCount: 60)

        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw StudyError("Screen is not capturable. Check Screen Recording permission.")
        }
        let own = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display: display, excludingApplications: own, exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.width = Int(CGFloat(display.width) * screen.backingScaleFactor)
        config.height = Int(CGFloat(display.height) * screen.backingScaleFactor)
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

        let bounds = CGDisplayBounds(displayID)
        let lines = try await OCRService().recognizeLines(in: image)
        let items = ScreenItems.build(
            ocr: lines.map { ($0.text, ScreenItems.globalRect(visionBox: $0.box, display: bounds)) },
            controls: controls.map { ($0.label, $0.screenFrame) },
            display: bounds)
        return StudySnapshot(image: image, screen: screen, display: bounds, items: items, appName: appName, pid: front?.processIdentifier)
    }
}

struct StudyError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}
