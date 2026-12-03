import Foundation
import Speech

/// Speech-to-text using macOS Speech framework.
@MainActor
final class WhisperService: ObservableObject {
    @Published var isModelReady = false
    @Published var lastError: String?

    // Construct lazily. Creating SFSpeechRecognizer during app startup can
    // touch TCC before the app is fully responsible for its own privacy
    // prompts, which can make macOS kill Zap when launched from a dev tool.
    private var recognizer: SFSpeechRecognizer?

    /// Hard ceiling on a single transcription. Prevents the call from hanging
    /// forever if the recognizer never reports `isFinal` (silent audio,
    /// permissions revoked mid-call, framework hiccup).
    private static let transcribeTimeout: Duration = .seconds(20)

    func warmUp(model _: String? = nil) async {
        lastError = nil
        guard SFSpeechRecognizer.authorizationStatus() != .denied else {
            isModelReady = false
            lastError = "Speech recognition permission denied."
            return
        }

        await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { status in
                Task { @MainActor in
                    switch status {
                    case .authorized:
                        self.isModelReady = true
                    default:
                        self.isModelReady = false
                        self.lastError = "Speech authorization status: \(status)"
                    }
                    cont.resume()
                }
            }
        }
    }

    func transcribe(audioFile url: URL) async throws -> String {
        guard let recognizer = currentRecognizer() else {
            throw NSError(domain: "Zap", code: 700, userInfo: [NSLocalizedDescriptionKey: "No speech recognizer available"])
        }
        if !isModelReady { await warmUp() }
        guard isModelReady else {
            throw NSError(domain: "Zap", code: 701, userInfo: [NSLocalizedDescriptionKey: lastError ?? "Speech not authorized"])
        }

        let box = TranscriptionTaskBox()
        return try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask {
                try await Self.runRecognition(recognizer: recognizer, url: url, box: box)
            }
            group.addTask {
                try await Task.sleep(for: Self.transcribeTimeout)
                box.cancel()
                throw NSError(
                    domain: "Zap",
                    code: 702,
                    userInfo: [NSLocalizedDescriptionKey: "Speech transcription timed out"]
                )
            }
            defer { box.cancel() }
            // Whichever returns first wins; cancel the rest.
            let result = try await group.next() ?? ""
            group.cancelAll()
            return result
        }
    }

    /// Holds the in-flight `SFSpeechRecognitionTask` so a timeout or
    /// cancellation can tear it down — otherwise Apple's task keeps running
    /// after the task group returns.
    private final class TranscriptionTaskBox: @unchecked Sendable {
        private let lock = NSLock()
        private var speechTask: SFSpeechRecognitionTask?

        func set(_ task: SFSpeechRecognitionTask?) {
            lock.lock()
            speechTask = task
            lock.unlock()
        }

        func cancel() {
            lock.lock()
            speechTask?.cancel()
            speechTask = nil
            lock.unlock()
        }
    }

    private func currentRecognizer() -> SFSpeechRecognizer? {
        if let recognizer { return recognizer }
        let created = SFSpeechRecognizer(locale: Locale.current)
        recognizer = created
        return created
    }

    private static func runRecognition(
        recognizer: SFSpeechRecognizer,
        url: URL,
        box: TranscriptionTaskBox
    ) async throws -> String {
        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false

        return try await withCheckedThrowingContinuation { continuation in
            let lock = NSLock()
            var didResume = false

            func resumeOnce(_ result: Result<String, Error>) {
                lock.lock()
                defer { lock.unlock() }
                guard !didResume else { return }
                didResume = true
                box.cancel()
                switch result {
                case let .success(text): continuation.resume(returning: text)
                case let .failure(error): continuation.resume(throwing: error)
                }
            }

            let task = recognizer.recognitionTask(with: request) { result, error in
                if let error {
                    resumeOnce(.failure(error))
                    return
                }
                guard let result else { return }
                if result.isFinal {
                    resumeOnce(.success(result.bestTranscription.formattedString))
                }
            }
            box.set(task)
        }
    }
}
