import AppKit
import AVFoundation
import CoreAudio
import Foundation
import Speech

/// A continuous voice conversation tied to the user's screen.
///
/// Lifecycle, per turn:
///   1. **Listening** — capture mic via `AVAudioEngine` and feed it into
///      `SFSpeechRecognizer` for live transcription. When the user pauses
///      for `silenceTimeout`, the turn closes.
///   2. **Thinking** — capture a screenshot, send the user's transcript +
///      screenshot to the configured LLM provider as an Ask question.
///   3. **Speaking** — read the response back via `AVSpeechSynthesizer`.
///   4. Loop back to **Listening** until `stop()` or the turn cap is hit.
///
/// Cost is bounded by `maxTurns`. STT and TTS are on-device (free); only the
/// LLM call costs API tokens.
@MainActor
final class VoiceLiveSession: NSObject, ObservableObject {
    enum State: Equatable {
        case idle
        case listening
        case thinking
        case speaking
        case error(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var userTranscript: String = ""
    @Published private(set) var aiResponse: String = ""
    @Published private(set) var turnCount: Int = 0

    /// Live mic input level, normalized 0…1. The bubble shows this as a
    /// real-time waveform so the user can SEE Zap hearing them.
    @Published private(set) var audioLevel: Float = 0

    /// No hard cap — users can talk as long as they want. Each turn = 1 LLM call.
    static let maxTurns = Int.max
    /// Silence (in seconds) that ends a user utterance.
    static let silenceTimeout: TimeInterval = 1.6

    private let audioEngine = AVAudioEngine()
    private lazy var recognizer: SFSpeechRecognizer? = {
        let lang = AppSettings.shared.sarvamLanguage
        if !lang.isEmpty, lang != "en-IN" {
            let localeID = lang.replacingOccurrences(of: "-IN", with: "_IN")
            if let rec = SFSpeechRecognizer(locale: Locale(identifier: localeID)) {
                return rec
            }
        }
        if let hindiRec = SFSpeechRecognizer(locale: Locale(identifier: "hi_IN")) {
            return hindiRec
        }
        return SFSpeechRecognizer(locale: Locale.current)
    }()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private let synthesizer = AVSpeechSynthesizer()
    private var audioBufferFile: AVAudioFile?
    private var audioBufferURL: URL?

    private weak var pipeline: ContextPipeline?
    private var silenceTimer: Timer?
    private var isStopped = false
    private var onAutoStop: (() -> Void)?
    /// Called after each successful AI response with (question, response).
    /// The coordinator uses this to trigger a guide overlay automatically.
    var onTurnCompleted: ((String, String) -> Void)?

    /// Called when the user's speech is detected as a task/goal request
    /// (e.g. "help me subscribe to YouTube"). The coordinator uses this to
    /// auto-start Live Guide without requiring the user to re-enter anything.
    /// If this returns `true`, processTurn skips the normal LLM ask flow.
    var onGuideRequest: ((String) -> Bool)?
    private var pendingResumeAfterSpeech = true
    /// Conversation we're appending Live turns into for the History panel.
    /// Set by `start()`, cleared by `stop()`.
    private var activeConversationID: UUID?

    /// Codes from kAFAssistantErrorDomain / SFSpeechRecognizer that are
    /// commonly thrown on the *first* recognition attempt while the system
    /// daemon warms up its language model. We retry these silently a few
    /// times before surfacing them to the user.
    private static let transientRecognitionErrorCodes: Set<Int> = [
        4,     // "Could not connect to the server" — cloud STT unreachable
        203,   // Recognition request was canceled / daemon not yet ready
        209,   // isFinal will not be called
        216,   // Recognition was canceled (alt code)
        1101,  // Audio recording start failure
        1107,  // Connection lost / unknown
        1108,  // Connection invalidated
        1110,  // No speech detected (already restarted, kept here for completeness)
        1700,  // AVCaptureSession glitch
    ]
    /// Error codes that almost always indicate "Apple's cloud STT is unreachable".
    /// When all transient retries are exhausted on one of these, we surface a
    /// far more actionable message than the raw NSError text.
    private static let cloudOnlyFailureCodes: Set<Int> = [4, 1101, 1107, 1108]
    private static let maxTransientRetries = 4
    private var transientRetryCount = 0
    private var pendingRetryTask: Task<Void, Never>?
    /// Monotonically increases each `beginListening()`. Stale callbacks from a
    /// previously cancelled `SFSpeechRecognitionTask` carry the OLD generation
    /// and are ignored — otherwise their delayed "cancelled" error fires after
    /// the new task is already running and inflates `transientRetryCount`.
    private var recognitionGeneration: Int = 0

    /// How long we wait for ANY non-silent audio after entering `.listening`.
    /// If we never see a buffer above this threshold within the window, we
    /// surface a "no audio detected" error rather than sitting forever in
    /// `.listening` while the user wonders if it's broken. The most common
    /// cause is the wrong default input device (Bluetooth handoff, virtual
    /// mic like Loopback/Krisp, or a muted hardware mic).
    private static let silentAudioGrace: TimeInterval = 5.0
    private static let silentAudioFloor: Float = 0.005
    private var sawAudio = false
    private var silentAudioTask: Task<Void, Never>?

    init(pipeline: ContextPipeline) {
        self.pipeline = pipeline
        super.init()
        synthesizer.delegate = self
    }

    // MARK: - Public API

    func start(onAutoStop: (() -> Void)? = nil) async throws {
        self.onAutoStop = onAutoStop
        isStopped = false
        userTranscript = ""
        aiResponse = ""
        turnCount = 0
        audioLevel = 0
        transientRetryCount = 0

        guard PermissionChecker.microphoneStatus == .authorized else {
            state = .error("Grant Microphone access in Permissions.")
            throw NSError(domain: "Zap", code: 800, userInfo: [NSLocalizedDescriptionKey: "Microphone not authorized"])
        }
        guard PermissionChecker.speechAuthorizationStatus == .authorized else {
            state = .error("Grant Speech Recognition access in Permissions.")
            throw NSError(domain: "Zap", code: 801, userInfo: [NSLocalizedDescriptionKey: "Speech not authorized"])
        }
        guard let recognizer, recognizer.isAvailable else {
            state = .error("Speech recognizer unavailable on this Mac.")
            throw NSError(domain: "Zap", code: 802, userInfo: [NSLocalizedDescriptionKey: "Speech recognizer unavailable"])
        }

        try beginListening()

        // Only after listening actually starts: open History for this Live
        // session. If we registered earlier, a failed start would leave an
        // empty "active" row and break standalone Ask recording.
        activeConversationID = ConversationStore.shared.beginConversation(
            kind: .live,
            provider: AppSettings.shared.llmBackend.displayName,
            claimActiveSlot: true
        )
    }

    func stop() {
        isStopped = true
        teardownAudio()
        cancelActiveRecognitionTask()
        pendingRetryTask?.cancel()
        pendingRetryTask = nil
        silentAudioTask?.cancel()
        silentAudioTask = nil
        synthesizer.stopSpeaking(at: .immediate)
        silenceTimer?.invalidate()
        silenceTimer = nil
        audioLevel = 0
        state = .idle

        if let id = activeConversationID {
            ConversationStore.shared.finishConversation(id: id)
            activeConversationID = nil
        }
    }

    /// Cancel the in-flight `SFSpeechRecognitionTask` and INVALIDATE its
    /// generation so any callback it delivers afterwards is ignored.
    ///
    /// `SFSpeechRecognitionTask.cancel()` is asynchronous — it surfaces a
    /// "Recognition request was canceled" (code 203 / 216) error on the
    /// completion handler some time AFTER cancel() returns. Without bumping
    /// the generation, that delayed error races with code that has already
    /// moved `state` away from `.listening` (e.g. `processTurn()` advancing
    /// to `.thinking`). Because the transient-retry guard requires
    /// `state == .listening`, the retry path is skipped and the
    /// self-inflicted cancellation gets surfaced as a user-facing
    /// "Recognizer: Recognition request was canceled" error — which is
    /// exactly the bogus error users were seeing the moment they finished
    /// a phrase. Bumping the generation here marks the now-cancelled task's
    /// callbacks as stale so they're dropped on arrival.
    private func cancelActiveRecognitionTask() {
        recognitionGeneration &+= 1
        recognitionTask?.cancel()
        recognitionTask = nil
    }

    /// Skip the rest of the current AI utterance and listen again immediately.
    ///
    /// Don't rely on the AVSpeechSynthesizer delegate to pick up — on macOS
    /// `didCancel` arrives anywhere from instantly to a few hundred
    /// milliseconds later, and a near-finished utterance can fire
    /// `didFinish` instead. Waiting for it makes the button feel "broken"
    /// even when it worked. We:
    ///   1. Stop the synth (audio cuts immediately).
    ///   2. Take ownership of the resume so the synth delegate, when it
    ///      eventually fires, does NOT double-start a listening turn.
    ///   3. Snap state out of `.speaking` so the footer + state pill
    ///      respond on the same frame as the click.
    ///   4. Hop a runloop tick to let CoreAudio release the synth's output
    ///      before we install a new input tap (skipping this can land
    ///      while `inputNode.outputFormat.sampleRate` is still 0 and
    ///      surface a misleading "Microphone isn't ready" error).
    func interruptSpeech() {
        guard state == .speaking else { return }
        pendingResumeAfterSpeech = false
        synthesizer.stopSpeaking(at: .immediate)
        state = .thinking

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard let self, !self.isStopped else { return }
            do {
                try self.beginListening()
            } catch {
                self.state = .error(error.localizedDescription)
            }
        }
    }

