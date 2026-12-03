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

    /// Whether Settings exposes a configurable base-URL field for this
    /// backend (only true for local providers).
    var supportsCustomBaseURL: Bool {
        switch self {
        case .ollama, .customLocal: true
        default: false
        }
    }

    /// Whether this backend runs entirely on the user's machine. Drives the
    /// privacy badge in the UI.
    var isLocal: Bool {
        switch self {
        case .ollama, .customLocal: true
        default: false
        }
    }
}

// MARK: - Overlay style

enum WidgetOverlayStyle: String, CaseIterable, Identifiable {
    case full
    case compactDots

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .full: "Full widget"
        case .compactDots: "4 buttons"
        }
    }

    var description: String {
        switch self {
        case .full: "Show the full Zap control panel."
        case .compactDots: "Show four colored action buttons (Capture, Ask, Live, Live Guide) plus a menu."
        }
    }
}

// MARK: - Capture quality

/// Friendly preset for "how much detail to send to the AI" — replaces the
/// raw pixel slider with a recognizable, intent-based picker.
enum CaptureQuality: String, CaseIterable, Identifiable {
    case standard
    case high
    case ultra

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .standard: "Standard"
        case .high: "High"
        case .ultra: "Ultra"
        }
    }

    var description: String {
        switch self {
        case .standard: "Faster + cheapest. Good for chat-style summaries."
        case .high: "Balanced detail. Recommended for most workflows."
        case .ultra: "Maximum detail. Slower and uses more tokens."
        }
    }

    /// Longest edge in pixels for the encoded screenshot sent to the LLM.
    var maxImageDimension: Double {
        switch self {
        case .standard: 1280
        case .high: 1920
        case .ultra: 2560
        }
    }
}

// MARK: - Capture region

/// Describes which slice of the user's screen Zap captures.
enum CaptureRegion: Equatable {
    /// The whole primary display.
    case fullScreen
    /// Whatever window has focus at the moment capture starts.
    case activeWindow
    /// A specific user-drawn rectangle. Stored in **AppKit screen coordinates**
    /// (origin: bottom-left of the primary display, in points). The
    /// `displayID` identifies which physical display the rect was drawn on,
    /// so we can map it onto the correct `SCDisplay` at capture time.
    case custom(CGRect, displayID: CGDirectDisplayID)

    var modeID: String {
        switch self {
        case .fullScreen: "fullScreen"
        case .activeWindow: "activeWindow"
        case .custom: "custom"
        }
    }

    var displayName: String {
        switch self {
        case .fullScreen: "Full screen"
        case .activeWindow: "Active window"
        case .custom: "Custom region"
        }
    }

    var description: String {
        switch self {
        case .fullScreen: "Send the whole primary display."
        case .activeWindow: "Send only the focused window's frame."
        case .custom: "Send a fixed rectangle you drew on a specific display."
        }
    }

    var customRect: CGRect? {
        if case let .custom(rect, _) = self { return rect }
        return nil
    }
}

// MARK: - Hotkey actions

