import AppKit
import CoreImage
import CoreVideo
import Foundation

@MainActor
final class ContextPipeline: ObservableObject {
    @Published var lastBundle: ContextBundle?
    @Published var toastMessage: String?

    private let screenRecorder = ScreenRecorder()
    private let audioRecorder = AudioRecorder()
    private let whisper = WhisperService()
    private let ocr = OCRService()

    private(set) lazy var voiceLive: VoiceLiveSession = .init(pipeline: self)

    // MARK: - Context Mode

    func startContextCapture() async throws {
        try audioRecorder.start()
        do {
            try await screenRecorder.start()
        } catch {
            if let audioURL = audioRecorder.stop() {
                try? FileManager.default.removeItem(at: audioURL)
            }
            throw error
        }
    }

    /// Captures every signal that depends on the *user's* app being
    /// frontmost (AX text, AX metadata, fallback screenshot) plus the
    /// audio file and buffered SCStream frames — synchronously, before
    /// the caller restores the Zap HUD. Splitting this out lets the
    /// app coordinator bring its own UI back for "preparing summary…"
    /// feedback while we still capture the right context.
    ///
    /// Without this split the AX reads ran after the HUD was already
    /// restored, so they reported `App: Zap` and on-screen text full
    /// of "Preparing summary…", which is obviously useless context.
    struct ImmediateSnapshot {
        let audioURL: URL?
        let bufferedFrames: [CVPixelBuffer]
        let fallbackImage: NSImage?
        let axText: String
        let appName: String?
        let windowTitle: String?
    }

    func captureImmediateSnapshot() -> ImmediateSnapshot {
        let audioURL = audioRecorder.stop()
        let bufferedFrames = screenRecorder.keyframes(count: 3)
        let images = bufferedFrames.compactMap(Self.nsImage(from:))
        // If SCStream gave us nothing we have to take a one-shot now,
        // before the caller activates Zap; once Zap is frontmost the
        // screenshot would be of the HUD, not the user's workspace.
        let fallback: NSImage? = images.isEmpty
            ? DisplaySnapshot.snapshot(for: AppSettings.shared.captureRegion)
            : nil
        let axText = AccessibilityReader.focusedWindowText()
        let meta = AccessibilityReader.focusedWindowMetadata()
        return ImmediateSnapshot(
            audioURL: audioURL,
            bufferedFrames: bufferedFrames,
            fallbackImage: fallback,
            axText: axText,
            appName: meta.appName,
            windowTitle: meta.title
        )
    }

    func stopContextCaptureAndProcess() async throws -> ContextBundle {
        // Backwards-compatible entry point: snapshot now, then process.
        // Callers that want to bring the HUD back *during* processing
        // should split this into `captureImmediateSnapshot()` +
        // `processCapturedSnapshot(_:)` and restore the HUD between.
        let snapshot = captureImmediateSnapshot()
        return try await processCapturedSnapshot(snapshot)
    }

