import AppKit
import AVFoundation
import SwiftUI

// MARK: - SettingsView with sidebar layout

enum SettingsTab: String, CaseIterable, Identifiable {
    case provider
    case capture
    case voice
    case language
    case history
    case hotkeys
    case overlay
    case privacy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .provider: "AI Provider"
        case .capture: "Capture"
        case .voice: "Voice"
        case .language: "Language"
        case .history: "History"
        case .hotkeys: "Hotkeys"
        case .overlay: "Overlay"
        case .privacy: "Privacy"
        }
    }

    var icon: String {
        switch self {
        case .provider: "sparkles"
        case .capture: "camera.metering.matrix"
        case .voice: "waveform.circle"
        case .language: "globe"
        case .history: "clock.arrow.circlepath"
        case .hotkeys: "command"
        case .overlay: "rectangle.on.rectangle"
        case .privacy: "lock.shield"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @State private var selected: SettingsTab = .provider

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZapBackground().ignoresSafeArea()

            HStack(spacing: 0) {
                sidebar
                    .frame(width: 200)
                Divider()
                    .opacity(0.08)
                ScrollView {
                    detail
                        .padding(28)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
        }
        .frame(width: 880, height: 640)
        .preferredColorScheme(.dark)
        .onAppear { applyRequestedTab() }
        .onReceive(NotificationCenter.default.publisher(for: .zapSettingsTabRequested)) { note in
            if let raw = note.userInfo?["tab"] as? String, let tab = SettingsTab(rawValue: raw) {
                selected = tab
                SettingsWindowHandle.shared.requestedTab = nil
            }
        }
    }

    private func applyRequestedTab() {
        if let tab = SettingsWindowHandle.shared.requestedTab {
            selected = tab
            SettingsWindowHandle.shared.requestedTab = nil
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ZapWordmark(size: .medium)
                Text("settings")
                    .font(.system(size: 16, weight: .regular, design: .serif))
                    .italic()
                    .foregroundStyle(ZapTheme.amber)
            }
            .padding(.bottom, 6)

            ForEach(SettingsTab.allCases) { tab in
                sidebarItem(tab)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 22)
    }

    private func sidebarItem(_ tab: SettingsTab) -> some View {
        let isSelected = selected == tab
        return Button {
            selected = tab
        } label: {
            HStack(spacing: 10) {
                Image(systemName: tab.icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(tab.title)
                    .font(.system(size: 13, weight: .medium))
                Spacer()
            }
            .foregroundStyle(isSelected ? ZapTheme.ink : ZapTheme.inkSoft)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(0.07) : .clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? ZapTheme.amber.opacity(0.45) : .clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var detail: some View {
        switch selected {
        case .provider: ProviderSection(settings: settings)
        case .capture: CaptureSection(settings: settings)
        case .voice: VoiceSection(settings: settings)
        case .language: LanguageSection(settings: settings)
        case .history: HistorySection()
        case .hotkeys: HotkeysSection(settings: settings)
        case .overlay: OverlaySection(settings: settings)
        case .privacy: PrivacySection()
        }
    }
}

// MARK: - Sections

private struct SectionHeader: View {
    let eyebrow: String
    let title: String
    let italic: String?
    let blurb: String?

    init(_ eyebrow: String, title: String, italic: String? = nil, blurb: String? = nil) {
        self.eyebrow = eyebrow
        self.title = title
        self.italic = italic
        self.blurb = blurb
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(eyebrow.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(2)
                .foregroundStyle(ZapTheme.inkFaint)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(ZapTheme.ink)
                if let italic {
                    Text(italic)
                        .font(.system(size: 22, weight: .regular, design: .serif))
                        .italic()
                        .foregroundStyle(ZapTheme.amber)
                }
            }
            if let blurb {
                Text(blurb)
                    .font(.system(size: 12.5))
                    .foregroundStyle(ZapTheme.inkSoft)
            }
        }
        .padding(.bottom, 18)
    }
}

private struct GroupCard<Content: View>: View {
    let content: () -> Content
    init(@ViewBuilder content: @escaping () -> Content) { self.content = content }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) { content() }
            .padding(18)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(ZapTheme.surfaceStroke, lineWidth: 1)
            )
    }
}

private struct PrimaryButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color(red: 0.1, green: 0.05, blue: 0.06))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(ZapTheme.marsGradient)
                )
                .shadow(color: ZapTheme.mars.opacity(0.45), radius: 12, x: 0, y: 4)
        }
        .buttonStyle(.plain)
    }
}

private struct GhostButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(ZapTheme.ink)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Provider section

private struct ProviderSection: View {
    @ObservedObject var settings: AppSettings

    private let columns = [GridItem(.adaptive(minimum: 170, maximum: 200), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SectionHeader(
                "AI Provider",
                title: "Pick your",
                italic: "model.",
                blurb: "Cloud or local — your call. Cloud uses your own API key. Local runs on your machine, your screen never leaves."
            )

            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                ForEach(LLMBackend.allCases) { backend in
                    ProviderCard(
                        backend: backend,
                        isSelected: settings.llmBackend == backend,
                        hasKey: settings.apiKey(for: backend) != nil
                    ) {
                        switchProvider(to: backend)
                    }
                }
            }

            // Provider-specific configuration. Cloud providers all share the
            // same shape (model + API key); local providers (Ollama, Custom)
            // need different fields entirely.
            switch settings.llmBackend {
            case .openAI, .anthropic, .gemini, .groq:
                APIKeyConfigView(settings: settings)
            case .ollama:
                OllamaConfigView(settings: settings)
            case .customLocal:
                CustomLocalConfigView(settings: settings)
            }
        }
    }

    private func switchProvider(to backend: LLMBackend) {
        settings.llmBackend = backend
        settings.llmModel = settings.model(for: backend)
    }
}

// MARK: - Per-provider config blocks

/// Cloud-provider config: model field + API-key entry. Used by OpenAI,
/// Anthropic, Gemini, and Groq (all of which authenticate via Bearer key).
private struct APIKeyConfigView: View {
    @ObservedObject var settings: AppSettings
    @State private var apiKeyDraft = ""
    @State private var apiKeyStatus: String = ""
    @State private var apiKeyStatusIsError = false
    @State private var revealKey = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ModelField(settings: settings)

            GroupCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("API Key — \(settings.llmBackend.displayName)".uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(2)
                        .foregroundStyle(ZapTheme.inkFaint)

                    HStack(spacing: 6) {
                        Group {
                            if revealKey {
                                TextField(placeholder, text: $apiKeyDraft)
                            } else {
                                SecureField(placeholder, text: $apiKeyDraft)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                        .onSubmit(save)

                        Button {
                            revealKey.toggle()
                        } label: {
                            Image(systemName: revealKey ? "eye.slash.fill" : "eye.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(ZapTheme.inkSoft)
                                .frame(width: 30, height: 28)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.white.opacity(0.05))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(revealKey ? "Hide API key" : "Show API key")
                    }

                    HStack(spacing: 8) {
                        PrimaryButton(title: "Save", action: save)
                        GhostButton(title: "Clear", action: clear)
                        Spacer()
                        Text(apiKeyStatus)
                            .font(.caption)
                            .foregroundStyle(statusColor)
                    }
                }
            }
        }
        .onAppear { reload() }
        .onChange(of: settings.llmBackend) { _, _ in reload() }
    }

    private var placeholder: String {
        switch settings.llmBackend {
        case .anthropic: "sk-ant-…"
        case .gemini: "AIza…"
        case .groq: "gsk_…"
        default: "sk-…"
        }
    }

    private var statusColor: Color {
        if apiKeyStatusIsError { return ZapTheme.mars }
        return settings.apiKey == nil ? ZapTheme.inkFaint : ZapTheme.aurora
    }

    private func reload() {
        apiKeyDraft = settings.apiKey ?? ""
        apiKeyStatusIsError = false
        apiKeyStatus = settings.apiKey == nil
            ? "No API key saved for \(settings.llmBackend.displayName)"
            : "API key saved in \(KeychainHelper.storeName) for \(settings.llmBackend.displayName)"
    }

    private func save() {
        let trimmed = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try settings.setAPIKey(trimmed.isEmpty ? nil : trimmed)
            apiKeyStatusIsError = false
            apiKeyStatus = trimmed.isEmpty
                ? "No API key saved for \(settings.llmBackend.displayName)"
                : "Saved in \(KeychainHelper.storeName) for \(settings.llmBackend.displayName)"
        } catch let error as NSError {
            apiKeyStatusIsError = true
            apiKeyStatus = ApiKeyErrorMessage.friendly(for: error)
        } catch {
            apiKeyStatusIsError = true
            apiKeyStatus = "Could not save: \(error.localizedDescription)"
        }
    }

    private func clear() {
        apiKeyDraft = ""
        do {
            try settings.setAPIKey(nil)
            apiKeyStatusIsError = false
            apiKeyStatus = "API key cleared"
        } catch let error as NSError {
            apiKeyStatusIsError = true
            apiKeyStatus = ApiKeyErrorMessage.friendly(for: error)
        }
    }
}

/// Local model config — Base URL and an editable model field, shared by
/// the OpenAI-compatible providers (OpenAI / Anthropic / Gemini / Groq do
/// not show this; they use APIKeyConfigView's `ModelField`).
private struct ModelField: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        GroupCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Model".uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(2)
                        .foregroundStyle(ZapTheme.inkFaint)
                    Spacer()
                    if settings.llmModel != settings.llmBackend.defaultModel {
                        Button {
                            settings.llmModel = settings.llmBackend.defaultModel
                        } label: {
                            Text("Reset to default")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(ZapTheme.amber)
                        }
                        .buttonStyle(.plain)
                    }
                }
                TextField(settings.llmBackend.defaultModel, text: $settings.llmModel)
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 320)
                Text("Default for \(settings.llmBackend.displayName) is `\(settings.llmBackend.defaultModel)`.")
                    .font(.system(size: 11))
                    .foregroundStyle(ZapTheme.inkFaint)
            }
        }
    }
}

private enum ApiKeyErrorMessage {
    /// Translates raw OSStatus codes from Keychain into something a user can act on.
    static func friendly(for error: NSError) -> String {
        switch error.code {
        case -25293: // errSecAuthFailed
            return "macOS denied access. Click 'Always Allow' on the Keychain prompt and try again."
        case -25299: // errSecDuplicateItem
            return "An older Keychain entry is in the way. Click 'Clear' and Save again."
        case -25308: // errSecInteractionNotAllowed
            return "Keychain is locked. Unlock it (System Settings → Login Keychain) and retry."
        case -34018: // errSecMissingEntitlement
            return "Build is missing keychain access entitlement. Contact dev."
        case -25300: // errSecItemNotFound
            return "No matching Keychain item; try Save again."
        default:
            return "Could not save: \(error.localizedDescription) (status \(error.code))."
        }
    }
}

private struct ProviderCard: View {
    let backend: LLMBackend
    let isSelected: Bool
    let hasKey: Bool
    let onTap: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(accent)
                    Spacer()
                    if hasKey {
                        Image(systemName: "key.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(ZapTheme.aurora)
                    }
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(ZapTheme.amber)
                            .font(.system(size: 14))
                    }
                }
                Text(backend.displayName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ZapTheme.ink)
                Text(backend.tagline)
                    .font(.system(size: 11))
                    .foregroundStyle(ZapTheme.inkSoft)
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(width: 180, height: 110, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(isHovering ? 0.07 : 0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isSelected ? accent : Color.white.opacity(0.12), lineWidth: isSelected ? 1.5 : 1)
            )
            .shadow(color: isSelected ? accent.opacity(0.25) : .clear, radius: 12, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }

    private var icon: String {
        switch backend {
        case .openAI: "circle.dashed"
        case .anthropic: "asterisk"
        case .gemini: "diamond"
        case .groq: "bolt.horizontal.fill"
        case .ollama: "desktopcomputer"
        case .customLocal: "slider.horizontal.3"
        }
    }

    private var accent: Color {
        switch backend {
        case .openAI: ZapTheme.aurora
        case .anthropic: ZapTheme.amber
        case .gemini: ZapTheme.plasma
        case .groq: ZapTheme.mars
        case .ollama: ZapTheme.aurora
        case .customLocal: ZapTheme.inkSoft
        }
    }
}

// MARK: - Ollama config

