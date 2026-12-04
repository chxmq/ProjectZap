import AppKit

/// Remembers WHICH one the user picked when detection was ambiguous — the
/// "ask once, never ask again" half of the numbered-badges fallback.
///
/// When a target (text, icon, or button) appears at several look-alike spots,
/// the resolver can't safely guess, so it shows numbered badges and the user
/// clicks the right one. We store that choice as a RELATIVE position inside the
/// target app's window (fractions 0–1), keyed by app + step. Next time the same
/// step is ambiguous we convert the remembered fraction back to a point on the
/// current window and auto-pick the nearest candidate — no question asked.
///
/// Position, not text, is the key: three buttons all labelled "Empty" have the
/// same label but different places, and "where you clicked last time" is what
/// actually disambiguates them. Layouts are stable per app/screen, so the
/// fraction transfers across window moves/resizes. Near-exact isn't required —
/// we only need the remembered point to fall closest to the right candidate.
final class PickMemory {
    static let shared = PickMemory()

    /// key "app|stepKey" → [x, y] relative point (0…1) within the window, then
    /// when it was learned (seconds since 1970; picks saved before have none).
    private var store: [String: [Double]] = [:]
    private let queue = DispatchQueue(label: "zap.pickmemory")
    private let fileURL: URL

    /// Past this many picks the oldest go, so the file can't grow forever.
    static let cap = 500

    init(folder: URL? = nil) {
        let dir = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ZapGuide", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("pick_memory.json")
        load()
    }

    private func key(app: String, stepKey: String) -> String {
        "\(app.lowercased())|\(stepKey.lowercased())"
    }

    /// Store the user's pick as a fraction of the window it landed in.
    func remember(app: String, stepKey: String, axPoint: CGPoint, window: CGRect) {
        guard !app.isEmpty, !stepKey.isEmpty, window.width > 1, window.height > 1 else { return }
        let rel = CGPoint(x: (axPoint.x - window.minX) / window.width,
                          y: (axPoint.y - window.minY) / window.height)
        // Ignore a point that fell outside the window (bad frame) — a wild
        // fraction would mislead the next recall.
        guard (-0.05...1.05).contains(rel.x), (-0.05...1.05).contains(rel.y) else { return }
        let k = key(app: app, stepKey: stepKey)
        queue.sync {
            store[k] = [rel.x, rel.y, Date().timeIntervalSince1970]
            let learned = { (v: [Double]) in v.count > 2 ? v[2] : 0 }
            for old in store.sorted(by: { learned($0.value) < learned($1.value) })
                .prefix(max(0, store.count - Self.cap)) { store[old.key] = nil }
            persist()
        }
        DebugLogger.log("PICKMEM", "remembered pick for '\(stepKey)' in \(app) at rel (\(String(format: "%.2f", rel.x)),\(String(format: "%.2f", rel.y)))")
    }

    /// The remembered pick as an ABSOLUTE AX point on the given window, or nil.
    func recall(app: String, stepKey: String, window: CGRect) -> CGPoint? {
        guard !app.isEmpty, !stepKey.isEmpty, window.width > 1, window.height > 1 else { return nil }
        guard let rel = queue.sync(execute: { store[key(app: app, stepKey: stepKey)] }) else { return nil }
        return CGPoint(x: window.minX + rel[0] * window.width,
                       y: window.minY + rel[1] * window.height)
    }

    // MARK: - Persistence

    private func persist() {
        if let data = try? JSONSerialization.data(withJSONObject: store) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        guard let dict = try? JSONSerialization.jsonObject(with: data) as? [String: [Double]] else {
            // Keep the unreadable file aside so the next save can't erase it.
            try? FileManager.default.moveItem(at: fileURL, to: fileURL.appendingPathExtension("bad-\(Int(Date().timeIntervalSince1970))"))
            return
        }
        store = dict.filter { $0.value.count >= 2 }
        DebugLogger.log("PICKMEM", "loaded \(store.count) remembered picks")
    }
}