    func processCapturedSnapshot(_ snapshot: ImmediateSnapshot) async throws -> ContextBundle {
        do {
            try await screenRecorder.stop(clearBuffer: false)
        } catch {
            showToast("Capture stopped with a warning: \(Self.shortError(error.localizedDescription))")
        }
        screenRecorder.clearFrames()

        // 1. Frames — buffered SCStream output, with fallback already
        //    pre-captured by `captureImmediateSnapshot()` if the
        //    SCStream produced nothing.
        var images: [NSImage] = snapshot.bufferedFrames.compactMap(Self.nsImage(from:))
        if images.isEmpty, let fallback = snapshot.fallbackImage {
            images = [fallback]
        }

        // 2. Voice transcript (best-effort).
        //    We deliberately swallow CancellationError here so that a
        //    parent task being cancelled mid-flight never poisons the
        //    rest of the pipeline — without this, an auto-stop task
        //    cancelling itself caused the bundle to come back with
        //    `Swift.CancellationError error 1` everywhere.
        var transcript = ""
        // Tracks whether we actually attempted transcription so the toast
        // at the end of the pipeline can distinguish "user captured
        // silently on purpose" (audioURL == nil — no recording at all)
        // from "we recorded but the audio came back empty / silent",
        // which is almost always a wrong-input-device problem the user
        // wants to know about.
        var voiceAttempted = false
        var voiceFileSize: Int64 = 0
        if let audioURL = snapshot.audioURL {
            voiceAttempted = true
            voiceFileSize = (try? FileManager.default.attributesOfItem(atPath: audioURL.path)[.size] as? Int64) ?? 0
            let sarvamKey = AppSettings.shared.sarvamApiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            do {
                if !sarvamKey.isEmpty {
                    do {
                        let result = try await SarvamClient.transcribe(
                            audioFileURL: audioURL,
                            apiKey: sarvamKey,
                            languageCode: AppSettings.shared.sarvamLanguage
                        )
                        transcript = result.text
                    } catch {
                        transcript = try await whisper.transcribe(audioFile: audioURL)
                    }
                } else {
                    transcript = try await whisper.transcribe(audioFile: audioURL)
                }
            } catch is CancellationError {
                transcript = ""
            } catch {
                transcript = "(transcription unavailable: \(error.localizedDescription))"
            }
            try? FileManager.default.removeItem(at: audioURL)
        }
        // Whisper successfully ran but heard nothing → blank out so the
        // bundle template silently omits the Voice note section instead
        // of leaving a confusing empty header. The toast below will tell
        // the user explicitly that we didn't pick up any voice.
        let voiceCameBackSilent = voiceAttempted
            && transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        // 3. On-screen text — AX text was captured synchronously before
        //    the HUD came back; OCR runs on the buffered frames here.
        let axText = snapshot.axText
        var ocrText = ""
        for img in images.prefix(2) {
            if let t = try? await ocr.recognizeText(in: img), !t.isEmpty {
                ocrText += t + "\n"
            }
        }

        // 4. Window/app metadata, also pre-snapshotted.
        let meta = (appName: snapshot.appName, title: snapshot.windowTitle)
        var input = VisionLLMInput(
            userPrompt: "Summarize what happened",
            voiceTranscript: transcript,
            onScreenTextAX: axText,
            onScreenTextOCR: ocrText,
            images: images,
            windowTitle: meta.title,
            appName: meta.appName
        )
        input.responseLanguageCode = Self.normalizedSarvamLanguageCode()

        // 5. LLM summary — when the cloud call works we use its output;
        // when it fails (no key, quota, wrong model id, network down) we
        // synthesize a heuristic summary ourselves so the pasted bundle
        // still leads with structured signal instead of "App: unknown"
        // followed by 8 KB of raw OCR. The fallback is clearly labeled as
        // local in the footer so a downstream AI can weight it accordingly.
        // We snapshot AppSettings up-front (on this @MainActor method)
        // and hand the immutable copy to the provider, so the provider
        // never touches the live `@Published` properties from a background
        // thread mid-request.
        let settings = AppSettings.shared.snapshot()
        let provider = LLMProviderFactory.provider(for: settings.llmBackend)
        var llmError: String?
        var summary = ""
        do {
            summary = try await provider.summarizeContext(input, settings: settings)
        } catch {
            llmError = error.localizedDescription
            summary = LocalContextSummary.build(
                voiceTranscript: transcript,
                appName: meta.appName,
                windowTitle: meta.title,
                onScreenText: !axText.isEmpty ? axText : ocrText
            )
        }

        let bundle = ContextBundle(
            summary: summary,
            summaryIsLocalFallback: llmError != nil,
            voiceTranscript: transcript,
            onScreenText: !axText.isEmpty ? axText : ocrText,
            appName: meta.appName,
            windowTitle: meta.title,
            screenshots: images,
            llmError: llmError
        )
        bundle.copyToClipboard()
        lastBundle = bundle

        // Save this Capture into history. The "user side" of the turn is
        // whatever they spoke during capture (or "(no voice note)" if
        // they captured silently); the "assistant side" is the LLM
        // summary if it succeeded, otherwise the local heuristic summary.
        let convoID = ConversationStore.shared.beginConversation(
            kind: .context,
            provider: settings.llmBackend.displayName,
            claimActiveSlot: false
        )
        ConversationStore.shared.appendTurn(
            to: convoID,
            userText: transcript.isEmpty ? "(no voice note)" : transcript,
            assistantText: summary.isEmpty ? "(no summary produced)" : summary,
            appName: meta.appName,
            windowTitle: meta.title
        )
        ConversationStore.shared.finishConversation(id: convoID)

        if let llmError {
            showToast("Copied (LLM unavailable: \(Self.shortError(llmError)))")
        } else if images.isEmpty {
            showToast("Copied — but no screenshots captured (grant Screen Recording).")
        } else if voiceCameBackSilent {
            // Distinguish "tiny / empty file" (recorder never got real audio
            // — almost always wrong default input device) from "file looks
            // fine but no speech detected" (mic worked, user just didn't
            // speak loud enough / clearly). Both surface the same fix path
            // in System Settings → Sound → Input.
            let hint = voiceFileSize < 4_000
                ? "no mic input detected — check System Settings → Sound → Input."
                : "couldn't pick up your voice — speak a bit louder, or check System Settings → Sound → Input."
            showToast("Copied — \(hint)")
        } else {
            showToast("Dipped! Paste into ChatGPT/Claude/Cursor")
        }
        return bundle
    }