/// Local Ollama configuration: base URL, connection probe, installed
/// models picker, and a recommended-model pull CTA.
///
/// The chat traffic itself is handled by `OllamaProvider`; this view only
/// touches the native `/api/...` endpoints via `OllamaService`.
private struct OllamaConfigView: View {
    @ObservedObject var settings: AppSettings
    @State private var probeStatus: ProbeStatus = .idle
    @State private var installedModels: [OllamaService.InstalledModel] = []
    @State private var pullStatus: String = ""
    @State private var pullFraction: Double? = nil
    @State private var isPulling = false

    private static let recommendedModel = "qwen3-vl:8b"
    private static let recommendedSizeLabel = "~6.1 GB"

    enum ProbeStatus: Equatable {
        case idle
        case probing
        case ok(version: String)
        case unreachable(message: String)

        var summary: String {
            switch self {
            case .idle: "Click Test connection to verify Ollama is running."
            case .probing: "Connecting to Ollama…"
            case .ok(let v): "Ollama \(v) — connected."
            case .unreachable(let m): m
            }
        }

        var color: Color {
            switch self {
            case .idle, .probing: ZapTheme.inkFaint
            case .ok: ZapTheme.aurora
            case .unreachable: ZapTheme.mars
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            urlCard
            modelCard
            recommendedCard
        }
        .onAppear { probe() }
        .onChange(of: settings.llmBackend) { _, _ in probe() }
    }

    // MARK: URL + connection probe

    private var urlCard: some View {
        GroupCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Ollama URL".uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(2)
                        .foregroundStyle(ZapTheme.inkFaint)
                    Spacer()
                    if settings.ollamaBaseURL != AppSettings.LocalDefaults.ollamaBaseURL {
                        Button {
                            settings.ollamaBaseURL = AppSettings.LocalDefaults.ollamaBaseURL
                            probe()
                        } label: {
                            Text("Reset to default")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(ZapTheme.amber)
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack(spacing: 8) {
                    TextField(AppSettings.LocalDefaults.ollamaBaseURL, text: $settings.ollamaBaseURL)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                        .onSubmit { probe() }
                    PrimaryButton(title: "Test connection", action: probe)
                    if isOllamaAppInstalled {
                        GhostButton(title: "Open Ollama", action: openOllamaApp)
                    }
                }
                HStack(spacing: 6) {
                    Circle()
                        .fill(probeStatus.color)
                        .frame(width: 7, height: 7)
                    Text(probeStatus.summary)
                        .font(.caption)
                        .foregroundStyle(probeStatus.color)
                }
                if case .unreachable = probeStatus, !isOllamaAppInstalled {
                    Link("Install Ollama →",
                         destination: URL(string: "https://ollama.com/download")!)
                        .font(.caption)
                        .foregroundStyle(ZapTheme.amber)
                }
            }
        }
    }

    // MARK: Open Ollama.app

    /// True if Ollama's macOS desktop app is installed at the conventional
    /// path. Drives whether we surface "Open Ollama" or "Install Ollama".
    private var isOllamaAppInstalled: Bool {
        FileManager.default.fileExists(atPath: "/Applications/Ollama.app")
    }

    /// Launches (or activates) Ollama.app — which on macOS also starts the
    /// daemon if it isn't already running. Auto-re-probes after a short
    /// delay so the connection status flips to green without a second click.
    private func openOllamaApp() {
        let appURL = URL(fileURLWithPath: "/Applications/Ollama.app")
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: cfg) { _, _ in }
        // Wait briefly for the daemon to come up, then re-probe so the user
        // sees connection status update without having to click again.
        Task {
            try? await Task.sleep(for: .seconds(2))
            await MainActor.run { probe() }
        }
    }

    // MARK: Installed models picker

    private var modelCard: some View {
        GroupCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Model".uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(2)
                        .foregroundStyle(ZapTheme.inkFaint)
                    Spacer()
                    Button(action: refreshTags) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(ZapTheme.inkSoft)
                    }
                    .buttonStyle(.plain)
                    .help("Refresh installed models")
                }
                if installedModels.isEmpty {
                    Text("No models installed yet — pull one below or run `ollama pull qwen3-vl:8b` in Terminal.")
                        .font(.system(size: 11))
                        .foregroundStyle(ZapTheme.inkFaint)
                    TextField(settings.llmBackend.defaultModel, text: $settings.llmModel)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                } else {
                    Picker("", selection: $settings.llmModel) {
                        ForEach(installedModels) { model in
                            Text("\(model.name)  ·  \(model.humanSize)")
                                .tag(model.name)
                        }
                        if !installedModels.contains(where: { $0.name == settings.llmModel }) {
                            Text("\(settings.llmModel)  ·  not installed").tag(settings.llmModel)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(maxWidth: 320)
                }
                Text("Recommended: `qwen3-vl:8b` — strongest open vision-language model under 10B.")
                    .font(.system(size: 11))
                    .foregroundStyle(ZapTheme.inkFaint)
            }
        }
    }

    // MARK: Recommended model pull

    private var recommendedCard: some View {
        GroupCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("Recommended model".uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(2)
                    .foregroundStyle(ZapTheme.inkFaint)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Qwen3-VL 8B")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ZapTheme.ink)
                        Text("`\(Self.recommendedModel)` · \(Self.recommendedSizeLabel) · Apache-2.0")
                            .font(.system(size: 11))
                            .foregroundStyle(ZapTheme.inkSoft)
                    }
                    Spacer()
                    if isRecommendedInstalled {
                        Label("Installed", systemImage: "checkmark.seal.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ZapTheme.aurora)
                    } else if isPulling {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        PrimaryButton(title: "Pull", action: pullRecommended)
                    }
                }

                if isPulling {
                    if let f = pullFraction {
                        ProgressView(value: f)
                            .progressViewStyle(.linear)
                            .tint(ZapTheme.mars)
                    } else {
                        ProgressView()
                            .progressViewStyle(.linear)
                            .tint(ZapTheme.mars)
                    }
                    Text(pullStatus.isEmpty ? "Starting…" : pullStatus)
                        .font(.caption)
                        .foregroundStyle(ZapTheme.inkSoft)
                }
            }
        }
    }

    // MARK: Networking

    private func service() -> OllamaService? {
        OllamaService(baseString: settings.ollamaBaseURL)
    }

    private func probe() {
        guard let svc = service() else {
            probeStatus = .unreachable(message: "Invalid URL.")
            return
        }
        probeStatus = .probing
        Task {
            do {
                let v = try await svc.version()
                await MainActor.run {
                    probeStatus = .ok(version: v.isEmpty ? "running" : v)
                }
                await refreshTagsAsync()
            } catch {
                await MainActor.run {
                    probeStatus = .unreachable(
                        message: (error as NSError).localizedDescription
                    )
                    installedModels = []
                }
            }
        }
    }

    private func refreshTags() {
        Task { await refreshTagsAsync() }
    }

    private func refreshTagsAsync() async {
        guard let svc = service() else { return }
        do {
            let tags = try await svc.tags()
            await MainActor.run { installedModels = tags }
        } catch {
            await MainActor.run { installedModels = [] }
        }
    }

    private var isRecommendedInstalled: Bool {
        installedModels.contains { $0.name == Self.recommendedModel }
    }

    private func pullRecommended() {
        guard let svc = service(), !isPulling else { return }
        isPulling = true
        pullStatus = "Starting…"
        pullFraction = nil
        Task {
            do {
                for try await ev in svc.pull(model: Self.recommendedModel) {
                    await MainActor.run {
                        pullStatus = ev.status
                        pullFraction = ev.fraction
                    }
                }
                await MainActor.run {
                    isPulling = false
                    pullStatus = "Pulled \(Self.recommendedModel)"
                    pullFraction = 1.0
                    settings.llmModel = Self.recommendedModel
                }
                await refreshTagsAsync()
            } catch {
                await MainActor.run {
                    isPulling = false
                    pullStatus = (error as NSError).localizedDescription
                }
            }
        }
    }
}

