import AppKit
import ApplicationServices
import Combine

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
    /// Height of the notch the open panel hangs from; 0 where DNK floats it (no notch).
    @Published var notchHeight: CGFloat = 0

    let session = AnswerSession()

    private var historyChanges: AnyCancellable?

    private init() {
        NotificationCenter.default.addObserver(forName: .zapGuideStarted, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.recordGuide(note, finished: false) }
        }
        NotificationCenter.default.addObserver(forName: .zapGuideFinished, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.recordGuide(note, finished: true) }
        }
        NotificationCenter.default.addObserver(forName: .zapGuideStopped, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.recordGuide(note, finished: false) }
        }
        // History and Recent read the store through this model, so its changes must redraw them.
        historyChanges = session.store.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
    }

    /// While a guide plans: the answer it was started from and the task asked, so the guide takes its place in History.
    private var guideOrigin: (entry: UUID, task: String)?

    /// A guide joins History when it starts and is updated when it ends.
    private func recordGuide(_ note: Notification, finished: Bool) {
        guard let info = note.userInfo, let task = info["task"] as? String,
              let steps = info["steps"] as? [String], !steps.isEmpty else { return }
        // The task check skips the stop of a guide this one replaced, which is posted while it plans.
        let origin = guideOrigin.flatMap { GuideMemory.taskKey($0.task) == GuideMemory.taskKey(task) ? $0.entry : nil }
        session.store.recordGuide(task: task, app: (info["app"] as? String) ?? "", steps: steps, from: origin,
                                  finished: finished, log: info["log"] as? [String], outcome: info["outcome"] as? String)
    }

    /// A line Zap once put in an overhead banner, now shown in the notch.
    @Published private(set) var status: NotchStatus?
    private var statusExpiry: Task<Void, Never>?

    func showStatus(_ text: String, autoDismissAfter seconds: TimeInterval? = nil) {
        let engine = GuidanceEngine.shared
        statusExpiry?.cancel()
        status = NotchStatus(text, guideRunning: engine.isRunning, currentInstruction: engine.currentInstruction)
        guard let seconds, status != nil else { return }
        statusExpiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { self?.status = nil }
        }
    }

    func clearStatus() {
        statusExpiry?.cancel()
        if status != nil { status = nil }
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
        // Mid-guide, whatever the learner types or says corrects the guide; it is not a new request.
        if GuidanceEngine.shared.isRunning {
            GuidanceEngine.shared.applyVoiceCorrection(line)
            return
        }
        page = .home
        // The answer to Zap's question ("Which app?") completes that request; it is not a new one.
        if let answered = GuideModule.answeringPending(line) { return await guide(answered) }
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

    /// `origin` is the answer the guide replaces in History: only "Show me on screen" passes one.
    func guide(_ task: String, from origin: UUID? = nil) async {
        // A typed and a spoken task can both arrive mid-plan; a second plan call costs money and replaces the first.
        guard !planning else { return NSLog("[Zap] guide: already planning, ignoring “%@”", task) }
        session.reset()
        planning = true
        // Set before planning: the start notification is recorded inside GuideModule.guide. Cleared after,
        // so a plan that never started cannot hand this answer to a later guide.
        guideOrigin = origin.map { ($0, task) }
        defer { planning = false; guideOrigin = nil; planTask = nil }
        let plan = Task { await GuideModule.guide(task: task) }
        planTask = plan
        await plan.value
    }

    /// The plan in flight, held so Esc can cancel it.
    private var planTask: Task<Void, Never>?

    /// Esc while planning: stops the plan (and its paid model call); GuideModule.guide then ends quietly.
    func cancelPlanning() { planTask?.cancel() }

    /// Back to the empty field, clearing any answer and its ring on screen.
    func clear() {
        session.reset()
        text = ""
        page = .home
    }

    /// The mic button and ⌃⌥⌘L: tap to talk; tap again, or go quiet, to send.
    /// MicHandler answers every capture exactly once, so `listening` always resets
    /// (push-to-talk taking the mic ends this one as `.cancelled`).
    func toggleListening() {
        if listening { return MicHandler.shared.stop() }
        listening = true
        session.status = nil
        MicHandler.shared.listen { [weak self] outcome in
            guard let self else { return }
            self.listening = false
            switch outcome {
            case .heard(let said):
                Task {
                    // A follow-up while an answer is open continues that thread; mid-guide, submit corrects the guide.
                    if !GuidanceEngine.shared.isRunning, self.session.diagnosis != nil {
                        self.session.replyText = said
                        await self.session.sendReply()
                    } else {
                        await self.submit(said)
                    }
                }
            case .failed(let why): self.session.status = why
            case .cancelled: break
            }
        }
    }

    /// History: questions asked and tasks walked, newest first.
    var history: [HistoryEntry] { HistoryStore.deduped(session.store.entries).sorted { $0.date > $1.date } }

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

    private static let agoFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f
    }()

    static func ago(_ date: Date, now: Date = Date()) -> String {
        agoFormatter.localizedString(for: date, relativeTo: now)
    }
}
