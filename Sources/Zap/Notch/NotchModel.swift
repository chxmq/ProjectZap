import AppKit
import ApplicationServices

/// The one place Zap is used: what the notch panel shows and where a request goes.
/// Questions go to the screen tutor (AnswerSession), tasks to the guide engine.
@MainActor
final class NotchModel: ObservableObject {
    static let shared = NotchModel()

    enum Page: Equatable { case home, history, saved(UUID) }

    @Published var text = ""
    @Published var page: Page = .home
    @Published private(set) var listening = false
    @Published private(set) var planning = false

    let session = AnswerSession()

    private init() {
        NotificationCenter.default.addObserver(forName: .zapGuideFinished, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.recordGuide(note) }
        }
    }

    /// A finished guide joins History; a try-first run is graded (no pointing needed means remembered).
    private func recordGuide(_ note: Notification) {
        guard let info = note.userInfo, let task = info["task"] as? String,
              let steps = info["steps"] as? [String], !steps.isEmpty else { return }
        let tested = (info["fade"] as? String) == GuideFade.tryFirst.rawValue
        let helped = (info["helped"] as? Bool) ?? true
        let key = GuideMemory.taskKey(task)
        if var entry = session.store.entries.first(where: { $0.steps != nil && GuideMemory.taskKey($0.question) == key }) {
            entry.steps = steps
            if tested { entry.review(correct: !helped) }
            session.store.upsert(entry)
        } else {
            var entry = HistoryEntry(app: (info["app"] as? String) ?? "", topic: task, question: task, nudge: steps[0])
            entry.steps = steps
            entry.solved = true
            session.store.upsert(entry)
        }
    }

    /// Opens the panel, ready to type.
    func open(_ page: Page = .home) {
        self.page = page
        NotchController.shared.summon()
    }

    func submit(_ raw: String? = nil) async {
        let line = (raw ?? text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        text = ""
        page = .home
        switch RequestKind.classify(line) {
        case .task: await guide(line)
        case .ask: await ask(line)
        }
    }

    func ask(_ question: String) async {
        session.reset()
        session.question = question
        await session.ask()
    }

    func guide(_ task: String) async {
        session.reset()
        planning = true
        defer { planning = false }
        await GuideModule.guide(task: task)
    }

    /// Back to the empty field, clearing any answer and its ring on screen.
    func clear() {
        session.reset()
        text = ""
        page = .home
    }

    func toggleListening() {
        if listening {
            MicHandler.shared.stopListening()
            listening = false
            return
        }
        listening = true
        MicHandler.shared.listen { [weak self] transcript in
            Task { @MainActor in
                guard let self, self.listening else { return }
                self.listening = false
                let said = (transcript ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if said.isEmpty { return }
                // A follow-up while an answer is open continues that thread.
                if self.session.diagnosis != nil {
                    self.session.replyText = said
                    await self.session.sendReply()
                } else {
                    await self.submit(said)
                }
            }
        }
    }

    /// History: questions asked and tasks walked, newest first.
    var history: [HistoryEntry] { session.store.entries.sorted { $0.date > $1.date } }

    func entry(_ id: UUID) -> HistoryEntry? { session.store.entries.first { $0.id == id } }

    func reopen(_ entry: HistoryEntry) async {
        if entry.steps != nil { await guide(entry.question) } else { page = .saved(entry.id) }
    }

    var missingPermissions: [String] {
        var missing: [String] = []
        if !ScreenRecordingPermission.isGranted { missing.append("Screen Recording") }
        if !AXIsProcessTrusted() { missing.append("Accessibility") }
        return missing
    }

    static func runs(_ entry: HistoryEntry) -> Int { LearnerProgress.completions(of: entry.question) }

    static func ago(_ date: Date, now: Date = Date()) -> String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f.localizedString(for: date, relativeTo: now)
    }
}