// MARK: - Custom Local config

/// Generic OpenAI-compatible endpoint (LM Studio, llama.cpp server, vLLM,
/// LiteLLM, etc.). The user supplies the full base URL (including /v1 if
/// the server expects it) and an optional bearer token.
private struct CustomLocalConfigView: View {
    @ObservedObject var settings: AppSettings
    @State private var tokenDraft = ""
    @State private var revealToken = false
    @State private var tokenStatus = ""
    @State private var tokenStatusIsError = false
    @State private var probeStatus: CustomLocalProbeStatus = .idle

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Base URL".uppercased())
                            .font(.system(size: 10, weight: .semibold))
                            .tracking(2)
                            .foregroundStyle(ZapTheme.inkFaint)
                        Spacer()
                        if settings.customLocalBaseURL != AppSettings.LocalDefaults.customLocalBaseURL {
                            Button {
                                settings.customLocalBaseURL = AppSettings.LocalDefaults.customLocalBaseURL
                                probe()
                            } label: {
                                Text("Reset to default")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(ZapTheme.amber)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    HStack(spacing: 8) {
                        TextField(AppSettings.LocalDefaults.customLocalBaseURL, text: $settings.customLocalBaseURL)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 360)
                            .onSubmit { probe() }
                        PrimaryButton(title: "Test connection", action: probe)
                    }
                    HStack(spacing: 6) {
                        Circle()
                            .fill(probeStatus.color)
                            .frame(width: 7, height: 7)
                        Text(probeStatus.summary)
                            .font(.caption)
                            .foregroundStyle(probeStatus.color)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Full URL including `/v1` if your server expects it. Examples: FastVLM `http://127.0.0.1:8080/v1`, LM Studio `http://localhost:1234/v1`, llama.cpp server `http://localhost:8080/v1`, OpenRouter `https://openrouter.ai/api/v1`.")
                        .font(.system(size: 11))
                        .foregroundStyle(ZapTheme.inkFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            ModelField(settings: settings)

            GroupCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Bearer token (optional)".uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(2)
                        .foregroundStyle(ZapTheme.inkFaint)

                    HStack(spacing: 6) {
                        Group {
                            if revealToken {
                                TextField("blank for unauthenticated servers", text: $tokenDraft)
                            } else {
                                SecureField("blank for unauthenticated servers", text: $tokenDraft)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                        .onSubmit(saveToken)

                        Button {
                            revealToken.toggle()
                        } label: {
                            Image(systemName: revealToken ? "eye.slash.fill" : "eye.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(ZapTheme.inkSoft)
                                .frame(width: 30, height: 28)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(Color.white.opacity(0.05))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        PrimaryButton(title: "Save", action: saveToken)
                        GhostButton(title: "Clear", action: clearToken)
                        Spacer()
                        Text(tokenStatus)
                            .font(.caption)
                            .foregroundStyle(tokenStatusColor)
                    }
                }
            }
        }
        .onAppear {
            reload()
            probe()
        }
        .onChange(of: settings.llmBackend) { _, _ in
            reload()
            probe()
        }
        .onChange(of: settings.customLocalBaseURL) { _, _ in
            // Don't probe on every keystroke — wait for the user to commit
            // (Submit, lose focus, or click Test). Just clear the stale
            // status so a green "OK" doesn't sit there for a URL the user
            // already changed.
            probeStatus = .idle
        }
    }

    private var tokenStatusColor: Color {
        if tokenStatusIsError { return ZapTheme.mars }
        return tokenDraft.isEmpty ? ZapTheme.inkFaint : ZapTheme.aurora
    }

    private func reload() {
        tokenDraft = settings.apiKey ?? ""
        tokenStatusIsError = false
        tokenStatus = tokenDraft.isEmpty
            ? "No bearer token saved (server must be unauthenticated)"
            : "Bearer token saved in \(KeychainHelper.storeName)"
    }

    private func saveToken() {
        let trimmed = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try settings.setAPIKey(trimmed.isEmpty ? nil : trimmed)
            tokenStatusIsError = false
            tokenStatus = trimmed.isEmpty
                ? "No bearer token saved (server must be unauthenticated)"
                : "Saved in \(KeychainHelper.storeName)"
        } catch let error as NSError {
            tokenStatusIsError = true
            tokenStatus = ApiKeyErrorMessage.friendly(for: error)
        } catch {
            tokenStatusIsError = true
            tokenStatus = "Could not save: \(error.localizedDescription)"
        }
    }

    private func clearToken() {
        tokenDraft = ""
        do {
            try settings.setAPIKey(nil)
            tokenStatusIsError = false
            tokenStatus = "Bearer token cleared"
        } catch let error as NSError {
            tokenStatusIsError = true
            tokenStatus = ApiKeyErrorMessage.friendly(for: error)
        }
    }

    /// Probe the configured Custom (Local) endpoint to confirm a server is
    /// actually listening *before* the user triggers a real Capture / Ask.
    ///
    /// Strategy is "try the OpenAI-compatible endpoint first, fall back to
    /// FastVLM/mlx-style health":
    ///   1. GET `<base>/models` — every OpenAI-compatible server (LM Studio,
    ///      llama.cpp, vLLM, OpenRouter, mlx-vlm) implements this.
    ///   2. If that misses, GET `<root>/health` where `<root>` is the base
    ///      URL with a trailing `/v1` stripped (mlx-vlm and llama.cpp's
    ///      bare health probe pattern).
    ///
    /// Either path returning HTTP 2xx ⇒ green status.
    private func probe() {
        let raw = settings.customLocalBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty, let baseURL = URL(string: raw), baseURL.scheme != nil else {
            probeStatus = .unreachable("Invalid URL — set it in Settings.")
            return
        }
        probeStatus = .probing
        Task {
            let result = await Self.probeEndpoint(base: baseURL, bearer: settings.apiKey)
            await MainActor.run { probeStatus = result }
        }
    }

    private static func probeEndpoint(base: URL, bearer: String?) async -> CustomLocalProbeStatus {
        let session = URLSession.shared
        let modelsURL = base.appendingPathComponent("models")

        // 1. /v1/models — OpenAI-compatible discovery endpoint.
        if let result = try? await get(url: modelsURL, bearer: bearer, in: session, timeout: 4) {
            if (200 ..< 300).contains(result.status) {
                let count = parseModelCount(from: result.data)
                if let count, count > 0 {
                    return .ok("Server reachable · \(count) model\(count == 1 ? "" : "s") listed.")
                }
                return .ok("Server reachable.")
            }
            // Auth-style failures still mean "the server is alive" — call it out
            // explicitly so the user fixes the bearer token rather than hunting
            // for a connectivity problem.
            if result.status == 401 || result.status == 403 {
                return .unreachable("Server is up but rejected this bearer token (HTTP \(result.status)). Save a valid token below.")
            }
        }

        // 2. /health on the parent path (FastVLM / mlx-vlm / llama.cpp pattern).
        var rootURL = base
        if rootURL.lastPathComponent == "v1" {
            rootURL.deleteLastPathComponent()
        }
        let healthURL = rootURL.appendingPathComponent("health")
        do {
            let result = try await get(url: healthURL, bearer: nil, in: session, timeout: 4)
            if (200 ..< 300).contains(result.status) {
                return .ok("Server health check OK.")
            }
            return .unreachable("HTTP \(result.status) at \(healthURL.absoluteString) — server is up but didn't respond OK to /v1/models or /health.")
        } catch {
            return friendly(error: error, base: base)
        }
    }

    private static func get(
        url: URL,
        bearer: String?,
        in session: URLSession,
        timeout: TimeInterval
    ) async throws -> (status: Int, data: Data) {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = "GET"
        if let bearer, !bearer.isEmpty {
            req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        return (http.statusCode, data)
    }

    /// Best-effort count of models from an OpenAI-compatible `/models`
    /// payload. Tolerates the two common shapes — `{"data":[...]}` and a
    /// bare `[...]` — without insisting on a specific schema, since local
    /// runtimes drift.
    private static func parseModelCount(from data: Data) -> Int? {
        if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           let list = obj["data"] as? [Any]
        {
            return list.count
        }
        if let list = (try? JSONSerialization.jsonObject(with: data)) as? [Any] {
            return list.count
        }
        return nil
    }

    private static func friendly(error: Error, base: URL) -> CustomLocalProbeStatus {
        let nsErr = error as NSError
        let host = base.host ?? "host"
        let port = base.port.map { ":\($0)" } ?? ""
        switch nsErr.code {
        case NSURLErrorCannotConnectToHost,
             NSURLErrorCannotFindHost,
             NSURLErrorNotConnectedToInternet:
            return .unreachable("Couldn't connect to \(host)\(port). Is the server running? For FastVLM: ./mac/scripts/start-fastvlm.sh status")
        case NSURLErrorTimedOut:
            return .unreachable("Connection timed out talking to \(host)\(port). The server may be loading weights — try again in a moment.")
        case NSURLErrorBadURL, NSURLErrorUnsupportedURL:
            return .unreachable("Invalid URL.")
        default:
            return .unreachable(nsErr.localizedDescription)
        }
    }
}

/// Shared status enum for the Custom Local endpoint probe. Mirrors
/// `OllamaConfigView.ProbeStatus` so the visual treatment stays consistent
/// across the two local-provider panes.
private enum CustomLocalProbeStatus: Equatable {
    case idle
    case probing
    case ok(String)
    case unreachable(String)

    var summary: String {
        switch self {
        case .idle: "Click Test connection to verify the server is reachable."
        case .probing: "Probing endpoint…"
        case .ok(let detail): detail
        case .unreachable(let detail): detail
        }
    }

    var color: Color {
        switch self {
        case .idle, .probing: ZapTheme.inkFaint
        case .ok: ZapTheme.aurora
        case .unreachable: ZapTheme.mars
        }
    }
}

// MARK: - Capture section

private struct CaptureSection: View {
    @ObservedObject var settings: AppSettings
    @State private var isPickingRegion = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SectionHeader(
                "Capture",
                title: "What part",
                italic: "of your screen.",
                blurb: "Pick what Zap captures and how much detail to send. Higher detail costs more tokens and runs slower."
            )

            // --- What part of the screen ---
            VStack(alignment: .leading, spacing: 10) {
                Text("Region".uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(2)
                    .foregroundStyle(ZapTheme.inkFaint)

                HStack(spacing: 12) {
                    RegionCard(
                        title: "Full screen",
                        subtitle: "Send the whole primary display.",
                        icon: "rectangle",
                        accent: ZapTheme.aurora,
                        isSelected: settings.captureRegion == .fullScreen,
                        onTap: { settings.captureRegion = .fullScreen }
                    )
                    RegionCard(
                        title: "Active window",
                        subtitle: "Only the focused window.",
                        icon: "macwindow",
                        accent: ZapTheme.amber,
                        isSelected: settings.captureRegion == .activeWindow,
                        onTap: { settings.captureRegion = .activeWindow }
                    )
                    RegionCard(
                        title: "Custom region",
                        subtitle: customRegionSubtitle,
                        icon: "selection.pin.in.out",
                        accent: ZapTheme.mars,
                        isSelected: { if case .custom = settings.captureRegion { return true } else { return false } }(),
                        onTap: pickCustomRegion
                    )
                }

                if case let .custom(rect, displayID) = settings.captureRegion {
                    HStack(spacing: 10) {
                        Text(String(format: "Saved: %.0f × %.0f on display %u", rect.width, rect.height, displayID))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(ZapTheme.inkSoft)
                        Spacer()
                        GhostButton(title: "Re-select", action: pickCustomRegion)
                    }
                }
            }

            // --- How much detail ---
            VStack(alignment: .leading, spacing: 10) {
                Text("Quality".uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(2)
                    .foregroundStyle(ZapTheme.inkFaint)

                HStack(spacing: 12) {
                    ForEach(CaptureQuality.allCases) { quality in
                        CaptureCard(
                            quality: quality,
                            isSelected: settings.captureQuality == quality,
                            onTap: { settings.captureQuality = quality }
                        )
                    }
                }
            }

            GroupCard {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Effective output")
                        .font(.system(size: 11))
                        .foregroundStyle(ZapTheme.inkFaint)
                    Text("\(Int(settings.captureQuality.maxImageDimension)) px longest edge")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ZapTheme.ink)
                    Text("Aspect ratio is preserved against the captured region.")
                        .font(.system(size: 11))
                        .foregroundStyle(ZapTheme.inkFaint)
                }
            }
        }
        .disabled(isPickingRegion)
    }

    private var customRegionSubtitle: String {
        if case let .custom(rect, _) = settings.captureRegion {
            return String(format: "%.0f × %.0f", rect.width, rect.height)
        }
        return "Drag a rectangle on screen."
    }

    private func pickCustomRegion() {
        Task { @MainActor in
            isPickingRegion = true
            let host = SettingsWindowHandle.shared.window
            host?.orderOut(nil)
            let result = await RegionPicker.present()
            isPickingRegion = false
            if let result, result.rect.width > 16, result.rect.height > 16 {
                settings.captureRegion = .custom(result.rect, displayID: result.displayID)
            }
            host?.makeKeyAndOrderFront(nil)
        }
    }
}

/// A tiny shared box so the Settings view can hide and re-show its own window
/// during a region pick without resorting to fragile title-string matching.
@MainActor
final class SettingsWindowHandle {
    static let shared = SettingsWindowHandle()
    weak var window: NSWindow?
    /// Tab the SettingsView should switch to the next time it appears.
    /// Set by `AppCoordinator.openSettingsWindow(initialTab:)` so deep-link
    /// callers (e.g. the HUD's "History" footer link, the LiveBubble's
    /// "Open Settings" button) can land the user on the right pane.
    var requestedTab: SettingsTab? {
        didSet {
            // Broadcast to whichever SettingsView is currently mounted so
            // a SECOND deep-link invocation while the window is already
            // open still switches tabs (onAppear has already fired by
            // then and won't pick up a freshly-set requestedTab on its own).
            if let tab = requestedTab {
                NotificationCenter.default.post(
                    name: .zapSettingsTabRequested,
                    object: nil,
                    userInfo: ["tab": tab.rawValue]
                )
            }
        }
    }
    private init() {}
}

extension Notification.Name {
    static let zapSettingsTabRequested = Notification.Name("zap.settings.tabRequested")
}

private struct RegionCard: View {
    let title: String
    let subtitle: String
    let icon: String
    let accent: Color
    let isSelected: Bool
    let onTap: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(accent)
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(ZapTheme.amber)
                            .font(.system(size: 14))
                    }
                }
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ZapTheme.ink)
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(ZapTheme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(width: 180, height: 120, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(isHovering ? 0.07 : 0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isSelected ? accent : Color.white.opacity(0.12), lineWidth: isSelected ? 1.5 : 1)
            )
            .shadow(color: isSelected ? accent.opacity(0.20) : .clear, radius: 12, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

private struct CaptureCard: View {
    let quality: CaptureQuality
    let isSelected: Bool
    let onTap: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: glyph)
                        .foregroundStyle(accent)
                        .font(.system(size: 16, weight: .bold))
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(ZapTheme.amber)
                            .font(.system(size: 14))
                    }
                }
                Text(quality.displayName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ZapTheme.ink)
                Text(quality.description)
                    .font(.system(size: 11))
                    .foregroundStyle(ZapTheme.inkSoft)
                Spacer(minLength: 0)
                Text("\(Int(quality.maxImageDimension))px")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(ZapTheme.inkFaint)
            }
            .padding(14)
            .frame(width: 180, height: 140, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(isHovering ? 0.07 : 0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isSelected ? accent : Color.white.opacity(0.12), lineWidth: isSelected ? 1.5 : 1)
            )
            .shadow(color: isSelected ? accent.opacity(0.20) : .clear, radius: 12, x: 0, y: 4)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }

    private var glyph: String {
        switch quality {
        case .standard: "rectangle"
        case .high: "rectangle.fill.on.rectangle.fill"
        case .ultra: "rectangle.stack.fill"
        }
    }

    private var accent: Color {
        switch quality {
        case .standard: ZapTheme.aurora
        case .high: ZapTheme.amber
        case .ultra: ZapTheme.mars
        }
    }
}

