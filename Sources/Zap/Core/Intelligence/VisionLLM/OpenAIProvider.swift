import AppKit
import Foundation

/// Cloud OpenAI provider. A thin facade over `OpenAICompatibleClient`,
/// kept as its own type so `LLMProviderFactory` (and the Settings UI)
/// can reason about backends symbolically.
struct OpenAIProvider: LLMProvider {
    private static let baseURL = URL(string: "https://api.openai.com/v1")!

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
            providerName: "OpenAI",
            requiresAPIKey: true
        )
    }
}