    /// Called from the UI when the user wants to retry after a persistent error.
    func retryAfterError() {
        guard !isStopped else { return }
        state = .idle
        do {
            try beginListening()
            if activeConversationID == nil {
                activeConversationID = ConversationStore.shared.beginConversation(
                    kind: .live,
                    provider: AppSettings.shared.llmBackend.displayName,
                    claimActiveSlot: true
                )
            }
        } catch {
            state = .error(error.localizedDescription)
        }
    }

    // MARK: - Listening

    private func beginListening() throws {
        guard !isStopped else { return }
        guard turnCount < Self.maxTurns else {
            state = .error("Voice Live ended after \(Self.maxTurns) turns.")
            triggerAutoStop()
            return
        }

        // Make sure speech recognizer is actually available right now.
        guard let recognizer, recognizer.isAvailable else {
            state = .error("Speech recognizer unavailable. Try again in a moment.")
            triggerAutoStop()
            return
        }

        userTranscript = ""
        state = .listening
        sawAudio = false
        recognitionGeneration &+= 1
        let generation = recognitionGeneration

        let inputNode = audioEngine.inputNode

        // CRITICAL: validate the audio format before installing a tap.
        // If the mic isn't ready, `outputFormat(forBus: 0).sampleRate` is 0,
        // and `installTap(...)` raises an Objective-C exception that Swift
        // CANNOT catch — it terminates the app.
        let format = inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            state = .error("Microphone isn't ready yet. Wait a second and try again.")
            return
        }