// MARK: - Hotkeys section

private struct HotkeysSection: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SectionHeader(
                "Hotkeys",
                title: "Bind",
                italic: "anything.",
                blurb: "Each command has its own global hotkey. Click a row, then press the keys you want — including modifiers."
            )

            GroupCard {
                VStack(spacing: 10) {
                    ForEach(HotkeyAction.allCases) { action in
                        HotkeyRow(action: action, settings: settings)
                        if action != HotkeyAction.allCases.last {
                            Divider().opacity(0.08)
                        }
                    }
                }
            }

            HStack {
                Spacer()
                GhostButton(title: "Reset all to defaults") {
                    settings.resetHotkeyToDefault()
                }
            }
        }
    }
}

private struct HotkeyRow: View {
    let action: HotkeyAction
    @ObservedObject var settings: AppSettings
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(action.displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ZapTheme.ink)
                Text(action.description)
                    .font(.system(size: 11))
                    .foregroundStyle(ZapTheme.inkSoft)
            }
            Spacer()
            recorderField
        }
        .padding(.vertical, 4)
    }

    private var recorderField: some View {
        HStack(spacing: 6) {
            Button(action: toggleRecording) {
                Text(isRecording ? "Press a key combo…" : settings.displayName(for: action))
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(isRecording ? ZapTheme.amber : ZapTheme.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(minWidth: 200, alignment: .center)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.white.opacity(isRecording ? 0.09 : 0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isRecording ? ZapTheme.amber : Color.white.opacity(0.14), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)

            Button {
                settings.resetBinding(for: action)
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11))
                    .foregroundStyle(ZapTheme.inkSoft)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.white.opacity(0.05)))
            }
            .buttonStyle(.plain)
            .help("Reset to default")
        }
        .onDisappear { stopRecording() }
    }

    private func toggleRecording() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        isRecording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            guard event.type == .keyDown else { return event }
            // Ignore plain Esc (cancel)
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }
            let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
            // Require at least one modifier so the global hotkey doesn't conflict with normal typing.
            guard !mods.isEmpty else {
                NSSound.beep()
                return nil
            }
            settings.setBinding(
                HotkeyBinding(keyCode: event.keyCode, flags: mods.rawValue),
                for: action
            )
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        isRecording = false
    }
}

