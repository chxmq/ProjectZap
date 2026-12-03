import AppKit

struct HistoryEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var date = Date()
    var app: String
    var topic: String
    var question: String
    var nudge: String
    var rung = 1
    var solved = false
    var imageFile: String?
    /// Where the problem is inside the saved crop, normalized, top-left origin.
    var box: CGRect?
    var step = 0
    /// Set for a guided task: the actions it took, in order.
    var steps: [String]?
    var due = Date().addingTimeInterval(86_400)

    static let intervals: [Double] = [1, 3, 7]

    /// Spacing: 1, 3, then 7 days; a miss starts again.
    mutating func review(correct: Bool, now: Date = Date()) {
        step = correct ? min(step + 1, Self.intervals.count - 1) : 0
        due = now.addingTimeInterval(Self.intervals[step] * 86_400)
    }
}

@MainActor
final class HistoryStore: ObservableObject {
    @Published private(set) var entries: [HistoryEntry] = []
    let folder: URL
    private var file: URL { folder.appendingPathComponent("doubts.json") }

    init(folder: URL? = nil) {
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ZapStudy", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        guard let data = try? Data(contentsOf: file) else { return }
        if let saved = try? JSONDecoder().decode([HistoryEntry].self, from: data) {
            entries = saved
        } else {
            // Keep an unreadable log aside so the next save cannot erase it.
            try? FileManager.default.moveItem(at: file, to: self.folder.appendingPathComponent("doubts-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
        }
    }

    /// Recent distinct topics, so the tutor can reuse a name instead of rewording it.
    var recentTopics: [String] {
        var seen = Set<String>()
        return Array(entries.map(\.topic).filter { seen.insert($0.lowercased()).inserted }.prefix(30))
    }

    func upsert(_ doubt: HistoryEntry) {
        if let i = entries.firstIndex(where: { $0.id == doubt.id }) { entries[i] = doubt } else { entries.insert(doubt, at: 0) }
        save()
    }

    /// A guide keeps one entry per task: it updates the task's earlier entry, or takes over the answer
    /// it was started from ("Show me on screen"), so one request never leaves two entries. Called when
    /// the guide starts (so a stopped guide still shows) and again when it finishes.
    func recordGuide(task: String, app: String, steps: [String], from answer: UUID?, tested: Bool, helped: Bool,
                     finished: Bool = true) {
        guard let first = steps.first else { return }
        let key = GuideMemory.taskKey(task)
        let origin = entries.first { $0.id == answer && $0.steps == nil }
        if var entry = entries.first(where: { $0.steps != nil && GuideMemory.taskKey($0.question) == key }) {
            entry.steps = steps
            // Doing a task again brings it back to the top.
            if !finished { entry.date = Date() }
            if finished { entry.solved = true }
            if tested { entry.review(correct: !helped) }
            if let origin { delete(origin) }
            upsert(entry)
        } else {
            var entry = origin ?? HistoryEntry(app: app, topic: task, question: task, nudge: first)
            entry.question = task
            entry.steps = steps
            entry.date = Date()
            entry.solved = finished
            upsert(entry)
        }
    }

    /// Hides an answer that a walked task with the same request already covers (entries saved
    /// before guides took over their answer).
    nonisolated static func deduped(_ entries: [HistoryEntry]) -> [HistoryEntry] {
        let walked = Set(entries.filter { $0.steps != nil }.map { GuideMemory.taskKey($0.question) })
        return entries.filter { $0.steps != nil || !walked.contains(GuideMemory.taskKey($0.question)) }
    }

    func delete(_ doubt: HistoryEntry) {
        entries.removeAll { $0.id == doubt.id }
        if let name = doubt.imageFile { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
        save()
    }

    /// Saves the region around the problem as a PNG beside the history file.
    func saveCrop(of snapshot: ScreenSnapshot, around target: CGRect, id: UUID) -> (file: String, box: CGRect)? {
        let display = snapshot.display
        let area = Self.cropArea(around: target, in: display)
        let scale = CGFloat(snapshot.image.width) / display.width
        let pixels = CGRect(x: (area.minX - display.minX) * scale, y: (area.minY - display.minY) * scale,
                            width: area.width * scale, height: area.height * scale)
        guard let crop = snapshot.image.cropping(to: pixels),
              let png = NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:]) else { return nil }
        let name = "\(id.uuidString).png"
        guard (try? png.write(to: folder.appendingPathComponent(name), options: .atomic)) != nil else { return nil }
        return (name, CGRect(x: (target.minX - area.minX) / area.width, y: (target.minY - area.minY) / area.height,
                             width: target.width / area.width, height: target.height / area.height))
    }

    nonisolated static func cropArea(around target: CGRect, in display: CGRect) -> CGRect {
        let size = CGSize(width: min(display.width, max(760, target.width + 200)),
                          height: min(display.height, max(420, target.height + 200)))
        let x = min(max(target.midX - size.width / 2, display.minX), display.maxX - size.width)
        let y = min(max(target.midY - size.height / 2, display.minY), display.maxY - size.height)
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