enum HotkeyAction: String, CaseIterable, Identifiable, Codable {
    case study
    case toggleHUD
    case captureContext
    case ask
    case live
    /// Next Live Guide step, or start a new session (Gemini on-screen highlight).
    case liveGuide

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .study: "Open Zap"
        case .toggleHUD: "Toggle Zap HUD"
        case .captureContext: "Capture Context"
        case .ask: "Ask About Screen"
        case .live: "Toggle Voice Live"
        case .liveGuide: "Live Guide"
        }
    }

    var description: String {
        switch self {
        case .study: "Open Zap: ask about your screen, or say what to do."
        case .toggleHUD: "Show / hide the floating widget."
        case .captureContext: "Start (or stop) recording screen + voice."
        case .ask: "Open the Ask popover near the cursor."
        case .live: "Start (or stop) the voice conversation."
        case .liveGuide: "During Live Guide, advance to the next step; otherwise start a new guide."
        }
    }

    var defaultBinding: HotkeyBinding {
        switch self {
        case .study:
            HotkeyBinding(keyCode: 49 /* Space */, flags: NSEvent.ModifierFlags([.command, .shift]).rawValue)
        case .toggleHUD:
            HotkeyBinding(keyCode: 41, flags: NSEvent.ModifierFlags([.command, .shift]).rawValue)
        case .captureContext:
            HotkeyBinding(keyCode: 8 /* C */, flags: NSEvent.ModifierFlags([.command, .shift]).rawValue)
        case .ask:
            HotkeyBinding(keyCode: 0 /* A */, flags: NSEvent.ModifierFlags([.command, .shift]).rawValue)
        case .live:
            HotkeyBinding(keyCode: 37 /* L */, flags: NSEvent.ModifierFlags([.command, .shift]).rawValue)
        case .liveGuide:
            HotkeyBinding(keyCode: 5 /* G */, flags: NSEvent.ModifierFlags([.command, .shift]).rawValue)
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
    let captureQuality: CaptureQuality
    let maxImageDimension: Double
    let captureRegion: CaptureRegion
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

    @Published var captureQuality: CaptureQuality {
        didSet { defaults.set(captureQuality.rawValue, forKey: Keys.captureQuality) }
    }

    @Published var captureRegion: CaptureRegion {
        didSet { persistRegion() }
    }

    /// Pixel longest-edge derived from `captureQuality`. Existing call sites use
    /// `maxImageDimension` so we keep this read-only convenience.
    var maxImageDimension: Double { captureQuality.maxImageDimension }

    /// WhisperKit model id (see HuggingFace whisperkit-coreml)
    @Published var whisperModel: String {
        didSet { defaults.set(whisperModel, forKey: Keys.whisperModel) }
    }

    @Published var widgetOverlayStyle: WidgetOverlayStyle {
        didSet { defaults.set(widgetOverlayStyle.rawValue, forKey: Keys.widgetOverlayStyle) }
    }

    /// Identifier of the AVSpeechSynthesisVoice used in Voice Live. `nil`
    /// means "auto" — `VoiceLiveSession.preferredVoice()` picks the best
    /// female voice available on the system. Stored as the voice's
    /// `identifier` (e.g. `com.apple.voice.premium.en-US.Ava`) so it
    /// survives macOS upgrades that re-translate display names.
    @Published var liveVoiceIdentifier: String? {
        didSet {
            if let liveVoiceIdentifier {
                defaults.set(liveVoiceIdentifier, forKey: Keys.liveVoiceIdentifier)
            } else {
                defaults.removeObject(forKey: Keys.liveVoiceIdentifier)
            }
        }
    }

    /// Speaking rate used by Voice Live (AVSpeechUtterance scale: ~0.0…1.0,
    /// where 0.5 sounds natural). Stored as a Float so it lines up with
    /// AVSpeechUtterance.rate without conversion.
    @Published var liveSpeechRate: Float {
        didSet { defaults.set(Double(liveSpeechRate), forKey: Keys.liveSpeechRate) }
    }

    /// When enabled, Live Guide speaks each step instruction aloud via TTS.
    @Published var liveGuideVoiceEnabled: Bool {
        didSet { defaults.set(liveGuideVoiceEnabled, forKey: Keys.liveGuideVoiceEnabled) }
    }

    /// Sarvam / Indian-locale language for STT bias and for “answer in this language” prompts (`hi-IN`, `en-IN`, …).
    @Published var sarvamLanguage: String {
        didSet { defaults.set(sarvamLanguage, forKey: Keys.sarvamLanguage) }
    }

    /// Bulbul v3 speaker id (used when Sarvam TTS is wired; stored for parity with Windows).
    @Published var sarvamTTSSpeaker: String {
        didSet { defaults.set(sarvamTTSSpeaker, forKey: Keys.sarvamTTSSpeaker) }
    }

    @Published var hotkeyBindings: [HotkeyAction: HotkeyBinding] {
        didSet { persistHotkeys() }
    }

    /// Backwards-compatible accessors for the toggle-HUD hotkey (some legacy code paths still read these).
    var primaryHotkeyKeyCode: UInt16 {
        get { hotkeyBindings[.toggleHUD]?.keyCode ?? HotkeyAction.toggleHUD.defaultBinding.keyCode }
        set {
            var b = hotkeyBindings[.toggleHUD] ?? HotkeyAction.toggleHUD.defaultBinding
            b.keyCode = newValue
            hotkeyBindings[.toggleHUD] = b
        }
    }

    var primaryHotkeyFlags: UInt32 {
        get { UInt32(hotkeyBindings[.toggleHUD]?.flags ?? HotkeyAction.toggleHUD.defaultBinding.flags) }
        set {
            var b = hotkeyBindings[.toggleHUD] ?? HotkeyAction.toggleHUD.defaultBinding
            b.flags = UInt(newValue)
            hotkeyBindings[.toggleHUD] = b
        }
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
        if let sarvam = KeychainHelper.get(Keys.sarvamKeychainAccount) {
            apiKeyCache[Keys.sarvamKeychainAccount] = sarvam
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

    /// Key used for Live Guide (Google Generative Language API).
    /// Prefer the Gemini provider slot; if empty, accept an `AIza…` key that
    /// was mistakenly saved under another cloud provider (same Keychain shape).
    func normalizedGeminiAPIKeyForLiveGuide() -> String? {
        warmAPIKeyCache()
        func geminiShaped(_ raw: String?) -> String? {
            guard let raw else { return nil }
            let n = Self.normalizeSingleLineSecret(raw)
            guard !n.isEmpty, n.hasPrefix("AIza"), n.count >= 20 else { return nil }
            return n
        }
        if let k = geminiShaped(apiKey(for: .gemini)) { return k }
        for backend in LLMBackend.allCases where backend != .gemini && backend.requiresAPIKey {
            if let k = geminiShaped(apiKey(for: backend)) { return k }
        }
        return nil
    }

    /// Sarvam `api-subscription-key`, separate from LLM provider keys.
    var sarvamApiKey: String? {
        get {
            let acct = Keys.sarvamKeychainAccount
            if let cached = apiKeyCache[acct] { return cached }
            if apiKeyCacheLoaded { return nil }
            loadAPIKeyCache()
            return apiKeyCache[acct]
        }
        set {
            do {
                try setSarvamApiKey(newValue)
            } catch {
                NSLog("Zap: could not save Sarvam API key — %@", error.localizedDescription)
            }
        }
    }

    func setSarvamApiKey(_ value: String?) throws {
        let acct = Keys.sarvamKeychainAccount
        let existing = apiKeyCache[acct]
        let normalized = (value?.isEmpty ?? true) ? nil : value?.trimmingCharacters(in: .whitespacesAndNewlines)
        if normalized == existing { return }
        if let v = normalized {
            try KeychainHelper.set(v, for: acct)
            apiKeyCache[acct] = v
        } else {
            try KeychainHelper.delete(acct)
            apiKeyCache.removeValue(forKey: acct)
        }
        objectWillChange.send()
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
            captureQuality: captureQuality,
            maxImageDimension: maxImageDimension,
            captureRegion: captureRegion,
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
        static let captureQuality = "zap.captureQuality"
        static let captureRegionMode = "zap.captureRegion.mode"
        static let captureRegionRect = "zap.captureRegion.rect"
        static let whisperModel = "zap.whisperModel"
        static let widgetOverlayStyle = "zap.widgetOverlayStyle"
        static let liveVoiceIdentifier = "zap.live.voiceIdentifier"
        static let liveSpeechRate = "zap.live.speechRate"
        static let sarvamLanguage = "zap.sarvam.language"
        static let sarvamTTSSpeaker = "zap.sarvam.ttsSpeaker"
        static let liveGuideVoiceEnabled = "zap.liveGuide.voiceEnabled"
        static let hotkeyBindings = "zap.hotkeyBindings.v2"
        static let sarvamKeychainAccount = "zap.sarvamApiKey"
        // Legacy keys kept only for one-time migration in init():
        static let legacyMaxImageDimension = "zap.maxImageDimension"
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

    private func persistRegion() {
        defaults.set(captureRegion.modeID, forKey: Keys.captureRegionMode)
        if case let .custom(rect, displayID) = captureRegion {
            let stored: [String: Double] = [
                "x": rect.origin.x, "y": rect.origin.y,
                "w": rect.size.width, "h": rect.size.height,
                "d": Double(displayID),
            ]
            defaults.set(stored, forKey: Keys.captureRegionRect)
        } else {
            defaults.removeObject(forKey: Keys.captureRegionRect)
        }
    }

    private static func loadRegion(from defaults: UserDefaults) -> CaptureRegion {
        let mode = defaults.string(forKey: Keys.captureRegionMode) ?? "fullScreen"
        switch mode {
        case "activeWindow": return .activeWindow
        case "custom":
            if let dict = defaults.dictionary(forKey: Keys.captureRegionRect) as? [String: Double],
               let x = dict["x"], let y = dict["y"], let w = dict["w"], let h = dict["h"], w > 0, h > 0
            {
                let displayID = CGDirectDisplayID(dict["d"] ?? Double(CGMainDisplayID()))
                return .custom(CGRect(x: x, y: y, width: w, height: h), displayID: displayID)
            }
            return .fullScreen
        default: return .fullScreen
        }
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
        // Capture quality (migrate from legacy max-pixel slider if present)
        if let raw = defaults.string(forKey: Keys.captureQuality), let q = CaptureQuality(rawValue: raw) {
            captureQuality = q
        } else if let legacy = defaults.object(forKey: Keys.legacyMaxImageDimension) as? Double {
            captureQuality = legacy >= 2300 ? .ultra : (legacy >= 1700 ? .high : .standard)
        } else {
            captureQuality = .high
        }

        captureRegion = Self.loadRegion(from: defaults)

        whisperModel = defaults.string(forKey: Keys.whisperModel) ?? "large-v3-turbo"

        if let rawStyle = defaults.string(forKey: Keys.widgetOverlayStyle),
           let style = WidgetOverlayStyle(rawValue: rawStyle) {
            widgetOverlayStyle = style
        } else {
            widgetOverlayStyle = .full
        }

        // Voice Live: TTS voice + rate + persisted panel height.
        liveVoiceIdentifier = defaults.string(forKey: Keys.liveVoiceIdentifier)
        if defaults.object(forKey: Keys.liveSpeechRate) != nil {
            liveSpeechRate = Float(defaults.double(forKey: Keys.liveSpeechRate))
        } else {
            liveSpeechRate = 0.50
        }

        liveGuideVoiceEnabled = defaults.bool(forKey: Keys.liveGuideVoiceEnabled)
        if defaults.object(forKey: Keys.liveGuideVoiceEnabled) == nil {
            liveGuideVoiceEnabled = true
        }

        sarvamLanguage = defaults.string(forKey: Keys.sarvamLanguage) ?? "en-IN"
        let savedSpeaker = defaults.string(forKey: Keys.sarvamTTSSpeaker) ?? SarvamLanguageCatalog.defaultTTSSpeaker
        sarvamTTSSpeaker = SarvamLanguageCatalog.ttsSpeakers.contains(where: { $0.id == savedSpeaker })
            ? savedSpeaker
            : SarvamLanguageCatalog.defaultTTSSpeaker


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
                bindings[.toggleHUD] = HotkeyBinding(keyCode: code, flags: flags)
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

    var hotkeyDisplayName: String {
        displayName(for: .toggleHUD)
    }
}