// MARK: - Overlay section

private struct OverlaySection: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SectionHeader(
                "Overlay",
                title: "How Zap",
                italic: "lives",
                blurb: "Pick how the floating widget appears. The compact mode shows three colored buttons — capture, ask, live — each one click."
            )

            HStack(spacing: 12) {
                ForEach(WidgetOverlayStyle.allCases) { style in
                    OverlayCard(style: style, isSelected: settings.widgetOverlayStyle == style) {
                        settings.widgetOverlayStyle = style
                    }
                }
            }
        }
    }
}

private struct OverlayCard: View {
    let style: WidgetOverlayStyle
    let isSelected: Bool
    let onTap: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 14) {
                ZStack {
                    if style == .full {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Color.white.opacity(0.04))
                            .frame(width: 220, height: 96)
                            .overlay(
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        Circle().fill(ZapTheme.mars).frame(width: 8, height: 8)
                                        Text("Zap").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                                    }
                                    HStack(spacing: 4) {
                                        RoundedRectangle(cornerRadius: 6).fill(ZapTheme.amber.opacity(0.7)).frame(height: 22)
                                    }
                                    HStack(spacing: 4) {
                                        RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.10)).frame(height: 12)
                                        RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.10)).frame(height: 12)
                                    }
                                }
                                .padding(10)
                                , alignment: .topLeading
                            )
                    } else {
                        Capsule()
                            .fill(Color.white.opacity(0.04))
                            .frame(width: 140, height: 36)
                            .overlay(
                                HStack(spacing: 8) {
                                    Circle().fill(ZapTheme.mars).frame(width: 14, height: 14)
                                    Circle().fill(ZapTheme.amber).frame(width: 14, height: 14)
                                    Circle().fill(ZapTheme.plasma).frame(width: 14, height: 14)
                                    Circle().fill(Color.white.opacity(0.45)).frame(width: 10, height: 10)
                                }
                            )
                    }
                }
                .frame(width: 220, height: 100, alignment: .center)

                Text(style.displayName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ZapTheme.ink)
                Text(style.description)
                    .font(.system(size: 11))
                    .foregroundStyle(ZapTheme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(width: 250, height: 220, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(isHovering ? 0.07 : 0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(isSelected ? ZapTheme.amber : Color.white.opacity(0.12), lineWidth: isSelected ? 1.5 : 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

// MARK: - Voice section

private struct VoiceSection: View {
    @ObservedObject var settings: AppSettings
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var previewSynth: AVSpeechSynthesizer = AVSpeechSynthesizer()

    /// Apple's voice list mixes premium / enhanced / default tiers for the
    /// same name; we surface the highest-quality variant per name so users
    /// don't see "Samantha", "Samantha (Enhanced)", "Samantha (Premium)" as
    /// three confusing rows. Selection still persists the exact identifier
    /// so the resolver picks the same voice next launch.
    private var groupedVoices: [VoiceRow] {
        let englishOnly = voices.filter { $0.language.hasPrefix("en") }
        var bestByName: [String: AVSpeechSynthesisVoice] = [:]
        for v in englishOnly {
            if let existing = bestByName[v.name] {
                if qualityRank(v.quality) > qualityRank(existing.quality) {
                    bestByName[v.name] = v
                }
            } else {
                bestByName[v.name] = v
            }
        }
        return bestByName.values
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            .map { VoiceRow(voice: $0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SectionHeader(
                "Voice",
                title: "How Zap",
                italic: "sounds.",
                blurb: "Pick the voice and pace Zap uses when it speaks back to you in Live mode. Premium voices download themselves the first time you use them in System Settings → Accessibility → Spoken Content."
            )

            GroupCard {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Voice")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ZapTheme.ink)
                        Spacer()
                        Picker("", selection: voiceBinding) {
                            // "Auto" maps to nil (no identifier saved). The
                            // earlier code added a `Divider().tag(nil)` to
                            // visually separate Auto from real voices, but
                            // SwiftUI's Picker doesn't render Divider AND
                            // having two items share the same nil tag emits
                            // "the selection is not contained in the picker"
                            // every render — so we drop the divider entirely.
                            Text("Auto (best female)").tag(nil as String?)
                            ForEach(groupedVoices) { row in
                                Text(row.label).tag(Optional(row.voice.identifier))
                            }
                        }
                        .labelsHidden()
                        .frame(width: 320)
                    }

                    HStack(spacing: 10) {
                        GhostButton(title: "Test voice") { testCurrentVoice() }
                        GhostButton(title: "Open macOS voice settings") {
                            openSpokenContentPane()
                        }
                        Spacer()
                    }
                }
            }

            GroupCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Speaking pace")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(ZapTheme.ink)
                        Spacer()
                        Text(rateLabel(settings.liveSpeechRate))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(ZapTheme.inkFaint)
                    }
                    Slider(
                        value: Binding(
                            get: { Double(settings.liveSpeechRate) },
                            set: { settings.liveSpeechRate = Float($0) }
                        ),
                        in: 0.35 ... 0.65,
                        step: 0.01
                    )
                    Text("0.50 sounds natural; below 0.45 is slow and over 0.60 starts to sound rushed.")
                        .font(.system(size: 11))
                        .foregroundStyle(ZapTheme.inkFaint)
                }
            }
        }
        .onAppear { voices = AVSpeechSynthesisVoice.speechVoices() }
    }

    private var voiceBinding: Binding<String?> {
        Binding(
            get: { settings.liveVoiceIdentifier },
            set: { settings.liveVoiceIdentifier = $0 }
        )
    }

    private func testCurrentVoice() {
        previewSynth.stopSpeaking(at: .immediate)
        let voice = VoiceLiveSession.resolveVoice(identifier: settings.liveVoiceIdentifier)
        let utterance = AVSpeechUtterance(string: "Hey, I'm Zap. I'll read your screen and answer out loud.")
        utterance.voice = voice
        utterance.rate = max(0.35, min(0.65, settings.liveSpeechRate))
        utterance.pitchMultiplier = 1.0
        previewSynth.speak(utterance)
    }

    private func openSpokenContentPane() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension?Spoken_Content") {
            NSWorkspace.shared.open(url)
        }
    }

    private func qualityRank(_ q: AVSpeechSynthesisVoiceQuality) -> Int {
        switch q {
        case .premium: 3
        case .enhanced: 2
        case .default: 1
        @unknown default: 0
        }
    }

    private func rateLabel(_ rate: Float) -> String {
        String(format: "%.2f×", rate / 0.50)
    }
}

