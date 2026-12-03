import AppKit
import AVFoundation

/// State for one doubt, from capture to a checked fix.
@MainActor
final class StudySession: ObservableObject {
    enum Phase: Equatable { case ready, reading, thinking, hinting }

    @Published var phase: Phase = .ready
    @Published var doubt = ""
    @Published var diagnosis: Diagnosis?
    @Published var concept: String?
    @Published var solution: String?
    @Published var status: String?
    @Published var solved = false
    @Published var recording = false
    @Published var busy = false
    @Published var speak = UserDefaults.standard.bool(forKey: "zap.study.speak") {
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
    private var snapshot: StudySnapshot?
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
        diagnosis = nil; concept = nil; solution = nil; status = nil
        snapshot = nil; record = nil
        solved = false; busy = false
    }

    func toggleRecording() {
        if recording {
            recording = false
            guard let url = recorder.stop() else { return }
            let audio = try? Data(contentsOf: url)
            try? FileManager.default.removeItem(at: url)
            Task { await ask(audio: audio) }
        } else {
            Task {
                guard await AVCaptureDevice.requestAccess(for: .audio) else {
                    status = "Allow the microphone in System Settings, or type your doubt."
                    return
                }
                do { try recorder.start(); recording = true; status = "Listening… click the mic to finish." }
                catch { status = error.localizedDescription }
            }
        }
    }

    func ask(audio: Data? = nil) async {
        guard !busy else { return }
        let typed = doubt
        let run = generation
        busy = true
        defer { if run == generation { busy = false } }
        overlay.hide()
        phase = .reading
        status = nil; concept = nil; solution = nil; solved = false; diagnosis = nil
        do {
            let shot = try await StudyCapture.capture()
            guard run == generation else { return }
            snapshot = shot
            phase = .thinking
            let found = try await tutor.diagnose(snapshot: shot, doubt: typed, audio: audio)
            guard run == generation else { return }
            diagnosis = found
            phase = .hinting
            let rects = rects(for: found.item_ids, in: shot)
            // Below this the box is a guess, so say so instead of pointing.
            if found.confidence < 0.4 || rects.isEmpty {
                status = "I'm not sure where it is. Add a few words about your doubt and ask again."
            } else {
                overlay.show(rects, on: shot, tint: .orange)
                var entry = Doubt(app: shot.appName, topic: found.topic, question: found.question, nudge: found.nudge)
                let union = rects.dropFirst().reduce(rects[0]) { $0.union($1) }
                if let crop = store.saveCrop(of: shot, around: union, id: entry.id) {
                    entry.imageFile = crop.file
                    entry.box = crop.box
                }
                record = entry
                store.upsert(entry)
            }
            say(found.nudge)
        } catch {
            guard run == generation else { return }
            phase = .ready
            status = error.localizedDescription
        }
    }

    func reveal(_ rung: StudyTutor.Rung) async {
        guard !busy, let diagnosis, let snapshot else { return }
        let run = generation
        busy = true
        defer { if run == generation { busy = false } }
        status = nil
        do {
            let text = try await tutor.explain(rung, diagnosis: diagnosis, image: snapshot.image)
            guard run == generation else { return }
            if rung == .concept { concept = text } else { solution = text }
            if var entry = record {
                entry.rung = max(entry.rung, rung.rawValue)
                record = entry
                store.upsert(entry)
            }
            say(text)
        } catch {
            if run == generation { status = error.localizedDescription }
        }
    }

    func checkFix() async {
        guard !busy, let diagnosis else { return }
        let run = generation
        busy = true
        defer { if run == generation { busy = false } }
        overlay.hide()
        status = "Looking at your fix…"
        do {
            let shot = try await StudyCapture.capture()
            let result = try await tutor.checkFix(diagnosis: diagnosis, snapshot: shot)
            guard run == generation else { return }
            snapshot = shot
            solved = result.fixed
            status = result.note
            if result.fixed {
                if var entry = record { entry.solved = true; record = entry; store.upsert(entry) }
            } else {
                overlay.show(rects(for: result.item_ids, in: shot), on: shot, tint: .orange)
            }
            say(result.note)
        } catch {
            if run == generation { status = error.localizedDescription }
        }
    }

    private func rects(for ids: [Int], in shot: StudySnapshot) -> [CGRect] {
        ids.prefix(3).compactMap { id in shot.items.first { $0.id == id }?.rect }
    }

    private func say(_ text: String) {
        guard speak else { return }
        voice.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-IN")
        voice.speak(utterance)
    }
}
