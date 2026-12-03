import AppKit
import Foundation

/// Groq cloud inference. Speaks the OpenAI chat-completions wire format
/// at `https://api.groq.com/openai/v1`, so we delegate entirely to
/// `OpenAICompatibleClient`.
///
/// Note on vision models: only certain Groq models accept `image_url`
/// content parts (currently `llama-3.2-{11b,90b}-vision-preview`).
/// For text-only Groq models, the image parts will be silently ignored
/// by the server — Zap's pipeline already produces a useful summary from
/// OCR + accessibility text alone, so this degrades gracefully.
struct GroqProvider: LLMProvider {
    private static let baseURL = URL(string: "https://api.groq.com/openai/v1")!

    func summarizeContext(_ input: VisionLLMInput, settings: AppSettingsSnapshot) async throws -> String {
        try await client(for: settings).chat(
            system: LLMPrompts.contextSystemAppendingResponseLanguage(input),
            userText: LLMPrompts.context(input),
            images: input.images,
            model: settings.llmModel,
            maxImageDimension: CGFloat(settings.maxImageDimension)
        )
    }

    func answerQuestion(question: String, input: VisionLLMInput, settings: AppSettingsSnapshot) async throws -> String {
        try await client(for: settings).chat(
            system: LLMPrompts.askSystemAppendingResponseLanguage(input),
            userText: LLMPrompts.answer(question: question, input: input),
            images: input.images,
            model: settings.llmModel,
            maxImageDimension: CGFloat(settings.maxImageDimension)
        )
    }

    private func client(for settings: AppSettingsSnapshot) -> OpenAICompatibleClient {
        OpenAICompatibleClient(
            baseURL: Self.baseURL,
            apiKey: settings.apiKey,
            providerName: "Groq",
            requestTimeout: 30,  // Groq is famously fast — short timeout surfaces real issues sooner
            requiresAPIKey: true
        )
    }
}
