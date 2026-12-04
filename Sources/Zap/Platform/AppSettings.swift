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
        case .openAI: "GPT-6.1 Terra · GPT-6 Luna"
        case .anthropic: "Claude Opus 5.5 · Haiku 5.5"
        case .gemini: "Gemini 4 · 3.5 Flash-Lite"
        case .groq: "Qwen 3.8 27B · fastest cloud"
        case .ollama: "Qwen 3.5 9B · runs offline"
        case .customLocal: "Any OpenAI-compatible server"
        }
    }

    /// The model each provider leads with. Current as of December 2026.
    var defaultModel: String {
        switch self {
        case .openAI: "gpt-6.1-terra"
        case .anthropic: "claude-opus-5-5"
        case .gemini: "gemini-4-hydrogen"
        case .groq: "qwen/qwen3.8-27b"
        case .ollama: "qwen3.5:9b"
        case .customLocal: "~/.zap/models/fastvlm-1.5b"
        }
    }

    /// Current models worth picking, best first; every one reads images (checked on each provider's
    /// model page, December 2026). Any other id can still be typed in.
    var suggestedModels: [String] {
        switch self {
        case .openAI: ["gpt-6.1-terra", "gpt-6-luna"]
        case .anthropic: ["claude-opus-5-5", "claude-sonnet-5-5", "claude-haiku-5-5", "claude-fable-5-2"]
        case .gemini: ["gemini-4-hydrogen", "gemini-4-neon", "gemini-4-carbon", "gemini-3.8-flash", "gemini-3.5-flash-lite"]
        case .groq: ["qwen/qwen3.8-27b"]
        case .ollama: ["qwen3.5:9b", "qwen3.8:27b", "qwen3.5:4b"]
        case .customLocal: []
        }
    }

    /// How this provider's API keys begin, to catch a paste that lost its first characters.
    var keyPrefixes: [String] {
        switch self {
        case .anthropic: ["sk-ant-"]
        case .openAI: ["sk-"]
        case .groq: ["gsk_"]
        case .gemini: ["AIza", "AQ."]   // AQ.: the newer Google key format, issued alongside AIza keys
        case .ollama, .customLocal: []
        }
    }

    /// The accepted beginnings, for messages: “AIza” or “AQ.”.
    var keyPrefixText: String { keyPrefixes.map { "“\($0)”" }.joined(separator: " or ") }

    /// True when a non-empty key starts with none of `keyPrefixes`; Settings warns but still saves it.
    func keyMismatch(_ key: String) -> Bool {
        !keyPrefixes.isEmpty && !key.isEmpty && !keyPrefixes.contains { key.hasPrefix($0) }
    }

    /// Defaults earlier builds saved that no longer serve requests; a saved one means "use the current default".
    static func isRetired(_ model: String) -> Bool {
        model.hasPrefix("gemini-2.")
            || ["gpt-4o", "claude-3-5-sonnet-20241022", "llama-3.2-90b-vision-preview"].contains(model)
        // Not qwen3-vl:8b: it was only Custom (Local)'s old default (migrated on its own below) and is a
        // real Ollama vision model; listing it here silently swapped a user's Ollama pick for an uninstalled one.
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

    /// ⌃⌥⌘, like Zap's built-ins: the tap consumes hotkeys, and ⇧⌘ combos belong to other apps (⇧⌘G = Go to Folder).
    var defaultBinding: HotkeyBinding {
        let ctrlOptCmd = NSEvent.ModifierFlags([.control, .option, .command]).rawValue
        switch self {
        case .openZap: return HotkeyBinding(keyCode: 49 /* Space */, flags: ctrlOptCmd)
        case .toggleZap: return HotkeyBinding(keyCode: 41 /* ; */, flags: ctrlOptCmd)
        case .speak: return HotkeyBinding(keyCode: 37 /* L */, flags: ctrlOptCmd)
        case .nextStep: return HotkeyBinding(keyCode: 5 /* G */, flags: ctrlOptCmd)
        case .history: return HotkeyBinding(keyCode: 16 /* Y */, flags: ctrlOptCmd)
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

/// API keys read once on the main actor, so async model calls never read
/// `AppSettings` off the main thread.
struct AppSettingsSnapshot: Sendable {
    let apiKeysByBackend: [LLMBackend: String]

    func apiKey(for backend: LLMBackend) -> String? {
        apiKeysByBackend[backend]
    }
}

// MARK: - AppSettings

/// Not `@MainActor`: SwiftUI reads the published properties on the main
/// thread, and code off the main actor takes an `AppSettingsSnapshot`.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard
    private var apiKeyCache: [String: String] = [:]
    private var apiKeyCacheLoaded = false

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
    var apiKey: String? { cachedAPIKey(for: llmBackend) }

    /// Saves the API key. Throws if the keychain rejects the write so the UI can
    /// surface a real failure (full disk, locked keychain, etc.) instead of pretending success.
    func setAPIKey(_ value: String?) throws {
        warmAPIKeyCache()
        let account = keychainAccount(for: llmBackend)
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

    /// Nil until the cache is warmed, so launching never reads the Keychain.
    private func cachedAPIKey(for backend: LLMBackend) -> String? {
        apiKeyCache[keychainAccount(for: backend)]
    }

    /// Call this explicitly before any code that actually needs API keys
    /// (snapshot, saving a key). Avoids triggering macOS keychain prompts
    /// on every app launch for unsigned builds.
    func warmAPIKeyCache() {
        guard !apiKeyCacheLoaded else { return }
        apiKeyCacheLoaded = true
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

    /// Call on the main actor right before a model request.
    @MainActor
    func snapshot() -> AppSettingsSnapshot {
        warmAPIKeyCache()
        var keys: [LLMBackend: String] = [:]
        for backend in LLMBackend.allCases {
            if let k = apiKeyCache[keychainAccount(for: backend)] {
                keys[backend] = k
            }
        }
        return AppSettingsSnapshot(apiKeysByBackend: keys)
    }

    // MARK: - Per-provider model

    /// Returns the user's saved model id for `backend`, or that provider's default.
    func model(for backend: LLMBackend) -> String {
        let map = defaults.dictionary(forKey: Keys.llmModelPerProvider) as? [String: String] ?? [:]
        if let saved = map[backend.rawValue], !saved.isEmpty, !LLMBackend.isRetired(saved) { return saved }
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

    /// Saves `binding` unless `rejection` refuses it; returns the reason it was refused.
    @discardableResult
    func setBinding(_ binding: HotkeyBinding, for action: HotkeyAction) -> String? {
        if let reason = Self.rejection(for: binding, action: action, existing: hotkeyBindings) { return reason }
        hotkeyBindings[action] = binding
        return nil
    }

    /// Why `binding` can't be `action`'s hotkey, or nil. The tap consumes the combo system-wide and
    /// matches modifiers exactly, so ⇧/⌥-only combos would eat typed characters, and a combo
    /// already registered elsewhere would never fire.
    static func rejection(for binding: HotkeyBinding, action: HotkeyAction,
                          existing: [HotkeyAction: HotkeyBinding]) -> String? {
        let flags = HotkeyManager.tapFlags(binding)
        guard !flags.isDisjoint(with: [.maskCommand, .maskControl]) else { return "Needs ⌘ or ⌃" }
        // GuideModule's built-ins: ⌃⌥⌘V hold-to-talk, ⌃⌥⌘N re-detect.
        if flags == KeyEventTap.cmdOptCtrl && [9, 45].contains(binding.keyCode) { return "Reserved by Zap" }
        if let other = existing.first(where: {
            $0.key != action && $0.value.keyCode == binding.keyCode && HotkeyManager.tapFlags($0.value) == flags
        })?.key {
            return "Used by \(other.displayName)"
        }
        return nil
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

    /// Stored numbers come from UserDefaults (editable by hand); a plain UInt16(-1) would trap at launch.
    static func decodeBinding(keyCode: Int, flags: Int, action: HotkeyAction) -> HotkeyBinding {
        guard let k = UInt16(exactly: keyCode), let f = UInt(exactly: flags) else { return action.defaultBinding }
        return HotkeyBinding(keyCode: k, flags: f)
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
        // v3: defaults moved from ⇧⌘ to ⌃⌥⌘; custom bindings reset once (pre-release).
        static let hotkeyBindings = "zap.hotkeyBindings.v3"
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
        llmModel = stored.flatMap { LLMBackend.isRetired($0) ? nil : $0 } ?? backend.defaultModel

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
                    loaded[action] = Self.decodeBinding(keyCode: k, flags: f, action: action)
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
                bindings[.toggleZap] = Self.decodeBinding(
                    keyCode: defaults.integer(forKey: Keys.legacyPrimaryHotkeyKeyCode),
                    flags: defaults.integer(forKey: Keys.legacyPrimaryHotkeyFlags), action: .toggleZap)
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
