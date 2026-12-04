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
    /// Where the trace and events live. A test run gets its own folder: it must never wipe the app's trace.
    static let logFolder = NSClassFromString("XCTestCase") != nil
        ? FileManager.default.temporaryDirectory.appendingPathComponent("ZapTestLogs", isDirectory: true)
        : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Zap", isDirectory: true)

    static let logFileURL: URL = {
        let dir = logFolder
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("agent-debug.log")
        try? "=== Zap debug log — launched \(Date()) ===\n".write(to: url, atomically: false, encoding: .utf8)
        return url
    }()
    private static let fileLock = NSLock()
    /// Serial, so lines land in call order; keeps disk I/O off the main thread and the event tap.
    private static let writeQueue = DispatchQueue(label: "com.zap.app.debuglog", qos: .utility)
    private static let fileHandle: FileHandle? = {
        guard let h = try? FileHandle(forWritingTo: logFileURL) else { return nil }
        h.seekToEndOfFile()
        return h
    }()

    static func log(_ tag: String, _ message: String) {
        // Message is .private: the unified log is readable by any admin and kept in sysdiagnose.
        logger.log("[\(tag, privacy: .public)] \(message, privacy: .private)")

        let line = "\(timeFormatter.string(from: Date())) [\(tag)] \(message)"

        // Append to the on-disk trace (Release included — that's the point).
        writeQueue.async { fileHandle?.write((line + "\n").data(using: .utf8) ?? Data()) }

        #if DEBUG
        // Mirror to stderr for Xcode console runs; skipped in Release so
        // production builds don't pay for (or leak) per-line stderr writes.
        FileHandle.standardError.write("[Zap][\(tag)] \(message)\n".data(using: .utf8) ?? Data())
        #endif
    }

    /// Waits until every queued log() line is on disk.
    static func flush() { writeQueue.sync {} }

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
        if found { lastHitLayer = layer }
    }

    // MARK: - Events (cost and accuracy reports)

    /// One JSON object per line, kept across launches: model usage, step and task outcomes.
    /// Never screen text. Read by scripts/zap_report.py; the eval points it at its own file.
    static var eventsURL = logFolder.appendingPathComponent("events.jsonl")
    /// Groups one guide's events; set when a guide starts, cleared when it ends.
    static var runID = ""
    /// shortcut: global last-hit layer; upgrade to a Resolution.layer field if resolves ever overlap
    static var lastHitLayer = ""
    /// Past this, the first event of a launch moves events.jsonl to events.1.jsonl.
    static let eventsMaxBytes = 5 * 1024 * 1024
    private static var eventsSizeChecked = false

    /// Moves `url` to <name>.1.<ext> (replacing an older one) when it is over `limit` bytes.
    static func rotateIfLarge(_ url: URL, limit: Int) {
        let fm = FileManager.default
        guard let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > limit else { return }
        let old = url.deletingPathExtension().appendingPathExtension("1").appendingPathExtension(url.pathExtension)
        try? fm.removeItem(at: old)
        try? fm.moveItem(at: url, to: old)
    }

    /// Writes each crash/hang report as <ms>-<i>.json in `folder`, then keeps only the newest `keep` .json files.
    static func saveDiagnostics(_ reports: [Data], in folder: URL, keep: Int = 20, now: Date = Date()) {
        let fm = FileManager.default
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Int(now.timeIntervalSince1970 * 1000)
        for (i, data) in reports.enumerated() {
            try? data.write(to: folder.appendingPathComponent("\(stamp)-\(i).json"), options: .atomic)
        }
        let names = ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasSuffix(".json") }
            .sorted { $0.compare($1, options: .numeric) == .orderedAscending }  // numeric: "1000-9" before "1000-10"
        for name in names.dropLast(keep) { try? fm.removeItem(at: folder.appendingPathComponent(name)) }
    }

    static func event(_ type: String, _ fields: [String: Any]) {
        var obj = fields
        obj["type"] = type
        obj["t"] = Int(Date().timeIntervalSince1970)
        if obj["run"] == nil, !runID.isEmpty { obj["run"] = runID }
        guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) else { return }
        fileLock.lock(); defer { fileLock.unlock() }
        if !eventsSizeChecked {
            eventsSizeChecked = true
            rotateIfLarge(eventsURL, limit: eventsMaxBytes)
        }
        let fm = FileManager.default
        if !fm.fileExists(atPath: eventsURL.path) {
            try? fm.createDirectory(at: eventsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            fm.createFile(atPath: eventsURL.path, contents: nil)
        }
        guard let h = try? FileHandle(forWritingTo: eventsURL) else { return }
        h.seekToEndOfFile()
        h.write(data + Data("\n".utf8))
        try? h.close()
    }
}
