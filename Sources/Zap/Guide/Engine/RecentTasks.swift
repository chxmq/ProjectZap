import Foundation

/// A short trail of the last few completed guides (with timestamps), handed to the
/// planner. This is what makes a voice follow-up like "now send this photo on
/// WhatsApp" remember that you just took a photo in Photo Booth.
/// Deliberately tiny: task phrasings only, never a transcript. Persisted to disk.
@MainActor
final class RecentTasks {
    static let shared = RecentTasks()

    struct RecentTask: Codable { var task: String; var at: Date }
    private var recentTasks: [RecentTask] = []
    private static let maxRecent = 5
    /// Only tasks finished within this window count as "just now" context, so an
    /// unrelated task an hour later isn't polluted by stale history.
    private static let recentWindow: TimeInterval = 15 * 60

    private let recentURL: URL

    init(folder: URL? = nil) {
        let dir = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ZapGuide", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        recentURL = dir.appendingPathComponent("recent_tasks.json")
        load()
    }

    /// Records a completed guide.
    func recordCompleted(task: String) {
        let clean = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }

        recentTasks.append(RecentTask(task: clean, at: Date()))
        if recentTasks.count > Self.maxRecent {
            recentTasks.removeFirst(recentTasks.count - Self.maxRecent)
        }
        persistRecent()
        DebugLogger.log("SESSION", "recent +task '\(clean)' (\(recentTasks.count) in trail)")
    }

    /// Compact summary for the planner: the tasks finished "just now", or "".
    func contextForPlan() -> String {
        let cutoff = Date().addingTimeInterval(-Self.recentWindow)
        let fresh = recentTasks.filter { $0.at >= cutoff }
        guard !fresh.isEmpty else { return "" }
        var lines = ["The user just completed these tasks, most recent last (a follow-up like \"this photo\" / \"it\" refers to the result of the most recent one):"]
        for (i, t) in fresh.enumerated() { lines.append("\(i + 1). \(t.task)") }
        return lines.joined(separator: "\n")
    }

    func clear() {
        recentTasks = []
        persistRecent()
    }

    // MARK: - Persistence

    private func persistRecent() {
        if let data = try? JSONEncoder().encode(recentTasks) {
            try? data.write(to: recentURL, options: .atomic)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: recentURL) else { return }
        guard let recents = try? JSONDecoder().decode([RecentTask].self, from: data) else {
            // Keep the unreadable file aside so the next save can't erase it.
            try? FileManager.default.moveItem(at: recentURL, to: recentURL.appendingPathExtension("bad-\(Int(Date().timeIntervalSince1970))"))
            return
        }
        recentTasks = recents
    }
}
