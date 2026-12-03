import AppKit
import Foundation
import SwiftUI

// MARK: - Provider

enum LLMBackend: String, CaseIterable, Identifiable {
    case openAI
    case anthropic
    case gemini
    case groq
    case ollama
    case customLocal

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .openAI: "OpenAI"
        case .anthropic: "Anthropic"
        case .gemini: "Google Gemini"
        case .groq: "Groq"
        case .ollama: "Ollama (Local)"
        case .customLocal: "Custom (Local)"
        }
    }

    var tagline: String {
        switch self {
        case .openAI: "GPT-4o vision"
        case .anthropic: "Claude 3.5 Sonnet"
        case .gemini: "Gemini 3.5 Flash-Lite"
        case .groq: "Fastest cloud inference"
        case .ollama: "Qwen3-VL — runs offline"
        case .customLocal: "Any OpenAI-compatible server"
        }
    }

    var defaultModel: String {
        switch self {
        case .openAI: "gpt-4o"
        case .anthropic: "claude-3-5-sonnet-20241022"
        case .gemini: "gemini-3.5-flash-lite"
        case .groq: "llama-3.2-90b-vision-preview"
        case .ollama: "qwen3-vl:8b"
        case .customLocal: "~/.zap/models/fastvlm-1.5b"
        }
    }

    /// Whether this backend authenticates via Bearer API key. Local backends
    /// (Ollama, Custom) skip the key by default but Custom *may* carry an
    /// optional auth token for proxied / self-hosted setups.
    var requiresAPIKey: Bool {
        switch self {
        case .openAI, .anthropic, .gemini, .groq: true
        case .ollama, .customLocal: false
        }
    }

}

// MARK: - Hotkey actions

enum HotkeyAction: String, CaseIterable, Identifiable, Codable {
    // Raw values are the names earlier versions stored, so saved bindings carry over.
    case openZap = "study"
    case toggleZap = "toggleHUD"
    case speak = "live"
    case nextStep = "liveGuide"
    case history

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .openZap: "Open Zap"
        case .toggleZap: "Show or Hide Zap"
        case .speak: "Speak to Zap"
        case .nextStep: "Next Guide Step"
        case .history: "Open History"
        }
    }

    var description: String {
        switch self {
        case .openZap: "Open Zap: ask about your screen, or say what to do."
        case .toggleZap: "Show the notch panel, or tuck it away."
        case .speak: "Open Zap and start listening; speak a question or a task."
        case .nextStep: "While a guide runs, skip to the next step."
        case .history: "Open the list of questions and tasks you have done."
        }
    }

    var defaultBinding: HotkeyBinding {
        let cmdShift = NSEvent.ModifierFlags([.command, .shift]).rawValue
        switch self {
        case .openZap: return HotkeyBinding(keyCode: 49 /* Space */, flags: cmdShift)
        case .toggleZap: return HotkeyBinding(keyCode: 41 /* ; */, flags: cmdShift)
        case .speak: return HotkeyBinding(keyCode: 37 /* L */, flags: cmdShift)
        case .nextStep: return HotkeyBinding(keyCode: 5 /* G */, flags: cmdShift)
        case .history: return HotkeyBinding(keyCode: 16 /* Y */, flags: cmdShift)
        }
    }
}

struct HotkeyBinding: Equatable, Codable {
    var keyCode: UInt16
    var flags: UInt
}

// MARK: - Hotkey labels

enum HotkeyKeycodes {
    /// Best-effort label for a key code; the press-to-record UI will store the
    /// actual code, but we still need readable labels for display.
    static func label(for keyCode: UInt16) -> String {
        if let mapped = labelMap[keyCode] { return mapped }
        return "Key \(keyCode)"
    }

    static let labelMap: [UInt16: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
        8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
        16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6",
        23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0",
        30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 36: "Return",
        37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",",
        44: "/", 45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Space",
        50: "`", 51: "Delete", 53: "Esc", 76: "Enter", 123: "←", 124: "→",
        125: "↓", 126: "↑",
    ]
}

// MARK: - Snapshot

/// Immutable, sendable view of the subset of `AppSettings` that LLM
/// providers and the capture pipeline actually need at call time.
///
/// Why this exists: `AppSettings` is an `ObservableObject` whose
/// `@Published` properties are intended to be read on the main thread
/// (SwiftUI observation is main-thread). Provider methods are async and
/// run on the cooperative thread pool, so reading `AppSettings.shared.*`
/// directly from inside a provider was a textbook data race. Capturing
/// a `Snapshot` once on the main actor before kicking off the provider
/// call sidesteps the race entirely without needing every read site to
/// hop manually.
struct AppSettingsSnapshot: Sendable {
    let llmBackend: LLMBackend
    let llmModel: String
    let apiKey: String?
    let ollamaBaseURL: String
    let customLocalBaseURL: String
    /// Per-provider key lookups, read once on the main actor at snapshot
    /// time. Useful when a code path knows it wants a *specific* provider's
    /// key regardless of the currently-selected backend (e.g. Live Guide
    /// always wants the Gemini key).
    let apiKeysByBackend: [LLMBackend: String]