        // Log the actual audio path we're about to use. Critical for
        // diagnosing the "audio not detected" class of issues — the user
        // typically has the wrong device set as their system default and
        // no idea which device macOS is feeding us.
        Self.logAudioRoute(format: format)

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        // Prefer on-device recognition. The default SFSpeechRecognizer path
        // ROUND-TRIPS audio to Apple's cloud STT, which is the source of the
        // "Recognition request was cancelled" (203) and "Could not connect to
        // the server" (4) errors users hit when:
        //   - Their network blocks Apple's speech endpoints,
        //   - The `speechrecognitiond` daemon is cold,
        //   - Dictation isn't enabled in System Settings.
        // On-device recognition avoids the network entirely, is much lower
        // latency, and is a privacy win. We only enable it when the system
        // reports the locale model is downloaded; otherwise we fall back to
        // the cloud and rely on the transient-retry path.
        if recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        } else {
            NSLog("[Zap.Live] on-device recognition NOT available for locale %@ — falling back to cloud STT (errors 4 / 203 may follow if network is unreachable). Enable Dictation in System Settings → Keyboard → Dictation to download the on-device model.", Locale.current.identifier as NSString)
        }
        recognitionRequest = req

        inputNode.removeTap(onBus: 0)

        let bufURL = FileManager.default.temporaryDirectory.appendingPathComponent("zap_live_\(UUID().uuidString).wav")
        audioBufferURL = bufURL
        audioBufferFile = try? AVAudioFile(forWriting: bufURL, settings: format.settings)

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
            try? self?.audioBufferFile?.write(from: buffer)
            if let level = Self.rms(of: buffer) {
                Task { @MainActor in
                    guard let self else { return }
                    self.audioLevel = level
                    if !self.sawAudio, level > Self.silentAudioFloor {
                        self.sawAudio = true
                    }
                }
            }
        }

        if !audioEngine.isRunning {
            audioEngine.prepare()
            do {
                try audioEngine.start()
            } catch {
                inputNode.removeTap(onBus: 0)
                state = .error("Could not start audio: \(error.localizedDescription)")
                triggerAutoStop()
                return
            }
        }

        // After a grace window, if we still haven't seen ANY non-silent
        // audio buffer, surface a clear error. This catches the wrong-device
        // / Bluetooth-handoff / muted-hardware-mic class of failures that
        // otherwise leave the user staring at a frozen "listening" pill.
        silentAudioTask?.cancel()
        silentAudioTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.silentAudioGrace))
            guard let self, !Task.isCancelled, !self.isStopped else { return }
            guard self.state == .listening, !self.sawAudio else { return }
            self.teardownAudio()
            self.cancelActiveRecognitionTask()
            self.silenceTimer?.invalidate()
            self.silenceTimer = nil
            self.state = .error("No audio detected. Check System Settings → Sound → Input that the right mic is selected and not muted, then click Retry.")
        }

        recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                // Stale callback from a previous (already cancelled) task. Ignore
                // it entirely — otherwise its delayed "cancelled" error inflates
                // `transientRetryCount` and burns through our retry budget before
                // the fresh task even gets a chance.
                guard generation == self.recognitionGeneration else { return }
                if let error {
                    // If we are no longer in `.listening`, this callback can
                    // ONLY be a self-induced cancellation (we tore the task
                    // down on purpose to advance to .thinking / .speaking /
                    // .idle / .error). Surfacing it would clobber the legit
                    // state we just moved into, which is the entire reason
                    // users were seeing "Recognition request was canceled"
                    // immediately after finishing a phrase. Drop it.
                    guard self.state == .listening, !self.isStopped else { return }

                    let nsErr = error as NSError
                    let isTransient = Self.transientRecognitionErrorCodes.contains(nsErr.code)
                        || Self.looksLikeCancellation(nsErr)

                    if isTransient {
                        self.transientRetryCount += 1
                        if self.transientRetryCount <= Self.maxTransientRetries {
                            // Warm-up failure / glitch. Restart silently with a
                            // short backoff so the user never sees it. We only
                            // ever keep ONE pending retry task in flight, so
                            // cascading transient errors can't pile up.
                            let backoff = min(0.6, 0.2 * Double(self.transientRetryCount))
                            self.cancelActiveRecognitionTask()
                            self.recognitionRequest?.endAudio()
                            self.recognitionRequest = nil
                            self.pendingRetryTask?.cancel()
                            self.pendingRetryTask = Task { @MainActor [weak self] in
                                try? await Task.sleep(for: .seconds(backoff))
                                guard let self, !self.isStopped, !Task.isCancelled else { return }
                                try? self.beginListening()
                            }
                            return
                        }
                        // Too many retries — fall through to surface the error.
                    }

                    self.state = .error(Self.recognizerErrorMessage(for: nsErr))
                    self.teardownAudio()
                    return
                }
                guard let result else { return }
                // First successful partial result clears the transient counter.
                self.transientRetryCount = 0
                self.userTranscript = result.bestTranscription.formattedString
                self.scheduleSilenceCheck()
            }
        }
    }

    private func scheduleSilenceCheck() {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: Self.silenceTimeout, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.handleSilenceDetected() }
        }
    }

    private func handleSilenceDetected() {
        guard state == .listening else { return }

        audioBufferFile = nil

        let appleTranscript = userTranscript.trimmingCharacters(in: .whitespacesAndNewlines)

        Task {
            var finalText = appleTranscript

            if let url = audioBufferURL, FileManager.default.fileExists(atPath: url.path) {
                let settings = AppSettings.shared
                settings.warmAPIKeyCache()
                let sarvamKey = settings.sarvamApiKey ?? ""
                let lang = settings.sarvamLanguage

                if !sarvamKey.isEmpty {
                    do {
                        let result = try await SarvamClient.transcribe(
                            audioFileURL: url,
                            apiKey: sarvamKey,
                            languageCode: lang
                        )
                        if !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            finalText = result.text
                            await MainActor.run { userTranscript = finalText }
                        }
                    } catch {
                        NSLog("[Zap.Live] Sarvam STT failed, using Apple transcript: %@", error.localizedDescription)
                    }
                }

                try? FileManager.default.removeItem(at: url)
            }

            guard !finalText.isEmpty else { return }
            await processTurn(question: finalText)
        }
    }

    // MARK: - Intent Detection

    /// Fast, offline heuristic: does the user's speech sound like a task they
    /// want to accomplish (→ Live Guide) vs a question they want answered?
    private static func looksLikeTaskRequest(_ text: String) -> Bool {
        let lower = text.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let taskPrefixes = [
            "help me", "i want to", "i need to", "i wanna",
            "show me how to", "how do i", "how can i", "how to",
            "walk me through", "guide me", "take me to",
            "can you help me", "please help me", "mujhe help karo",
            "mujhe sikhao", "mujhe batao kaise", "kaise karu",
            "i need help", "help with",
            "book me", "get me", "find me", "show me", "make me",
            "send me", "order me", "buy me", "search for",
            "open the", "go to the", "navigate to",
        ]

        let imperativeStarts = [
            "book ", "subscribe ", "unsubscribe ", "download ", "upload ",
            "install ", "uninstall ", "sign up", "sign in", "log in",
            "log out", "create ", "delete ", "remove ", "send ",
            "forward ", "reply ", "share ", "post ", "update ",
            "set up", "setup ", "configure ", "connect ", "enable ",
            "disable ", "turn on", "turn off", "activate ", "deactivate ",
            "pay ", "transfer ", "recharge ", "top up",
            "open ", "close ", "search ", "find ", "buy ", "order ",
        ]

        for prefix in taskPrefixes {
            if lower.hasPrefix(prefix) || lower.contains(" " + prefix) {
                return true
            }
        }

        for verb in imperativeStarts {
            if lower.hasPrefix(verb) {
                return true
            }
        }

        return false
    }

    // MARK: - Thinking

    private func processTurn(question: String) async {
        guard !isStopped else { return }
        guard let pipeline else { return }

        teardownAudio()
        cancelActiveRecognitionTask()
        silenceTimer?.invalidate()
        silenceTimer = nil
        silentAudioTask?.cancel()
        silentAudioTask = nil
        audioLevel = 0

        // Auto-route to Live Guide if the user's speech is a task request.
        // Don't speak a confirmation — the Guide overlay will TTS its own
        // first step instruction. We just record the turn and bail.
        if Self.looksLikeTaskRequest(question),
           let handler = onGuideRequest, handler(question)
        {
            recordTurnInHistory(user: question, assistant: "(routed to Live Guide)")
            return
        }

        state = .thinking
        turnCount += 1

        do {
            let response = try await pipeline.ask(question: question, voiceTranscript: "")
            aiResponse = response
            recordTurnInHistory(user: question, assistant: response)
            onTurnCompleted?(question, response)

            if let actionsJSON = Self.extractActionsBlock(from: response) {
                let screenFrame = NSScreen.main?.frame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
                let actions = AutomationExecutor.parseActions(from: actionsJSON, screenFrame: screenFrame)
                if !actions.isEmpty {
                    let spokenPart = Self.removeActionsBlock(from: response)
                    if !spokenPart.isEmpty {
                        await speak(spokenPart, allowResume: false)
                    }
                    let results = await AutomationExecutor.execute(actions: actions)
                    let summary = results.map { $0.description }.joined(separator: ", ")
                    NSLog("[Zap.Auto] Executed: %@", summary)
                    try? beginListening()
                } else {
                    await speak(response)
                }
            } else {
                await speak(response)
            }
        } catch {
            // PERSISTENT error state. We do NOT auto-resume listening — the
            // user needs to take action (set an API key, fix network, etc.)
            // and click Retry. We also speak a short version of the error so
            // they hear it instead of squinting at a flicker.
            let message = Self.userFriendly(error: error)
            aiResponse = message
            state = .error(message)
            pendingResumeAfterSpeech = false
            // Record the failed turn too — going back through history later,
            // "I asked X and got an error, that's why I'm trying again" is
            // genuinely useful context.
            recordTurnInHistory(user: question, assistant: "Error: \(message)")
            await speak("Sorry, I couldn't reach the AI. " + message, allowResume: false)
        }
    }

    /// Persist a finished Live turn into the History conversation we
    /// opened in `start()`. The app/window come from the Accessibility
    /// reader so the user can later remember what screen they were on
    /// when they asked something.
    private func recordTurnInHistory(user: String, assistant: String) {
        guard let convoID = activeConversationID else { return }
        let meta = AccessibilityReader.focusedWindowMetadata()
        ConversationStore.shared.appendTurn(
            to: convoID,
            userText: user,
            assistantText: assistant,
            appName: meta.appName,
            windowTitle: meta.title
        )
    }

    // MARK: - Speaking

    private func speak(_ text: String, allowResume: Bool = true) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            if allowResume { try? beginListening() }
            return
        }

        pendingResumeAfterSpeech = allowResume
        state = .speaking
        let utterance = AVSpeechUtterance(string: trimmed)
        let settings = AppSettings.shared

        let detectedLang = ContextPipeline.detectLanguageFromText(trimmed)
        if let explicit = settings.liveVoiceIdentifier, !explicit.isEmpty {
            utterance.voice = Self.resolveVoice(identifier: explicit)
        } else if detectedLang != "en-IN" {
            let voiceLocale = detectedLang.replacingOccurrences(of: "-IN", with: "_IN")
            utterance.voice = AVSpeechSynthesisVoice(language: voiceLocale)
                ?? AVSpeechSynthesisVoice(language: String(detectedLang.prefix(2)))
                ?? Self.resolveVoice(identifier: nil)
        } else {
            utterance.voice = Self.resolveVoice(identifier: settings.liveVoiceIdentifier)
        }
        utterance.rate = max(0.35, min(0.65, settings.liveSpeechRate))
        utterance.pitchMultiplier = 1.0
        utterance.preUtteranceDelay = 0.05
        synthesizer.speak(utterance)
    }

    /// Resolve the AVSpeechSynthesisVoice to use for an utterance.
    ///
    /// 1. If the user has explicitly picked a voice in Settings, honor that
    ///    identifier — but only if it's still installed (macOS lets users
    ///    delete voices, and the picker we wrote rejects identifiers
    ///    AVSpeechSynthesisVoice can no longer construct).
    /// 2. Otherwise, prefer a known-good female English voice. The default
    ///    "first English premium voice" used to land on whichever voice
    ///    happened to be alphabetically first, which on a fresh macOS is
    ///    usually a male/neutral one — users (correctly) found it dull.
    /// 3. Finally fall back to whatever the system gives us so Live always
    ///    speaks rather than silently no-op'ing.
    static func resolveVoice(identifier: String?) -> AVSpeechSynthesisVoice? {
        if let id = identifier,
           !id.isEmpty,
           let v = AVSpeechSynthesisVoice(identifier: id)
        {
            return v
        }
        return defaultFemaleEnglishVoice()
            ?? AVSpeechSynthesisVoice(language: Locale.current.identifier)
            ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    /// Names of high-quality female English voices Apple ships, in the order
    /// we'd like to default to. We match by `voice.name` (Apple's stable
    /// human-readable name) rather than the identifier, because the identifier
    /// includes a quality tier that varies between Mac models.
    private static let preferredFemaleVoiceNames: [String] = [
        "Ava",        // Modern Siri-style female (en-US, premium where installed)
        "Samantha",   // Classic high-quality female (en-US)
        "Allison",    // en-US female
        "Susan",      // en-US female
        "Karen",      // en-AU female
        "Tessa",      // en-ZA female
        "Moira",      // en-IE female
        "Fiona",      // en-scotland female
        "Kate",       // en-GB female
        "Serena",     // en-GB female
    ]

    private static func defaultFemaleEnglishVoice() -> AVSpeechSynthesisVoice? {
        let englishVoices = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix("en")
        }
        // For each preferred name, pick the highest-quality variant the
        // system has installed (premium > enhanced > default).
        for name in preferredFemaleVoiceNames {
            let matches = englishVoices.filter { $0.name == name }
            if let premium = matches.first(where: { $0.quality == .premium }) { return premium }
            if let enhanced = matches.first(where: { $0.quality == .enhanced }) { return enhanced }
            if let any = matches.first { return any }
        }
        // Nothing on our preferred list is installed. Fall back to the best
        // English voice we can find at all, regardless of gender.
        if let premium = englishVoices.first(where: { $0.quality == .premium }) { return premium }
        if let enhanced = englishVoices.first(where: { $0.quality == .enhanced }) { return enhanced }
        return englishVoices.first
    }

    // MARK: - Helpers

    /// Belt-and-braces detection for "the system cancelled the recognition
    /// task" so we don't have to chase every new error code Apple introduces.
    /// kAFAssistantErrorDomain has used at least 203, 216, 301, and on some
    /// macOS versions just an `NSUserCancelledError` — but in every case the
    /// localizedDescription contains "cancel" / "canceled" / "cancelled".
    /// Treating those as transient (and therefore retryable) means a fresh
    /// macOS quirk can never again be surfaced to the user as a fake error.
    private static func looksLikeCancellation(_ error: NSError) -> Bool {
        let desc = error.localizedDescription.lowercased()
        return desc.contains("cancel") // matches "canceled" and "cancelled"
            || error.code == NSUserCancelledError
    }

    /// Human-readable recovery hint for a persistent SFSpeechRecognizer error.
    /// We surface this AFTER the silent-retry budget is exhausted, so by the
    /// time the user sees it we genuinely need them to take action.
    private static func recognizerErrorMessage(for error: NSError) -> String {
        if cloudOnlyFailureCodes.contains(error.code) {
            return "Speech recognition can't reach Apple's server. Enable Dictation in System Settings → Keyboard → Dictation (this also downloads the offline model so Live works without a network)."
        }
        if error.code == 203 || error.code == 216 {
            return "Speech recognizer was cancelled before it could start. Try again, and if it keeps happening, enable Dictation in System Settings → Keyboard → Dictation."
        }
        if error.code == 1110 {
            return "No speech detected. Speak a bit louder or check that the right microphone is selected in System Settings → Sound → Input."
        }
        return "Recognizer: " + error.localizedDescription
    }

    private static func extractActionsBlock(from text: String) -> String? {
        guard let startRange = text.range(of: "[ACTIONS]"),
              let endRange = text.range(of: "[/ACTIONS]")
        else { return nil }
        let json = String(text[startRange.upperBound..<endRange.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return json.isEmpty ? nil : json
    }

    private static func removeActionsBlock(from text: String) -> String {
        guard let startRange = text.range(of: "[ACTIONS]"),
              let endRange = text.range(of: "[/ACTIONS]")
        else { return text }
        var result = text
        result.removeSubrange(startRange.lowerBound..<endRange.upperBound)
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func userFriendly(error: Error) -> String {
        let raw = (error as NSError).localizedDescription
        if raw.localizedCaseInsensitiveContains("api key") {
            return "Add an API key in Settings → AI Provider, then click Retry."
        }
        if raw.localizedCaseInsensitiveContains("offline") || raw.localizedCaseInsensitiveContains("network") {
            return "Network unreachable. Check your connection."
        }
        return raw
    }

    /// Log the resolved audio path on each `beginListening` so the Console
    /// tells us exactly which device macOS handed us, which sample rate,
    /// and which channel count. This is the single most useful piece of
    /// information when diagnosing "audio not detected" — almost every real
    /// case is "wrong default input device" or "Bluetooth handoff broke."
    private static func logAudioRoute(format: AVAudioFormat) {
        let device = currentDefaultInputDeviceName() ?? "<unknown>"
        NSLog("[Zap.Live] mic format: %.0f Hz, %d ch  device=%@",
              format.sampleRate, format.channelCount, device)
    }

    /// Best-effort name of the system default input device (CoreAudio).
    private static func currentDefaultInputDeviceName() -> String? {
        var deviceID: AudioDeviceID = kAudioObjectUnknown
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &addr, 0, nil, &size, &deviceID
        )
        guard status == noErr, deviceID != kAudioObjectUnknown else { return nil }

        var nameSize = UInt32(MemoryLayout<CFString?>.size)
        var nameAddr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name: CFString? = nil
        let nameStatus = withUnsafeMutablePointer(to: &name) { ptr in
            AudioObjectGetPropertyData(deviceID, &nameAddr, 0, nil, &nameSize, ptr)
        }
        guard nameStatus == noErr, let cfName = name else { return nil }
        return cfName as String
    }

    private static func rms(of buffer: AVAudioPCMBuffer) -> Float? {
        guard let channelData = buffer.floatChannelData else { return nil }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return nil }
        let channelCount = Int(buffer.format.channelCount)
        var sumSquares: Float = 0
        for ch in 0 ..< channelCount {
            let samples = channelData[ch]
            for i in 0 ..< frameCount {
                let s = samples[i]
                sumSquares += s * s
            }
        }
        let mean = sumSquares / Float(frameCount * channelCount)
        let rms = sqrt(mean)
        // Normalize to a perceptually useful range.
        return min(max(rms * 8.0, 0), 1)
    }

    // MARK: - Teardown

    private func teardownAudio() {
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        // Always remove the tap — if start() threw after installTap, isRunning
        // can be false while the tap is still installed.
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionRequest = nil
    }

    private func triggerAutoStop() {
        let cb = onAutoStop
        stop()
        cb?()
    }
}

// MARK: - AVSpeechSynthesizerDelegate

extension VoiceLiveSession: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_: AVSpeechSynthesizer, didFinish _: AVSpeechUtterance) {
        Task { @MainActor in
            guard !isStopped else { return }
            if pendingResumeAfterSpeech {
                try? beginListening()
            }
        }
    }

    nonisolated func speechSynthesizer(_: AVSpeechSynthesizer, didCancel _: AVSpeechUtterance) {
        Task { @MainActor in
            guard !isStopped else { return }
            if pendingResumeAfterSpeech {
                try? beginListening()
            }
        }
    }
}
