import AppKit

/// Learn a task: box each step on the real screen and notice the click, then let the learner repeat it
/// without boxes (a text hint first, the box only if still stuck) and grade that for spaced revision.
@MainActor
final class TaskGuide: ObservableObject {
    enum Phase: Equatable { case idle, guiding, finished, practice, practiceDone }

    @Published var phase: Phase = .idle
    @Published var goal = ""
    @Published var instruction: String?
    @Published var steps: [String] = []
    @Published var hint: String?
    @Published var passed = false
    @Published var status: String?
    @Published var busy = false

    static let maxSteps = 15
    let study: StudySession
    private let tutor = StudyTutor()
    private let overlay = HighlightOverlay()
    private var target: CGRect?
    private var first: (shot: StudySnapshot, rect: CGRect)?
    private var topic = ""
    private var app = ""
    private var record: Doubt?
    private var hintTarget: CGRect?
    private var boxShown = false
    private var monitor: Any?
    private var settle: Task<Void, Never>?
    /// Bumped on reset so a late reply cannot land in a newer task.
    private var generation = 0

    init(study: StudySession) { self.study = study }

    func reset() {
        generation += 1
        stopWatching()
        overlay.hide()
        phase = .idle
        instruction = nil; hint = nil; status = nil
        steps = []; target = nil; first = nil; record = nil; topic = ""; app = ""
        hintTarget = nil; boxShown = false; passed = false; busy = false
    }

    // MARK: Guided

    /// Starts guiding toward a typed goal, or a spoken one in `audio`.
    func start(audio: Data? = nil) async {
        let typed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        guard audio != nil || !typed.isEmpty else { return }
        reset()
        goal = typed
        phase = .guiding
        watch()
        await next(audio: audio)
    }

    /// The learner did the step (Zap saw a click or Return, or they pressed Next).
    func advance() async {
        guard phase == .guiding, !busy else { return }
        if let instruction, steps.last != instruction { steps.append(instruction) }
        await next(audio: nil)
    }

    private func next(audio: Data?) async {
        let run = generation
        busy = true
        defer { if run == generation { busy = false } }
        overlay.hide()
        target = nil
        do {
            let shot = try await StudyCapture.capture()
            guard run == generation else { return }
            let step = try await tutor.guideStep(goal: goal, audio: audio, done: steps, snapshot: shot)
            guard run == generation else { return }
            if goal.isEmpty || audio != nil { goal = step.goal }
            if topic.isEmpty { topic = step.topic; app = shot.appName }
            if step.done || steps.count >= Self.maxSteps { finish(step.done ? step.instruction : "Stopped after \(Self.maxSteps) steps."); return }
            instruction = step.instruction
            target = Self.target(for: step, in: shot)
            if let target {
                overlay.show([target], on: shot, tint: .orange)
                if first == nil { first = (shot, target) }
                status = nil
            } else {
                status = "I can't point at this one. Look for it on screen."
            }
            study.cue("Glass")
            study.say(step.instruction)
        } catch {
            guard run == generation else { return }
            fail(error.localizedDescription)
        }
    }

    private func finish(_ message: String) {
        stopWatching()
        overlay.hide()
        instruction = nil
        status = message
        guard !steps.isEmpty else {
            phase = .idle
            study.say(message)
            return
        }
        phase = .finished
        var entry = Doubt(app: app, topic: topic.isEmpty ? goal : topic, question: goal, nudge: steps[0])
        entry.steps = steps
        entry.solved = true
        if let first, let crop = study.store.saveCrop(of: first.shot, around: first.rect, id: entry.id) {
            entry.imageFile = crop.file
            entry.box = crop.box
        }
        record = entry
        study.store.upsert(entry)
        study.cue("Hero")
        study.say(message, then: "Now try it yourself, without the boxes. Undo it first if you need to, then press Now you try.")
    }

    // MARK: Practice

    /// The learner repeats a learned task alone.
    func practice(_ task: Doubt? = nil) {
        let task = task ?? record
        reset()
        guard let task else { return }
        record = task
        goal = task.question
        phase = .practice
        status = "Do it yourself in \(task.app). Press Hint if you get stuck."
        study.say("Your turn. \(task.question). Press Hint if you get stuck, and I did it when you finish.")
    }

