import AppKit
import ApplicationServices

/// The one place Zap is used: what the notch panel shows and where a request goes.
/// Questions go to the screen tutor (StudySession), tasks to the guide engine.
@MainActor
final class ZapNotch: ObservableObject {
    static let shared = ZapNotch()

    enum Page: Equatable { case home, history, saved(UUID) }

    @Published var text = ""
    @Published var page: Page = .home
    @Published private(set) var listening = false
    @Published private(set) var planning = false

    let study = StudySession()

    private init() {}

    /// Opens the panel, ready to type.
    func open(_ page: Page = .home) {
        self.page = page
        WayloModule.showGuide()
    }

    func submit(_ raw: String? = nil) async {
        let line = (raw ?? text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else { return }
        text = ""
        page = .home
        switch ZapIntent.classify(line) {
        case .task: await guide(line)
        case .ask: await ask(line)
        }
    }

    func ask(_ question: String) async {
        study.reset()
        study.doubt = question
        await study.ask()
    }

    func guide(_ task: String) async {
        study.reset()
        planning = true
        defer { planning = false }
        await WayloModule.guide(task: task)
    }

    /// Back to the empty field, clearing any answer and its ring on screen.
    func clear() {
        study.reset()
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
                if self.study.diagnosis != nil {
                    self.study.replyText = said
                    await self.study.sendReply()
                } else {
                    await self.submit(said)
                }
            }
        }
    }

    /// History is the doubt log: questions asked and tasks walked, newest first.
    var history: [Doubt] { study.store.doubts.sorted { $0.date > $1.date } }

    func entry(_ id: UUID) -> Doubt? { study.store.doubts.first { $0.id == id } }

    func reopen(_ entry: Doubt) async {
        if entry.steps != nil { await guide(entry.question) } else { page = .saved(entry.id) }
    }

    var missingPermissions: [String] {
        var missing: [String] = []
        if !ScreenRecordingPermission.isGranted { missing.append("Screen Recording") }
        if !AXIsProcessTrusted() { missing.append("Accessibility") }
        return missing
    }

    static func runs(_ entry: Doubt) -> Int { LearnerProgress.completions(of: entry.question) }

    static func ago(_ date: Date, now: Date = Date()) -> String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f.localizedString(for: date, relativeTo: now)
    }
}
