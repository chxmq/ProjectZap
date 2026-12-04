import Speech
import AVFoundation

/// Speech-to-text for the panel's mic button (tap: ends itself on silence) and
/// push-to-talk (hold: ends on release).
///
/// One capture at a time: starting one cancels the other, and every `listen`
/// gets exactly one `Outcome`, so whoever started it always resets. On macOS,
/// capturing needs BOTH Speech-Recognition and Microphone (TCC) access; a
/// missing one is reported as a failure line, never a silent no-op.
@MainActor
final class MicHandler {
    enum Outcome: Equatable { case heard(String), cancelled, failed(String) }

    /// Words users commonly say to Zap — supplied as `contextualStrings` so the
    /// recognizer biases toward them (big accuracy win for short domain words).
    static let vocabulary: [String] = [
        // formatting
        "bold", "italic", "italicize", "underline", "bigger", "smaller", "font",
        "font size", "text size", "color", "colour", "highlight", "bullet",
        "bullet list", "numbered list", "indent", "outdent", "align", "center",
        "heading", "title", "strikethrough", "superscript", "subscript",
        // actions
        "open", "close", "save", "new document", "undo", "redo", "copy", "paste",
        "cut", "delete", "select all", "share", "export", "print", "find",
        "replace", "insert", "table", "image", "comment", "zoom",
        // apps / places
        "Pages", "Numbers", "Keynote", "Safari", "Mail", "Notes", "Reminders",
        "Calendar", "Messages", "Photos", "Finder", "System Settings", "Spotify",
        "Preview", "Contacts", "Maps", "Music", "Dark Mode", "Wi-Fi", "Bluetooth",
        // control words for a running guide
        "done", "finished", "next", "back", "repeat", "stop", "yes", "no",
        "that's wrong", "wrong spot", "make it bigger", "make it bold",
    ]

    static let shared = MicHandler()

    /// Rebuilt when the user's language preference changes (en/hi/pa).
    private var recognizer = LanguagePreference.current.recognizer
    private var recognizerLanguage = LanguagePreference.current
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    /// A fresh engine per capture: a reused one keeps a stale tap or input format
    /// after a failed start or a device change, and installing a tap twice crashes.
    private var engine: AVAudioEngine?

    private var completion: ((Outcome) -> Void)?
    private var transcript = ""
    private var hold = false
    private var startedAt: TimeInterval = 0
    private var lastWordsAt: TimeInterval?
    private var stoppedAt: TimeInterval?
    /// Bumped per capture so a late callback or tick from an older one is ignored.
    private var session = 0

    private init() {}

    /// Request BOTH speech recognition and microphone authorization up front.
    nonisolated func requestPermission() {
        SFSpeechRecognizer.requestAuthorization { status in
            DebugLogger.log("MIC", "speech auth = \(status.rawValue)")
        }
        AVCaptureDevice.requestAccess(for: .audio) { granted in
            DebugLogger.log("MIC", "microphone access granted = \(granted)")
        }
    }

