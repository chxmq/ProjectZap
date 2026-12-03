import Foundation
import CoreGraphics
import os

/// Central debug logging. Messages are emitted via the unified logging system
/// (os.Logger) under a dedicated subsystem so they survive on modern macOS,
/// where NSLog output from a GUI app is not reliably captured.
///
/// Stream them with:
///   log stream --predicate 'subsystem == "com.zap.app"' --level debug
/// or after the fact:
///   log show --predicate 'subsystem == "com.zap.app"' --last 5m --info --debug
final class DebugLogger {
    private static let logger = Logger(subsystem: "com.zap.app", category: "Guide")

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    /// Plain-text file sink: every line is appended to a log file so tools can
    /// read the trace DIRECTLY (no `log show`, no pasting a report). Truncated
    /// once per launch so each session's file stays small and relevant.
    /// Path: ~/Library/Logs/Zap/agent-debug.log
    static let logFileURL: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Zap", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("agent-debug.log")
        try? "=== Zap debug log — launched \(Date()) ===\n".write(to: url, atomically: false, encoding: .utf8)
        return url
    }()
    private static let fileLock = NSLock()
    private static let fileHandle: FileHandle? = {
        guard let h = try? FileHandle(forWritingTo: logFileURL) else { return nil }
        h.seekToEndOfFile()
        return h
    }()

    static func log(_ tag: String, _ message: String) {
        // .public so the dynamic values aren't redacted to <private>.
        logger.log("[\(tag, privacy: .public)] \(message, privacy: .public)")

        let line = "\(timeFormatter.string(from: Date())) [\(tag)] \(message)"

        // Append to the on-disk trace (Release included — that's the point).
        fileLock.lock()
        fileHandle?.write((line + "\n").data(using: .utf8) ?? Data())
        fileLock.unlock()

        #if DEBUG
        // Mirror to stderr for Xcode console runs; skipped in Release so
        // production builds don't pay for (or leak) per-line stderr writes.
        FileHandle.standardError.write("[Zap][\(tag)] \(message)\n".data(using: .utf8) ?? Data())
        #endif
    }

    /// Logs ONLY while a guide is running. For continuous observers
    /// (frontmost-app tracking) that would otherwise write an idle-time
    /// activity trail into the log — Zap should record nothing about what
    /// the user does between tasks.
    static func logDuringTask(_ tag: String, _ message: String) {
        let active = Thread.isMainThread
            ? MainActor.assumeIsolated { GuidanceEngine.shared.isRunning }
            : false
        guard active else { return }
        log(tag, message)
    }

    static func logCoordinate(_ tag: String, point: CGPoint, context: String) {
        log(tag, String(format: "point=(%.1f, %.1f) | %@", point.x, point.y, context))
    }

    static func logResolution(_ layer: String, found: Bool, point: CGPoint?, label: String?) {
        let p = point.map { String(format: "(%.1f, %.1f)", $0.x, $0.y) } ?? "nil"
        log("RESOLVE", "layer=\(layer) found=\(found) point=\(p) label=\(label ?? "-")")
    }
}