    // MARK: - Ask Mode

    func ask(question: String) async throws -> String {
        var ignored: UUID?
        return try await ask(question: question, voiceTranscript: "", standaloneConversation: &ignored, didCaptureContext: nil)
    }

    func ask(question: String, voiceTranscript: String) async throws -> String {
        var ignored: UUID?
        return try await ask(question: question, voiceTranscript: voiceTranscript, standaloneConversation: &ignored, didCaptureContext: nil)
    }

    /// Standalone Ask from the panel passes `standaloneConversation` to keep one History thread for follow-ups.
    /// Voice Live calls the overload without an id; `hasActiveConversation` skips persistence here.
    func ask(
        question: String,
        voiceTranscript: String,
        standaloneConversation: inout UUID?,
        didCaptureContext: (() -> Void)? = nil
    ) async throws -> String {
        // Snapshot settings up-front so the off-main-actor provider
        // doesn't read live `@Published` state.
        let settings = AppSettings.shared.snapshot()
        let image = DisplaySnapshot.snapshot(for: settings.captureRegion)
        let images = image.map { [$0] } ?? []

        let axText = AccessibilityReader.focusedWindowText()
        let ocrText: String = await {
            guard let img = image else { return "" }
            return (try? await ocr.recognizeText(in: img)) ?? ""
        }()
        let meta = AccessibilityReader.focusedWindowMetadata()

        let historyTurns: [VisionLLMConversationTurn] = {
            guard !ConversationStore.shared.hasActiveConversation,
                  let id = standaloneConversation,
                  let convo = ConversationStore.shared.conversation(id: id)
            else { return [] }
            return convo.turns.map { VisionLLMConversationTurn(user: $0.userText, assistant: $0.assistantText) }
        }()

        var input = VisionLLMInput(
            userPrompt: question,
            voiceTranscript: voiceTranscript,
            onScreenTextAX: axText,
            onScreenTextOCR: ocrText,
            images: images,
            windowTitle: meta.title,
            appName: meta.appName
        )
        let detectedLang = Self.detectLanguageFromText(question)
        input.responseLanguageCode = detectedLang
        input.conversationHistory = historyTurns
        didCaptureContext?()

        let provider = LLMProviderFactory.provider(for: settings.llmBackend)
        let answer = try await provider.answerQuestion(question: question, input: input, settings: settings)

        if !ConversationStore.shared.hasActiveConversation {
            let convoID: UUID = {
                if let existing = standaloneConversation { return existing }
                let id = ConversationStore.shared.beginConversation(
                    kind: .ask,
                    provider: settings.llmBackend.displayName,
                    claimActiveSlot: false
                )
                standaloneConversation = id
                return id
            }()
            ConversationStore.shared.appendTurn(
                to: convoID,
                userText: question.isEmpty ? voiceTranscript : question,
                assistantText: answer,
                appName: meta.appName,
                windowTitle: meta.title
            )
        }
        return answer
    }

