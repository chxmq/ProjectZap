import AppKit
import Foundation

struct LiveGuideStepRequest {
    let goal: String
    let priorStepSummaries: [String]
    let image: NSImage
    let imagePixelWidth: Int
    let imagePixelHeight: Int
    let priorStepsCompleted: Int
    /// Pre-formatted accessibility element map (normalized coords already
    /// computed). Empty string when AX permission is unavailable.
    let accessibilityElementMap: String
}

protocol LiveGuideStepProvider {
    var backend: LLMBackend { get }
    func isConfigured(settings: AppSettingsSnapshot) -> Bool
    func fetchNextStep(request: LiveGuideStepRequest, settings: AppSettingsSnapshot) async throws -> LiveGuideStepResult
}

enum LiveGuideStepProviderFactory {
    static func provider(for backend: LLMBackend) -> LiveGuideStepProvider {
        switch backend {
        case .gemini:
            return LiveGuideGeminiStepProvider()
        case .openAI, .anthropic, .groq, .ollama, .customLocal:
            return LiveGuideVisionProvider(backend: backend)
        }
    }
}

private struct LiveGuideGeminiStepProvider: LiveGuideStepProvider {
    let backend: LLMBackend = .gemini

    func isConfigured(settings: AppSettingsSnapshot) -> Bool {
        guard let key = settings.apiKey(for: .gemini) else { return false }
        return !AppSettings.normalizeSingleLineSecret(key).isEmpty
    }

    func fetchNextStep(request: LiveGuideStepRequest, settings: AppSettingsSnapshot) async throws -> LiveGuideStepResult {
        guard let key = settings.apiKey(for: .gemini) else {
            throw NSError(domain: "Zap", code: 350, userInfo: [NSLocalizedDescriptionKey: "Missing Gemini API key."])
        }
        guard let pack = await LLMImageEncoding.jpegDataAndPixelSize(
            from: request.image,
            maxDimension: 2048,
            compression: 0.92
        ) else {
            throw NSError(domain: "Zap", code: 351, userInfo: [NSLocalizedDescriptionKey: "Could not encode screenshot."])
        }
        return try await LiveGuideGeminiClient.fetchNextStep(
            apiKey: key,
            preferredModel: settings.llmModel,
            goal: request.goal,
            priorStepSummaries: request.priorStepSummaries,
            jpegBase64: pack.data.base64EncodedString(),
            imagePixelWidth: pack.width,
            imagePixelHeight: pack.height,
            singleMonitorCapture: true,
            priorStepsCompleted: request.priorStepsCompleted,
            accessibilityElementMap: request.accessibilityElementMap
        )
    }
}

private struct LiveGuideVisionProvider: LiveGuideStepProvider {
    let backend: LLMBackend

    func isConfigured(settings: AppSettingsSnapshot) -> Bool {
        if backend.requiresAPIKey {
            guard let key = settings.apiKey(for: backend) else { return false }
            return !AppSettings.normalizeSingleLineSecret(key).isEmpty
        }
        return true
    }

    func fetchNextStep(request: LiveGuideStepRequest, settings: AppSettingsSnapshot) async throws -> LiveGuideStepResult {
        let provider = LLMProviderFactory.provider(for: backend)
        let prompt = LiveGuideGeminiClient.guidancePrompt(
            goal: request.goal,
            priorStepSummaries: request.priorStepSummaries,
            imagePixelWidth: request.imagePixelWidth,
            imagePixelHeight: request.imagePixelHeight,
            singleMonitorCapture: true,
            priorStepsCompleted: request.priorStepsCompleted,
            accessibilityElementMap: request.accessibilityElementMap
        )
        let input = VisionLLMInput(
            userPrompt: prompt,
            voiceTranscript: "",
            onScreenTextAX: "",
            onScreenTextOCR: "",
            images: [request.image],
            windowTitle: nil,
            appName: nil
        )
        let raw = try await provider.answerQuestion(
            question: prompt,
            input: input,
            settings: settings
        )
        if let parsed = LiveGuideGeminiClient.parseJson(raw) {
            return parsed
        }
        throw NSError(
            domain: "Zap",
            code: 352,
            userInfo: [NSLocalizedDescriptionKey: "\(backend.displayName) returned non-JSON Live Guide output."]
        )
    }
}