    /// Starts a capture, cancelling any other. `hold`: push-to-talk, which runs
    /// until `stop()`; otherwise it also stops itself once the speaker goes quiet.
    func listen(hold: Bool = false, completion: @escaping (Outcome) -> Void) {
        cancel()
        session += 1
        let id = session
        self.completion = completion
        self.hold = hold
        transcript = ""
        startedAt = Self.now
        lastWordsAt = nil
        stoppedAt = nil
        // Zap must not transcribe its own voice.
        Speaker.shared.stop()
        NotchModel.shared.session.stopSpeaking()

        let pref = LanguagePreference.current
        if pref != recognizerLanguage {
            recognizerLanguage = pref
            recognizer = pref.recognizer
            DebugLogger.log("MIC", "recognizer language → \(pref.rawValue)")
        }

        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: break
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization { _ in }
            return finish(.failed("Allow Speech Recognition for Zap, then try again."))
        default:
            return finish(.failed("Speech Recognition is off for Zap. Turn it on in Privacy & Security, then try again."))
        }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: break
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
            return finish(.failed("Allow the microphone for Zap, then try again."))
        default:
            return finish(.failed("The microphone is off for Zap. Turn it on in Privacy & Security, then try again."))
        }
        guard let recognizer, recognizer.isAvailable else {
            return finish(.failed("Speech recognition isn't available right now. Check your internet connection."))
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        // Prefer Apple's SERVER recognizer — markedly more accurate than the
        // on-device model (which mis-hears domain words like "italic"). Falls
        // back to on-device automatically when offline.
        request.requiresOnDeviceRecognition = false
        request.taskHint = .dictation
        // Bias recognition toward the words users actually say to Zap, so
        // "italic", "bigger", "Pages" etc. are far less likely to be mis-heard.
        request.contextualStrings = MicHandler.vocabulary
        request.addsPunctuation = false

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            return finish(.failed("No microphone found. Plug one in, then try again."))
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
        self.engine = engine
        self.request = request
        engine.prepare()
        do {
            try engine.start()
        } catch {
            return finish(.failed("The microphone couldn't start: \(error.localizedDescription)"))
        }
        DebugLogger.log("MIC", "listening (hold=\(hold), \(Int(format.sampleRate)) Hz)")

        task = recognizer.recognitionTask(with: request) { result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failure = error?.localizedDescription
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    MicHandler.shared.recognized(text, isFinal: isFinal, error: failure, session: id)
                }
            }
        }
        watch(id)
    }

    /// Done talking: stops the mic and hands over what was heard (after up to
    /// `finalWait` for the recognizer's final result).
    func stop() {
        guard completion != nil, stoppedAt == nil else { return }
        stoppedAt = Self.now
        DebugLogger.log("MIC", "stop — finalizing (partial \(transcript.count) chars)")
        stopAudio()
        request?.endAudio()
    }

    /// Drops the capture; its owner gets `.cancelled`.
    func cancel() {
        finish(.cancelled)
    }

    /// What a running capture does next. Tap mode stops `silence` s after the
    /// words stop changing (`nothingHeard` s if it hears nothing); both modes stop
    /// at `cap` s; after a stop the recognizer gets `finalWait` s for its final result.
    enum Next: Equatable { case wait, stop, finish }
    static let silence: TimeInterval = 2, nothingHeard: TimeInterval = 8
    static let cap: TimeInterval = 30, finalWait: TimeInterval = 1

    static func next(hold: Bool, startedAt: TimeInterval, lastWordsAt: TimeInterval?,
                     stoppedAt: TimeInterval?, now: TimeInterval) -> Next {
        if let stoppedAt { return now - stoppedAt >= finalWait ? .finish : .wait }
        if now - startedAt >= cap { return .stop }
        if hold { return .wait }
        if let lastWordsAt { return now - lastWordsAt >= silence ? .stop : .wait }
        return now - startedAt >= nothingHeard ? .stop : .wait
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Polls `next` every 0.25 s until the capture is over.
    private func watch(_ id: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            MainActor.assumeIsolated {
                let mic = MicHandler.shared
                guard id == mic.session, mic.completion != nil else { return }
                switch Self.next(hold: mic.hold, startedAt: mic.startedAt, lastWordsAt: mic.lastWordsAt,
                                 stoppedAt: mic.stoppedAt, now: Self.now) {
                case .wait: break
                case .stop: mic.stop()
                case .finish: mic.finishWithTranscript()
                }
                mic.watch(id)
            }
        }
    }

    private func recognized(_ text: String?, isFinal: Bool, error: String?, session id: Int) {
        guard id == session, completion != nil else { return }
        if let text, !text.isEmpty, text != transcript {
            transcript = text
            lastWordsAt = Self.now
        }
        if isFinal {
            DebugLogger.log("MIC", "final transcript: \(transcript.count) chars")
            finishWithTranscript()
        } else if let error {
            DebugLogger.log("MIC", "recognition ended (\(error)); partial \(transcript.count) chars")
            finishWithTranscript(error: error)
        }
    }

    private func finishWithTranscript(error: String? = nil) {
        let said = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if !said.isEmpty { return finish(.heard(said)) }
        finish(.failed(error.map { "I couldn't hear you (\($0))." } ?? "I didn't catch that. Try again."))
    }

    /// Tears the capture down, then tells its owner — exactly once.
    private func finish(_ outcome: Outcome) {
        guard let done = completion else { return }
        completion = nil
        stopAudio()
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
        if case .failed(let why) = outcome { DebugLogger.log("MIC", "failed: \(why)") }
        done(outcome)
    }

    private func stopAudio() {
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        engine = nil
    }
}