private struct VoiceRow: Identifiable {
    let voice: AVSpeechSynthesisVoice
    var id: String { voice.identifier }
    var label: String {
        let qualityTag: String
        switch voice.quality {
        case .premium: qualityTag = "Premium"
        case .enhanced: qualityTag = "Enhanced"
        case .default: qualityTag = "Default"
        @unknown default: qualityTag = "?"
        }
        let langTag = voice.language
        return "\(voice.name) — \(langTag) (\(qualityTag))"
    }
}

// MARK: - Language / Sarvam

private struct LanguageSection: View {
    @ObservedObject var settings: AppSettings
    @State private var sarvamKeyDraft = ""
    @State private var revealSarvamKey = false
    @State private var sarvamKeyStatus = ""
    @State private var sarvamKeyStatusIsError = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SectionHeader(
                "Sarvam AI",
                title: "Language",
                italic: "& voice.",
                blurb: "Optional Sarvam key enables high-quality Indian-language speech-to-text for Capture (falls back to on-device Whisper if Sarvam fails). Pick a reply language to bias Ask + Capture summaries toward that locale."
            )
            GroupCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Sarvam API key")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ZapTheme.inkSoft)
                    HStack(spacing: 10) {
                        Group {
                            if revealSarvamKey {
                                TextField("api-subscription-key from sarvam.ai", text: $sarvamKeyDraft)
                            } else {
                                SecureField("api-subscription-key from sarvam.ai", text: $sarvamKeyDraft)
                            }
                        }
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(ZapTheme.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.05)))

                        Button {
                            revealSarvamKey.toggle()
                        } label: {
                            Image(systemName: revealSarvamKey ? "eye.slash" : "eye")
                                .foregroundStyle(ZapTheme.inkSoft)
                        }
                        .buttonStyle(.plain)
                    }
                    HStack(spacing: 10) {
                        GhostButton(title: "Save key") { saveSarvamKey() }
                        GhostButton(title: "Clear") { clearSarvamKey() }
                    }
                    if !sarvamKeyStatus.isEmpty {
                        Text(sarvamKeyStatus)
                            .font(.system(size: 11))
                            .foregroundStyle(sarvamKeyStatusIsError ? ZapTheme.mars : ZapTheme.aurora)
                    }
                }
            }
            GroupCard {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Preferred language")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ZapTheme.inkSoft)
                    Picker("", selection: $settings.sarvamLanguage) {
                        ForEach(SarvamLanguageCatalog.languageOptions, id: \.code) { opt in
                            Text(opt.label).tag(opt.code)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)

                    Text("TTS speaker (for future Sarvam playback)")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ZapTheme.inkSoft)
                    Picker("", selection: $settings.sarvamTTSSpeaker) {
                        ForEach(SarvamLanguageCatalog.ttsSpeakers, id: \.id) { sp in
                            Text(sp.label).tag(sp.id)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
            }
        }
        .onAppear {
            sarvamKeyDraft = settings.sarvamApiKey ?? ""
            sarvamKeyStatus = ""
            sarvamKeyStatusIsError = false
        }
    }

    private func saveSarvamKey() {
        let trimmed = sarvamKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try settings.setSarvamApiKey(trimmed.isEmpty ? nil : trimmed)
            sarvamKeyStatusIsError = false
            sarvamKeyStatus = trimmed.isEmpty ? "Cleared Sarvam key" : "Sarvam key saved in \(KeychainHelper.storeName)"
        } catch {
            sarvamKeyStatusIsError = true
            sarvamKeyStatus = ApiKeyErrorMessage.friendly(for: error as NSError)
        }
    }

    private func clearSarvamKey() {
        sarvamKeyDraft = ""
        do {
            try settings.setSarvamApiKey(nil)
            sarvamKeyStatusIsError = false
            sarvamKeyStatus = "Sarvam key cleared"
        } catch {
            sarvamKeyStatusIsError = true
            sarvamKeyStatus = ApiKeyErrorMessage.friendly(for: error as NSError)
        }
    }
}

