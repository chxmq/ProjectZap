import AVFoundation
import Foundation
import Speech
import SwiftUI

// MARK: - Chat message model

enum ChatMessageRole: Equatable {
    case user
    case assistant
    case system
}

enum ChatFeatureTag: String {
    case guide = "Live Guide"
    case ask = "Ask"
    case liveChat = "Live Chat"
    case capture = "Capture"
    case summarize = "Summarize"
    case translate = "Translate"
    case dictate = "Dictate"
    case focus = "Focus"
    case history = "History"
    case settings = "Settings"
    case permissions = "Permissions"
    case help = "Help"
}

struct ChatMessage: Identifiable, Equatable {
    let id = UUID()
    let role: ChatMessageRole
    let text: String
    let timestamp: Date
    var featureTag: ChatFeatureTag?
    var isLoading: Bool

    init(role: ChatMessageRole, text: String, featureTag: ChatFeatureTag? = nil, isLoading: Bool = false) {
        self.role = role
        self.text = text
        self.timestamp = Date()
        self.featureTag = featureTag
        self.isLoading = isLoading
    }
}

// MARK: - ViewModel

@MainActor
final class ChatboxViewModel: ObservableObject {
    @Published var messages: [ChatMessage] = []
    @Published var inputText: String = ""
    @Published var isListening: Bool = false
    @Published var speechTranscript: String = ""
    @Published var speechError: String?
    @Published var isProcessing: Bool = false

    private let audioEngine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale.current)
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    weak var coordinator: AppCoordinator?

    init() {
        addWelcomeMessage()
    }

    private func addWelcomeMessage() {
        let welcome = ChatMessage(
            role: .system,
            text: "Hi! I'm Zap. Just tell me what you need — like \"help me subscribe to YouTube\" or \"how do I send a WhatsApp message\" and I'll guide you step by step."
        )
        messages.append(welcome)
    }

    func clearMessages() {
        messages.removeAll()
        addWelcomeMessage()
    }

    // MARK: - Submit

    func submit() {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if isListening { stopListening(submit: false) }
        inputText = ""

        let userMsg = ChatMessage(role: .user, text: trimmed)
        messages.append(userMsg)

        Task { await processCommand(trimmed) }
    }

    func processCommand(_ command: String) async {
        guard let coordinator else { return }
        isProcessing = true
        defer { isProcessing = false }

        let result = await coordinator.runChatboxCommand(command)

        switch result {
        case let .featureLaunched(tag, feedback):
            let msg = ChatMessage(role: .assistant, text: feedback, featureTag: tag)
            messages.append(msg)
            if tag == .guide {
                coordinator.dismissChatbox()
            }

        case let .chatResponse(text):
            let msg = ChatMessage(role: .assistant, text: text)
            messages.append(msg)

        case let .error(text):
            let msg = ChatMessage(role: .assistant, text: text)
            messages.append(msg)
        }
    }

    // MARK: - Speech Recognition

    func toggleListening() {
        if isListening {
            stopListening(submit: true)
        } else {
            startListening()
        }
    }

    func startListening() {
        speechTranscript = ""
        speechError = nil

        guard PermissionChecker.microphoneStatus == .authorized else {
            speechError = "Microphone permission is required."
            return
        }
        guard PermissionChecker.speechAuthorizationStatus == .authorized else {
            speechError = "Speech Recognition permission is required."
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            speechError = "Speech recognizer unavailable."
            return
        }

        // Fully tear down any previous session before starting fresh.
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }
        recognitionRequest = req

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            speechError = "Microphone isn't ready yet."
            return
        }

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            input.removeTap(onBus: 0)
            speechError = "Could not start audio: \(error.localizedDescription)"
            return
        }

        isListening = true
        recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    self.speechTranscript = result.bestTranscription.formattedString
                    self.inputText = self.speechTranscript
                    if result.isFinal {
                        self.stopListening(submit: true)
                    }
                }
                if let error {
                    let nsErr = error as NSError
                    if !nsErr.localizedDescription.lowercased().contains("cancel") {
                        self.speechError = error.localizedDescription
                    }
                    self.stopListening(submit: false)
                }
            }
        }
    }

    func stopListening(submit: Bool) {
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
        isListening = false

        if submit {
            let trimmed = speechTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                inputText = trimmed
                self.submit()
            }
        }
    }
}

// MARK: - Command result

enum ChatboxCommandResult {
    case featureLaunched(tag: ChatFeatureTag, feedback: String)
    case chatResponse(String)
    case error(String)
}
