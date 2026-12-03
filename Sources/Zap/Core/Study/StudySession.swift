import AppKit
import AVFoundation

/// State for one doubt, from capture to a checked fix.
@MainActor
final class StudySession: ObservableObject {
    enum Phase: Equatable { case ready, reading, thinking, hinting }

    @Published var phase: Phase = .ready
    @Published var doubt = ""
    @Published var diagnosis: Diagnosis?
    @Published var thread: [Turn] = []
    @Published var replyText = ""
    @Published var status: String?
    @Published var solved = false
    @Published var recording = false
    @Published var busy = false
    @Published var speak = UserDefaults.standard.object(forKey: "zap.study.speak") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(speak, forKey: "zap.study.speak")
            if !speak { voice.stopSpeaking(at: .immediate) }
        }
    }

    let store = DoubtStore()
    private let tutor = StudyTutor()
    private let recorder = AudioRecorder()
    private let voice = AVSpeechSynthesizer()
    private let overlay = HighlightOverlay()
    private var record: Doubt?
    /// Bumped on reset so a late reply cannot land in a newer doubt.
    private var generation = 0

    func reset() {
        generation += 1
        overlay.hide()
        voice.stopSpeaking(at: .immediate)
        if recording { _ = recorder.stop(); recording = false }
        phase = .ready
        doubt = ""
        diagnosis = nil; status = nil
        thread = []; replyText = ""
        record = nil
        solved = false; busy = false
    }

    /// Starts or stops the mic. The recording goes to `onAudio` when given (a spoken task), else it is asked as a doubt.
    func toggleRecording(onAudio: ((Data?) async -> Void)? = nil) {
        if recording {
            recording = false
            guard let url = recorder.stop() else { return }
            cue("Pop")
            let audio = try? Data(contentsOf: url)
            try? FileManager.default.removeItem(at: url)
            Task { if let onAudio { await onAudio(audio) } else { await ask(audio: audio) } }
        } else {
            Task {
                guard await AVCaptureDevice.requestAccess(for: .audio) else {
                    fail("Allow the microphone in System Settings, or type your doubt.")
                    return
                }
                overlay.hide()
                // Silence the tutor first, or the microphone records it.
                voice.stopSpeaking(at: .immediate)
                cue("Tink")
                do { try recorder.start(); recording = true; status = "Listening… click the mic to finish." }
                catch { fail(error.localizedDescription) }
            }
        }
    }

    func ask(audio: Data? = nil) async {
        guard !busy else { return }
        let typed = doubt
        if audio == nil, Self.isGreeting(typed) {
            reset()
            status = Self.greetingReply
            say(Self.greetingReply)
            return
        }
        let run = generation
        busy = true
        defer { if run == generation { busy = false } }
        overlay.hide()
        phase = .reading
        status = nil; solved = false; diagnosis = nil
        thread = []; replyText = ""
        do {
            let shot = try await StudyCapture.capture()
            guard run == generation else { return }
            phase = .thinking
            let found = try await tutor.diagnose(snapshot: shot, doubt: typed, audio: audio, knownTopics: store.recentTopics)
            guard run == generation else { return }
            // A leftover question would be re-sent, and would override the next spoken one.
            doubt = ""
            if found.topic.lowercased() == "greeting" {
                phase = .ready
                status = found.nudge
                say(found.nudge)
                return
            }
            diagnosis = found
            phase = .hinting
            let rects = rects(for: found.item_ids, in: shot)
            var entry = Doubt(app: shot.appName, topic: found.topic, question: found.question, nudge: found.nudge)
            // Below this the box is a guess, so say so instead of pointing.
            if found.confidence < 0.4 || rects.isEmpty {
                status = "Nothing to point at on screen. If the hint misses, add a few words and ask again."
            } else {
                overlay.show(rects, on: shot, tint: .orange)
                let union = rects.dropFirst().reduce(rects[0]) { $0.union($1) }
                if let crop = store.saveCrop(of: shot, around: union, id: entry.id) {
                    entry.imageFile = crop.file
                    entry.box = crop.box
                }
            }
            record = entry
            store.upsert(entry)
            cue("Glass")
            say(found.nudge, then: Self.nextStep(solved: false, boxed: entry.box != nil, direct: found.direct == true))
        } catch {
            guard run == generation else { return }
            phase = .ready
            fail(error.localizedDescription)
        }
    }

    /// One chat turn: looks at the screen again, so it can check an attempt and move the highlight.
    func sendReply() async {
        let message = replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !message.isEmpty, let diagnosis else { return }
        if Self.isGreeting(message) {
            overlay.hide()
            thread.append(Turn(student: message, tutor: Self.greetingReply))
            replyText = ""
            say(Self.greetingReply)
            return
        }
        let run = generation
        busy = true
        defer { if run == generation { busy = false } }
        overlay.hide()
        status = nil
        do {
            let shot = try await StudyCapture.capture()
            guard run == generation else { return }
            let answer = try await tutor.reply(to: message, diagnosis: diagnosis, thread: thread, snapshot: shot)
            guard run == generation else { return }
            let justSolved = answer.solved && !solved
            let found = rects(for: answer.item_ids, in: shot)
            thread.append(Turn(student: message, tutor: answer.reply))
            replyText = ""
            solved = solved || answer.solved
            if !answer.solved { overlay.show(found, on: shot, tint: .orange) }
            if var entry = record {
                entry.solved = solved
                if answer.gave_answer { entry.rung = StudyTutor.Rung.solution.rawValue }
                record = entry
                store.upsert(entry)
            }
            cue(justSolved ? "Hero" : "Glass")
            say(answer.reply, then: Self.nextStep(solved: solved, boxed: !answer.solved && !found.isEmpty))
        } catch {
            if run == generation { fail(error.localizedDescription) }
        }
    }

    private func rects(for ids: [Int], in shot: StudySnapshot) -> [CGRect] {
        ids.prefix(3).compactMap { id in shot.items.first { $0.id == id }?.rect }
    }

    static let greetingReply = "Hi! What do you want to learn?"

    /// A bare hello is answered locally: no screenshot is sent and no old doubt comes back.
    nonisolated static func isGreeting(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        guard let first = words.first, words.count <= 3,
              ["hi", "hii", "hiii", "hello", "hey", "heya", "yo", "hola", "namaste"].contains(first) else { return false }
        return words.dropFirst().allSatisfy { ["there", "zap", "bro", "man", "dude"].contains($0) }
    }

    /// The spoken instruction that follows a reply.
    nonisolated static func nextStep(solved: Bool, boxed: Bool, direct: Bool = false) -> String {
        if solved { return "Well done. Press Next doubt when you are ready." }
        return (boxed ? "Look at the orange box. " : "") + (direct ? "Ask in the chat if you get stuck." : "Try it, then type check it in the chat.")
    }

    private func fail(_ message: String) {
        status = message
        cue("Basso")
        say(message)
    }

    func cue(_ sound: String) {
        if speak { NSSound(named: sound)?.play() }
    }

    func say(_ text: String, then instruction: String? = nil) {
        guard speak else { return }
        voice.stopSpeaking(at: .immediate)
        utter(text, language: ContextPipeline.detectLanguageFromText(text, fallback: "en-IN"))
        // Instructions are English, so they get the English voice even after a Hindi or Kannada reply.
        if let instruction { utter(instruction, language: "en-IN") }
    }

    private func utter(_ text: String, language: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language) ?? AVSpeechSynthesisVoice(language: "en-IN")
        voice.speak(utterance)
    }
}