// MARK: - Privacy section

private struct PrivacySection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SectionHeader(
                "Privacy",
                title: "What Zap",
                italic: "sees.",
                blurb: nil
            )
            GroupCard {
                privacyRow(
                    icon: "key.fill",
                    title: "API key",
                    text: "Stored in \(KeychainHelper.storeName). Never sent to any Zap server (we don't run any)."
                )
                privacyRow(
                    icon: "speaker.wave.2",
                    title: "Voice transcription",
                    text: "Apple Speech runs locally. Your audio doesn't leave the device for transcription."
                )
                privacyRow(
                    icon: "photo",
                    title: "Screen + on-screen text",
                    text: "Sent to the AI provider you've selected to generate summaries and answers — exactly as if you'd pasted the screenshot in yourself. Their privacy policy applies."
                )
                privacyRow(
                    icon: "chart.bar.xaxis",
                    title: "Telemetry",
                    text: "None. Zap has no analytics, no crash reporter, no remote configuration."
                )
            }
        }
    }

    private func privacyRow(icon: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(ZapTheme.amber)
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 22, alignment: .center)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ZapTheme.ink)
                Text(text)
                    .font(.system(size: 12))
                    .foregroundStyle(ZapTheme.inkSoft)
            }
        }
        .padding(.vertical, 6)
    }
}
