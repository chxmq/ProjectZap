import AppKit
import AVFoundation

/// One question about the screen: read it, answer it, ring what it is about, and take follow-ups.
@MainActor
final class AnswerSession: ObservableObject {
    enum Phase: Equatable { case ready, reading, thinking, hinting }

    @Published var phase: Phase = .ready
    @Published var question = ""
    @Published var diagnosis: ScreenAnswer?
    @Published var thread: [Turn] = []
    @Published var replyText = ""
    @Published var status: String?
    @Published var solved = false
    /// The answer is marked on the learner's screen right now.
    @Published private(set) var ringed = false
    @Published var busy = false
    private var speak: Bool { OverlayPreferences.speak }

    let store = HistoryStore()
    private let tutor = AnswerTutor()
    private let voice = AVSpeechSynthesizer()
    private let overlay = HighlightOverlay()
    private var record: HistoryEntry?
    /// The History entry of the answer on screen, so a guide started from it can take its place.
    var recordID: UUID? { record?.id }
    /// Bumped on reset so a late reply cannot land in a newer question.
    private var generation = 0

    func reset() {
        generation += 1
        overlay.hide()
        voice.stopSpeaking(at: .immediate)
        Speaker.shared.stop()
        phase = .ready
        question = ""
        diagnosis = nil; status = nil; ringed = false
        thread = []; replyText = ""
        record = nil
        solved = false; busy = false
    }

    func ask() async {
        guard !busy else { return }
        let typed = question
        if Self.isGreeting(typed) {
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
            let shot = try await AnswerCapture.capture()
            guard run == generation else { return }
            phase = .thinking
            let found = try await tutor.diagnose(snapshot: shot, doubt: typed, knownTopics: store.recentTopics)
            guard run == generation else { return }
            // A leftover question would be re-sent, and would override the next spoken one.
            question = ""
            if found.topic.lowercased() == "greeting" {
                phase = .ready
                status = found.nudge
                say(found.nudge)
                return
            }
            diagnosis = found
            phase = .hinting
            let rects = rects(for: found.item_ids, in: shot)
            var entry = HistoryEntry(app: shot.appName, topic: found.topic, question: found.question, nudge: found.nudge)
            // Below this the box is a guess, so say so instead of pointing.
            if found.confidence < 0.4 || rects.isEmpty {
                status = "Nothing to point at on screen. If the hint misses, add a few words and ask again."
            } else {
                overlay.show(rects)
                ringed = true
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
            let shot = try await AnswerCapture.capture()
            guard run == generation else { return }
            let answer = try await tutor.reply(to: message, diagnosis: diagnosis, thread: thread, snapshot: shot)
            guard run == generation else { return }
            let justSolved = answer.solved && !solved
            let found = rects(for: answer.item_ids, in: shot)
            thread.append(Turn(student: message, tutor: answer.reply))
            replyText = ""
            solved = solved || answer.solved
            if !answer.solved { overlay.show(found) }
            ringed = !answer.solved && !found.isEmpty
            if var entry = record {
                entry.solved = solved
                entry.thread = thread.flatMap { ["You: \($0.student)", "Zap: \($0.tutor)"] }
                if answer.gave_answer { entry.rung = AnswerTutor.Rung.solution.rawValue }
                record = entry
                store.upsert(entry)
            }
            cue(justSolved ? "Hero" : "Glass")
            say(answer.reply, then: Self.nextStep(solved: solved, boxed: !answer.solved && !found.isEmpty))
        } catch {
            if run == generation { fail(error.localizedDescription) }
        }
    }

    private func rects(for ids: [Int], in shot: ScreenSnapshot) -> [CGRect] {
        ids.prefix(3).compactMap { id in shot.items.first { $0.id == id }?.rect }
    }

    static let greetingReply = "Hi! What do you want to learn?"

    /// A bare hello is answered locally: no screenshot is sent and no old question comes back.
    nonisolated static func isGreeting(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        guard let first = words.first, words.count <= 3,
              ["hi", "hii", "hiii", "hello", "hey", "heya", "yo", "hola", "namaste"].contains(first) else { return false }
        return words.dropFirst().allSatisfy { ["there", "zap", "bro", "man", "dude"].contains($0) }
    }

    /// The spoken instruction that follows a reply.
    nonisolated static func nextStep(solved: Bool, boxed: Bool, direct: Bool = false) -> String {
        if solved { return "Well done." }
        return (boxed ? "Look at the highlighted part. " : "") + (direct ? "Ask a follow-up if you get stuck." : "Try it, then ask me to check it.")
    }

    private func fail(_ message: String) {
        status = message
        cue("Basso")
        say(message)
    }

    func cue(_ sound: String) {
        if speak { NSSound(named: sound)?.play() }
    }

    func stopSpeaking() { voice.stopSpeaking(at: .immediate) }

    func say(_ text: String, then instruction: String? = nil) {
        guard speak else { return }
        voice.stopSpeaking(at: .immediate)
        Speaker.shared.stop()
        let language = Self.speechLanguage(for: text)
        // With Kokoro picked, English replies go through Speaker; Hindi or Kannada keep the Apple voices below.
        if OverlayPreferences.useKokoro(), language.hasPrefix("en") {
            Speaker.shared.speak([text, instruction].compactMap { $0 }.joined(separator: " "), language: language)
            return
        }
        utter(text, language: language)
        // Instructions are English, so they get the English voice even after a Hindi or Kannada reply.
        if let instruction { utter(instruction, language: "en-IN") }
    }

    /// The voice to read a reply in, from the script it is written in; English when unsure.
    nonisolated static func speechLanguage(for text: String) -> String {
        let scripts: [(ClosedRange<UInt32>, String)] = [
            (0x0900...0x097F, "hi-IN"), (0x0980...0x09FF, "bn-IN"), (0x0B80...0x0BFF, "ta-IN"),
            (0x0C00...0x0C7F, "te-IN"), (0x0A80...0x0AFF, "gu-IN"), (0x0C80...0x0CFF, "kn-IN"),
            (0x0D00...0x0D7F, "ml-IN"), (0x0A00...0x0A7F, "pa-IN"),
        ]
        let letters = text.unicodeScalars.filter { $0.properties.isAlphabetic }
        guard letters.count > 3 else { return "en-IN" }
        for (range, code) in scripts where letters.filter({ range.contains($0.value) }).count > letters.count / 3 {
            return code
        }
        return "en-IN"
    }

    private func utter(_ text: String, language: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language) ?? AVSpeechSynthesisVoice(language: "en-IN")
        voice.speak(utterance)
    }
}