    /// First press for a step: the next action in words. Pressed again on the same step: the box as well.
    func showHint() async {
        guard phase == .practice, !busy else { return }
        let run = generation
        busy = true
        defer { if run == generation { busy = false } }
        overlay.hide()
        do {
            let shot = try await StudyCapture.capture()
            guard run == generation else { return }
            let step = try await tutor.guideStep(goal: goal, audio: nil, done: [], snapshot: shot)
            guard run == generation else { return }
            if step.done { hint = "It looks finished. Press I did it."; return }
            let rect = Self.target(for: step, in: shot)
            if Self.sameStep(step.instruction, rect, as: hint, hintTarget), let rect {
                overlay.show([rect], on: shot, tint: .orange)
                boxShown = true
            }
            hint = step.instruction
            hintTarget = rect
            study.say(step.instruction)
        } catch {
            if run == generation { fail(error.localizedDescription) }
        }
    }

    /// Checks the screen for the finished task and grades the practice for spaced revision.
    func checkDone() async {
        guard phase == .practice, !busy, var entry = record else { return }
        let run = generation
        busy = true
        defer { if run == generation { busy = false } }
        overlay.hide()
        do {
            let shot = try await StudyCapture.capture()
            guard run == generation else { return }
            let step = try await tutor.guideStep(goal: goal, audio: nil, done: entry.steps ?? [], snapshot: shot)
            guard run == generation else { return }
            guard step.done else {
                status = "Not finished yet. Keep going, or press Hint."
                study.cue("Basso")
                study.say(status ?? "")
                return
            }
            passed = Self.grade(boxShown: boxShown)
            entry.review(correct: passed)
            record = entry
            study.store.upsert(entry)
            phase = .practiceDone
            hint = nil
            status = passed ? "Done on your own. It comes back later for review." : "Done, with the box's help. It comes back tomorrow."
            study.cue("Hero")
            study.say(status ?? "")
        } catch {
            if run == generation { fail(error.localizedDescription) }
        }
    }

    // MARK: Watching the learner

    /// Listens (never blocks) for clicks and Return in other apps; Esc stops.
    private func watch() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .keyDown]) { [weak self] event in
            let click = event.type == .leftMouseDown
            let key = click ? 0 : event.keyCode
            let point = Self.topLeft(NSEvent.mouseLocation, primaryHeight: NSScreen.screens.first?.frame.maxY ?? 0)
            Task { @MainActor in self?.acted(click: click, key: key, at: point) }
        }
    }

    private func stopWatching() {
        settle?.cancel()
        settle = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func acted(click: Bool, key: UInt16, at point: CGPoint) {
        guard phase == .guiding else { return }
        if key == 53 { reset(); return } // Esc
        // Return, Enter and Tab finish a typing step; other keys are the typing itself.
        guard click || [36, 76, 48].contains(key), !busy else { return }
        if click, let target, Self.hit(point, target) { study.cue("Tink") }
        settle?.cancel()
        // Let the app react (a menu opening, a sheet sliding in) before looking again.
        settle = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            await self?.advance()
        }
    }

    private func fail(_ message: String) {
        status = message
        study.cue("Basso")
        study.say(message)
    }

    // MARK: Pure helpers

    /// A listed item when the model picked one; otherwise its own box, snapped to the real control under it.
    static func target(for step: GuideStep, in shot: StudySnapshot) -> CGRect? {
        guard step.confidence >= 0.3 else { return nil }
        if let id = step.item_ids.first, let item = shot.items.first(where: { $0.id == id }) { return item.rect }
        guard let box = step.box_2d.flatMap({ StudyTutor.rect(box: $0, display: shot.display) }) else { return nil }
        let frame = shot.pid.flatMap { AccessibilityReader.elementFrame(at: CGPoint(x: box.midX, y: box.midY), pid: $0) }
        return snap(frame, box: box)
    }

    /// Uses the control's exact frame unless it is a container much bigger than what the model meant.
    static func snap(_ frame: CGRect?, box: CGRect) -> CGRect {
        guard let frame, frame.width <= max(box.width * 3, 120), frame.height <= max(box.height * 3, 80) else { return box }
        return frame
    }

    static func hit(_ point: CGPoint, _ target: CGRect) -> Bool {
        target.insetBy(dx: -12, dy: -12).contains(point)
    }

    /// AppKit's bottom-left mouse location as a global top-left point, the space AX and the item rects use.
    nonisolated static func topLeft(_ p: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x: p.x, y: primaryHeight - p.y)
    }

    /// The learner is still on the step they were last hinted about.
    static func sameStep(_ instruction: String, _ rect: CGRect?, as hint: String?, _ hintRect: CGRect?) -> Bool {
        guard let hint else { return false }
        if let rect, let hintRect { return ScreenItems.overlap(rect, hintRect) > 0.5 }
        return instruction.lowercased() == hint.lowercased()
    }

    /// Finishing without ever needing the box counts as remembered.
    static func grade(boxShown: Bool) -> Bool { !boxShown }
}