    func apiKey(for backend: LLMBackend) -> String? {
        apiKeysByBackend[backend]
    }
}

// MARK: - AppSettings

/// `AppSettings` itself is *not* `@MainActor` — too many UI bindings would
/// have to switch to async reads. Instead, provider/pipeline code that
/// runs off the main actor takes an `AppSettingsSnapshot` produced from
/// the main thread, while UI code keeps reading the published properties
/// directly under SwiftUI's normal main-thread guarantee.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard
    private var apiKeyCache: [String: String] = [:]
    private var apiKeyCacheLoaded = false
    private var apiKeyCacheDeferred = true

    @Published var llmBackend: LLMBackend {
        didSet { defaults.set(llmBackend.rawValue, forKey: Keys.llmBackend) }
    }

    @Published var llmModel: String {
        didSet {
            defaults.set(llmModel, forKey: Keys.llmModel)
            // Also remember the model the user chose for *this specific provider*
            // so switching providers and back doesn't clobber it.
            persistPerProviderModel()
        }
    }

    /// Base URL for the local Ollama daemon. Stored without a trailing
    /// `/v1` — Zap appends it (or `/api/...`) per request.
    @Published var ollamaBaseURL: String {
        didSet { defaults.set(ollamaBaseURL, forKey: Keys.ollamaBaseURL) }
    }

    /// Full base URL for a user-configured OpenAI-compatible endpoint
    /// (LM Studio, llama.cpp server, vLLM, OpenRouter, …). Should already
    /// include `/v1` if the server expects it.
    @Published var customLocalBaseURL: String {
        didSet { defaults.set(customLocalBaseURL, forKey: Keys.customLocalBaseURL) }
    }

    @Published var hotkeyBindings: [HotkeyAction: HotkeyBinding] {
        didSet { persistHotkeys() }
    }

    /// API key for the **currently selected** provider. Each provider has its own
    /// keychain entry so switching providers no longer wipes another's key.
    var apiKey: String? {
        get { cachedAPIKey(for: llmBackend) }
        set {
            do {
                try setAPIKey(newValue)
            } catch {
                NSLog("Zap: could not save API key — %@", error.localizedDescription)
            }
        }
    }

    /// Saves the API key. Throws if the keychain rejects the write so the UI can
    /// surface a real failure (full disk, locked keychain, etc.) instead of pretending success.
    func setAPIKey(_ value: String?, for backend: LLMBackend? = nil) throws {
        warmAPIKeyCache()
        let target = backend ?? llmBackend
        let account = keychainAccount(for: target)
        let existingRaw = apiKeyCache[account]
        let normalized: String?
        if let v = value, !v.isEmpty {
            let n = Self.normalizeSingleLineSecret(v)
            normalized = n.isEmpty ? nil : n
        } else {
            normalized = nil
        }
        let existingNorm = existingRaw.map { Self.normalizeSingleLineSecret($0) } ?? nil
        if normalized == existingNorm { return }

        if let v = normalized {
            try KeychainHelper.set(v, for: account)
            apiKeyCache[account] = v
        } else {
            try KeychainHelper.delete(account)
            apiKeyCache.removeValue(forKey: account)
        }
        objectWillChange.send()
    }

    func apiKey(for backend: LLMBackend) -> String? {
        cachedAPIKey(for: backend)
    }

    private func cachedAPIKey(for backend: LLMBackend) -> String? {
        let account = keychainAccount(for: backend)
        if let cached = apiKeyCache[account] { return cached }
        if apiKeyCacheLoaded { return nil }
        if apiKeyCacheDeferred { return nil }
        loadAPIKeyCache()
        return apiKeyCache[account]
    }

    /// Call this explicitly before any code that actually needs API keys
    /// (e.g. snapshot, settings UI, provider calls). Avoids triggering
    /// macOS keychain prompts on every app launch for unsigned builds.
    func warmAPIKeyCache() {
        loadAPIKeyCache()
    }

    private func loadAPIKeyCache() {
        guard !apiKeyCacheLoaded else { return }
        apiKeyCacheLoaded = true
        apiKeyCacheDeferred = false
        for b in LLMBackend.allCases {
            let acct = keychainAccount(for: b)
            if let k = KeychainHelper.get(acct) {
                apiKeyCache[acct] = k
            }
        }
    }

    /// Trims ends, strips BOM / zero-width chars, removes embedded whitespace
    /// so pasted keys (PDF, email, Slack) still match `AIza…` checks and HTTP headers.
    static func normalizeSingleLineSecret(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        s.unicodeScalars.removeAll { u in
            u == "\u{FEFF}" || u == "\u{200B}" || u == "\u{200C}" || u == "\u{200D}"
        }
        return s.replacingOccurrences(of: "\\s+", with: "", options: .regularExpression)
    }

    private func keychainAccount(for backend: LLMBackend) -> String {
        "zap.apiKey.\(backend.rawValue)"
    }

    // MARK: - Snapshot

    /// Captures the subset of state that off-main-actor code (LLM
    /// providers, capture pipeline) needs into a `Sendable` value. Call
    /// this from the main thread immediately before kicking off a
    /// provider request.
    @MainActor
    func snapshot() -> AppSettingsSnapshot {
        warmAPIKeyCache()
        var keys: [LLMBackend: String] = [:]
        for backend in LLMBackend.allCases {
            if let k = apiKeyCache[keychainAccount(for: backend)] {
                keys[backend] = k
            }
        }
        return AppSettingsSnapshot(
            llmBackend: llmBackend,
            llmModel: llmModel,
            apiKey: keys[llmBackend],
            ollamaBaseURL: ollamaBaseURL,
            customLocalBaseURL: customLocalBaseURL,
            apiKeysByBackend: keys
        )
    }

    // MARK: - Per-provider model

    /// Returns the user's saved model id for `backend`, or that provider's default.
    func model(for backend: LLMBackend) -> String {
        let map = defaults.dictionary(forKey: Keys.llmModelPerProvider) as? [String: String] ?? [:]
        if let saved = map[backend.rawValue], !saved.isEmpty { return saved }
        return backend.defaultModel
    }

    private func persistPerProviderModel() {
        var map = defaults.dictionary(forKey: Keys.llmModelPerProvider) as? [String: String] ?? [:]
        map[llmBackend.rawValue] = llmModel
        defaults.set(map, forKey: Keys.llmModelPerProvider)
    }

    // MARK: - Hotkey helpers

    func binding(for action: HotkeyAction) -> HotkeyBinding {
        hotkeyBindings[action] ?? action.defaultBinding
    }

    func setBinding(_ binding: HotkeyBinding, for action: HotkeyAction) {
        hotkeyBindings[action] = binding
    }

    func resetBinding(for action: HotkeyAction) {
        hotkeyBindings[action] = action.defaultBinding
    }

    func displayName(for action: HotkeyAction) -> String {
        Self.displayName(for: binding(for: action))
    }

    static func displayName(for binding: HotkeyBinding) -> String {
        let flags = NSEvent.ModifierFlags(rawValue: binding.flags)
        var parts: [String] = []
        if flags.contains(.control) { parts.append("⌃") }
        if flags.contains(.option) { parts.append("⌥") }
        if flags.contains(.shift) { parts.append("⇧") }
        if flags.contains(.command) { parts.append("⌘") }
        return parts.joined() + HotkeyKeycodes.label(for: binding.keyCode)
    }

    private func persistHotkeys() {
        var raw: [String: [String: Int]] = [:]
        for (action, binding) in hotkeyBindings {
            raw[action.rawValue] = ["k": Int(binding.keyCode), "f": Int(binding.flags)]
        }
        defaults.set(raw, forKey: Keys.hotkeyBindings)
    }

    // MARK: - Keys

    private enum Keys {
        static let llmBackend = "zap.llmBackend"
        static let llmModel = "zap.llmModel"
        static let llmModelPerProvider = "zap.llmModel.byProvider"
        static let ollamaBaseURL = "zap.ollama.baseURL"
        static let customLocalBaseURL = "zap.customLocal.baseURL"
        static let hotkeyBindings = "zap.hotkeyBindings.v2"
        // Legacy keys kept only for one-time migration in init():
        static let legacyPrimaryHotkeyFlags = "zap.primaryHotkeyFlags"
        static let legacyPrimaryHotkeyKeyCode = "zap.primaryHotkeyKeyCode"
    }

    /// Defaults for new local backends, kept in one place so the UI's
    /// "Reset to default" buttons stay in sync with the canonical values.
    enum LocalDefaults {
        static let ollamaBaseURL = "http://localhost:11434"
        static let customLocalBaseURL = "http://127.0.0.1:8080/v1"
        static let customLocalModel = "~/.zap/models/fastvlm-1.5b"
        static let legacyCustomLocalBaseURL = "http://localhost:1234/v1"
        static let legacyCustomLocalModel = "qwen3-vl:8b"
    }

    /// Legacy single-account name used in pre-1.0 builds. Migrated on first launch.
    private static let legacyAPIKeyAccount = "zap.openai_style_api_key"

    // MARK: - Init / migration

    private init() {
        // Provider
        let backend: LLMBackend
        if let raw = defaults.string(forKey: Keys.llmBackend), let b = LLMBackend(rawValue: raw) {
            backend = b
        } else {
            backend = .gemini
        }
        llmBackend = backend
        let stored = defaults.string(forKey: Keys.llmModel)
        // Gemini 2.0/2.5 IDs saved by earlier builds no longer serve requests.
        llmModel = stored.flatMap { $0.hasPrefix("gemini-2.") ? nil : $0 } ?? backend.defaultModel

        // Local provider URLs
        ollamaBaseURL = defaults.string(forKey: Keys.ollamaBaseURL)
            ?? LocalDefaults.ollamaBaseURL
        let savedCustomLocalBaseURL = defaults.string(forKey: Keys.customLocalBaseURL)
        if savedCustomLocalBaseURL == LocalDefaults.legacyCustomLocalBaseURL {
            customLocalBaseURL = LocalDefaults.customLocalBaseURL
            defaults.set(LocalDefaults.customLocalBaseURL, forKey: Keys.customLocalBaseURL)
        } else {
            customLocalBaseURL = savedCustomLocalBaseURL ?? LocalDefaults.customLocalBaseURL
        }
        // Hotkey bindings (with migration from legacy single-binding layout)
        if let raw = defaults.dictionary(forKey: Keys.hotkeyBindings) as? [String: [String: Int]] {
            var loaded: [HotkeyAction: HotkeyBinding] = [:]
            for action in HotkeyAction.allCases {
                if let entry = raw[action.rawValue], let k = entry["k"], let f = entry["f"] {
                    loaded[action] = HotkeyBinding(keyCode: UInt16(k), flags: UInt(f))
                } else {
                    loaded[action] = action.defaultBinding
                }
            }
            hotkeyBindings = loaded
        } else {
            // Migrate from legacy single-binding keys, then fall back to defaults.
            var bindings: [HotkeyAction: HotkeyBinding] = [:]
            for action in HotkeyAction.allCases {
                bindings[action] = action.defaultBinding
            }
            if defaults.object(forKey: Keys.legacyPrimaryHotkeyKeyCode) != nil {
                let code = UInt16(defaults.integer(forKey: Keys.legacyPrimaryHotkeyKeyCode))
                let flags = UInt(defaults.integer(forKey: Keys.legacyPrimaryHotkeyFlags))
                bindings[.toggleZap] = HotkeyBinding(keyCode: code, flags: flags)
            }
            hotkeyBindings = bindings
        }

        // Upgrade old Custom(Local) defaults (`localhost:1234` / `qwen3-vl`)
        // to the FastVLM 1.5B profile used by this app.
        migrateCustomLocalModelDefaultsIfNeeded(currentBackend: backend)

        // One-time migration: copy any legacy single-account API key into the
        // new per-provider entry for the currently-selected backend.
        // Guarded by a defaults flag so we don't hit the keychain on every launch.
        if !defaults.bool(forKey: "zap.legacyKeyMigrated") {
            defaults.set(true, forKey: "zap.legacyKeyMigrated")
            if let legacy = KeychainHelper.get(Self.legacyAPIKeyAccount), !legacy.isEmpty {
                let target = "zap.apiKey.\(backend.rawValue)"
                if KeychainHelper.get(target) == nil {
                    try? KeychainHelper.set(legacy, for: target)
                }
                try? KeychainHelper.delete(Self.legacyAPIKeyAccount)
            }
        }
    }

    private func migrateCustomLocalModelDefaultsIfNeeded(currentBackend: LLMBackend) {
        var map = defaults.dictionary(forKey: Keys.llmModelPerProvider) as? [String: String] ?? [:]
        let customKey = LLMBackend.customLocal.rawValue
        let existingCustom = map[customKey]
        let shouldUpdatePerProvider = existingCustom == nil || existingCustom == LocalDefaults.legacyCustomLocalModel
        if shouldUpdatePerProvider {
            map[customKey] = LocalDefaults.customLocalModel
            defaults.set(map, forKey: Keys.llmModelPerProvider)
        }

        guard currentBackend == .customLocal else { return }
        let storedCurrent = defaults.string(forKey: Keys.llmModel)
        if storedCurrent == nil || storedCurrent == LocalDefaults.legacyCustomLocalModel {
            llmModel = LocalDefaults.customLocalModel
            defaults.set(LocalDefaults.customLocalModel, forKey: Keys.llmModel)
        }
    }

    func resetHotkeyToDefault() {
        for action in HotkeyAction.allCases {
            hotkeyBindings[action] = action.defaultBinding
        }
    }

}
