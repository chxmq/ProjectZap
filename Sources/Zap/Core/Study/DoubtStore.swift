import AppKit

struct Doubt: Codable, Identifiable, Equatable {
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
    var due = Date().addingTimeInterval(86_400)

    static let intervals: [Double] = [1, 3, 7]

    /// Spacing: 1, 3, then 7 days; a miss starts again.
    mutating func review(correct: Bool, now: Date = Date()) {
        step = correct ? min(step + 1, Self.intervals.count - 1) : 0
        due = now.addingTimeInterval(Self.intervals[step] * 86_400)
    }
}

@MainActor
final class DoubtStore: ObservableObject {
    @Published private(set) var doubts: [Doubt] = []
    let folder: URL
    private var file: URL { folder.appendingPathComponent("doubts.json") }

    init(folder: URL? = nil) {
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ZapStudy", isDirectory: true)
        try? FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
        guard let data = try? Data(contentsOf: file) else { return }
        if let saved = try? JSONDecoder().decode([Doubt].self, from: data) {
            doubts = saved
        } else {
            // Keep an unreadable log aside so the next save cannot erase it.
            try? FileManager.default.moveItem(at: file, to: self.folder.appendingPathComponent("doubts-unreadable-\(Int(Date().timeIntervalSince1970)).json"))
        }
    }

    func upsert(_ doubt: Doubt) {
        if let i = doubts.firstIndex(where: { $0.id == doubt.id }) { doubts[i] = doubt } else { doubts.insert(doubt, at: 0) }
        save()
    }

    func delete(_ doubt: Doubt) {
        doubts.removeAll { $0.id == doubt.id }
        if let name = doubt.imageFile { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
        save()
    }

    func image(for doubt: Doubt) -> NSImage? {
        doubt.imageFile.flatMap { NSImage(contentsOf: folder.appendingPathComponent($0)) }
    }

    /// Saves the region around the problem so it can be shown unmarked later.
    func saveCrop(of snapshot: StudySnapshot, around target: CGRect, id: UUID) -> (file: String, box: CGRect)? {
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
        guard let data = try? JSONEncoder().encode(doubts) else { return }
        try? data.write(to: file, options: .atomic)
    }
}