    // MARK: - Live Mode (voice conversation)
    //
    // Live mode is now a continuous voice assistant — see `VoiceLiveSession`.
    // The pipeline holds a single shared session so the UI can observe its
    // published state via `pipeline.voiceLive`.

    // MARK: - Helpers

    private var toastGeneration: Int = 0

    private func showToast(_ message: String) {
        toastGeneration &+= 1
        let myGeneration = toastGeneration
        toastMessage = message
        // Compare by generation, not by string equality. Two back-to-back
        // toasts with the SAME message used to short-circuit the second's
        // 4-second timer because the first timer still saw its own text
        // present and cleared it on schedule, hiding the second toast
        // ~4s early.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            if self.toastGeneration == myGeneration {
                self.toastMessage = nil
            }
        }
    }

    private static let sharedCIContext = CIContext(options: nil)

    private static func nsImage(from pb: CVPixelBuffer) -> NSImage? {
        let ciImage = CIImage(cvPixelBuffer: pb)
        guard let cg = sharedCIContext.createCGImage(ciImage, from: ciImage.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: ciImage.extent.width, height: ciImage.extent.height))
    }

    private static func shortError(_ msg: String) -> String {
        let firstLine = msg.split(separator: "\n").first.map(String.init) ?? msg
        return firstLine.count > 80 ? String(firstLine.prefix(80)) + "…" : firstLine
    }

    private static func normalizedSarvamLanguageCode() -> String? {
        let raw = AppSettings.shared.sarvamLanguage.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty { return "en-IN" }
        return raw
    }

    /// Auto-detect language from transcript text based on Unicode script ranges.
    /// Falls back to the user's configured sarvamLanguage setting.
    static func detectLanguageFromText(_ text: String, fallback: String? = nil) -> String {
        let configured = (fallback ?? AppSettings.shared.sarvamLanguage).trimmingCharacters(in: .whitespacesAndNewlines)

        var devanagari = 0
        var bengali = 0
        var tamil = 0
        var telugu = 0
        var gujarati = 0
        var kannada = 0
        var malayalam = 0
        var gurmukhi = 0
        var latin = 0
        var total = 0

        for scalar in text.unicodeScalars {
            guard scalar.properties.isAlphabetic else { continue }
            total += 1
            switch scalar.value {
            case 0x0900...0x097F: devanagari += 1
            case 0x0980...0x09FF: bengali += 1
            case 0x0B80...0x0BFF: tamil += 1
            case 0x0C00...0x0C7F: telugu += 1
            case 0x0A80...0x0AFF: gujarati += 1
            case 0x0C80...0x0CFF: kannada += 1
            case 0x0D00...0x0D7F: malayalam += 1
            case 0x0A00...0x0A7F: gurmukhi += 1
            case 0x0041...0x007A, 0x00C0...0x024F: latin += 1
            default: break
            }
        }

        guard total > 3 else { return configured.isEmpty ? "en-IN" : configured }

        let threshold = total / 3
        if devanagari > threshold { return "hi-IN" }
        if bengali > threshold { return "bn-IN" }
        if tamil > threshold { return "ta-IN" }
        if telugu > threshold { return "te-IN" }
        if gujarati > threshold { return "gu-IN" }
        if kannada > threshold { return "kn-IN" }
        if malayalam > threshold { return "ml-IN" }
        if gurmukhi > threshold { return "pa-IN" }

        return configured.isEmpty ? "en-IN" : configured
    }
}
