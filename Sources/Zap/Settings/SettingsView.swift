import AppKit
import ServiceManagement
import SwiftUI

// MARK: - SettingsView with sidebar layout

enum SettingsTab: String, CaseIterable, Identifiable {
    case provider
    case overlay
    case history
    case hotkeys
    case privacy

    var id: String { rawValue }

    var title: String {
        switch self {
        case .provider: "AI Provider"
        case .overlay: "Overlay"
        case .history: "History"
        case .hotkeys: "Hotkeys"
        case .privacy: "Privacy"
        }
    }

    var icon: String {
        switch self {
        case .provider: "sparkles"
        case .overlay: "scope"
        case .history: "clock.arrow.circlepath"
        case .hotkeys: "command"
        case .privacy: "lock.shield"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    /// Opens straight onto a requested tab, so there is no first frame of AI Provider.
    @State private var selected: SettingsTab = SettingsWindowHandle.shared.requestedTab ?? .provider
    @Namespace private var tabHighlight
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZapBackground().ignoresSafeArea()

            HStack(spacing: 0) {
                sidebar
                    .frame(width: 200)
                Divider()
                    .opacity(0.08)
                ScrollView {
                    // The old page and the new one overlap while they crossfade, so nothing jumps.
                    ZStack(alignment: .topLeading) {
                        detail
                            .id(selected)
                            .transition(pageTransition)
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
            }
            .animation(reduceMotion ? .zapFade : .smooth(duration: 0.24), value: selected)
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
            // Opening onto a tab shows it at once rather than crossfading from AI Provider.
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { selected = tab }
            SettingsWindowHandle.shared.requestedTab = nil
        }
    }

    /// "Version X (build Y)" from a bundle's info dictionary; `swift run` has no version keys.
    static func versionLine(_ info: [String: Any]?) -> String {
        guard let version = info?["CFBundleShortVersionString"] as? String, !version.isEmpty else { return "development build" }
        guard let build = info?["CFBundleVersion"] as? String, !build.isEmpty else { return "Version \(version)" }
        return "Version \(version) (build \(build))"
    }

    /// The new page fades in rising a few points; the old one only fades, and quickly.
    private var pageTransition: AnyTransition {
        .asymmetric(insertion: reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)),
                    removal: .opacity.animation(.easeOut(duration: 0.1)))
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
        }
        .buttonStyle(ZapButtonStyle())
        // One highlight that slides to the chosen tab; with Reduce Motion each tab has its own, so it fades across.
        // Outside the label, because ZapButtonStyle draws the label twice and a matched id must appear once.
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(ZapTheme.amber.opacity(0.45), lineWidth: 1)
                    )
                    .matchedGeometryEffect(id: reduceMotion ? tab.id : "highlight", in: tabHighlight)
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch selected {
        case .provider: ProviderSection(settings: settings)
        case .overlay: OverlaySection()
        case .history: HistorySection()
        case .hotkeys: HotkeysSection(settings: settings)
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
                .foregroundStyle(ZapTheme.inkSoft)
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
        .buttonStyle(ZapButtonStyle())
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
        .buttonStyle(ZapButtonStyle())
    }
}

// MARK: - Provider section

private struct ProviderSection: View {
    @ObservedObject var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            // need different fields entirely. Overlapping, so the swap crossfades in place.
            ZStack(alignment: .topLeading) {
                switch settings.llmBackend {
                case .openAI, .anthropic, .gemini, .groq:
                    APIKeyConfigView(settings: settings)
                        .transition(configTransition)
                case .ollama:
                    OllamaConfigView(settings: settings)
                        .transition(configTransition)
                case .customLocal:
                    CustomLocalConfigView(settings: settings)
                        .transition(configTransition)
                }
            }
        }
        .animation(.zapFade, value: settings.llmBackend)
    }

    private var configTransition: AnyTransition {
        .asymmetric(insertion: reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 6)),
                    removal: .opacity.animation(.easeOut(duration: 0.1)))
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
                        .foregroundStyle(ZapTheme.inkSoft)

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
                        .buttonStyle(ZapButtonStyle())
                        .help(revealKey ? "Hide API key" : "Show API key")
                    }

                    HStack(spacing: 8) {
                        PrimaryButton(title: "Save", action: save)
                        GhostButton(title: "Clear", action: clear)
                        Spacer()
                        Text(apiKeyStatus)
                            .font(.caption)
                            .foregroundStyle(statusColor)
                            .contentTransition(.opacity)
                            .animation(.zapFade, value: apiKeyStatus)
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
        return settings.apiKey == nil ? ZapTheme.inkSoft : ZapTheme.aurora
    }

    private func reload() {
        // Read the saved keys now; otherwise Settings says "No API key saved" until Zap's first request.
        settings.warmAPIKeyCache()
        apiKeyDraft = settings.apiKey ?? ""
        apiKeyStatusIsError = false
        apiKeyStatus = settings.apiKey == nil
            ? "No API key saved for \(settings.llmBackend.displayName)"
            : "API key saved in \(KeychainHelper.storeName) for \(settings.llmBackend.displayName)"
        if let saved = settings.apiKey, settings.llmBackend.keyMismatch(saved), let prefix = settings.llmBackend.keyPrefix {
            apiKeyStatusIsError = true
            apiKeyStatus = "\(settings.llmBackend.displayName) keys start with “\(prefix)”, but the saved one starts with “\(saved.prefix(3))…”. Paste the whole key again."
        }
    }

    private func save() {
        let trimmed = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try settings.setAPIKey(trimmed.isEmpty ? nil : trimmed)
            apiKeyStatusIsError = false
            apiKeyStatus = trimmed.isEmpty
                ? "No API key saved for \(settings.llmBackend.displayName)"
                : "Saved in \(KeychainHelper.storeName) for \(settings.llmBackend.displayName)"
            // Saved anyway, in case a provider changes its format; but a cut-off paste is the usual cause of "key rejected".
            if settings.llmBackend.keyMismatch(trimmed), let prefix = settings.llmBackend.keyPrefix {
                apiKeyStatusIsError = true
                apiKeyStatus = "Saved, but \(settings.llmBackend.displayName) keys start with “\(prefix)” and this one starts with “\(trimmed.prefix(3))…”. Check you copied all of it."
            }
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

/// Editable model id with a reset to the provider's default.
private struct ModelField: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        GroupCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Model".uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(2)
                        .foregroundStyle(ZapTheme.inkSoft)
                    Spacer()
                    if settings.llmModel != settings.llmBackend.defaultModel {
                        Button {
                            settings.llmModel = settings.llmBackend.defaultModel
                        } label: {
                            Text("Reset to default")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(ZapTheme.amber)
                        }
                        .buttonStyle(ZapButtonStyle())
                    }
                }
                .animation(.zapFade, value: settings.llmModel == settings.llmBackend.defaultModel)
                HStack(spacing: 8) {
                    TextField(settings.llmBackend.defaultModel, text: $settings.llmModel)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                    if !settings.llmBackend.suggestedModels.isEmpty {
                        Menu("Current models") {
                            ForEach(settings.llmBackend.suggestedModels, id: \.self) { model in
                                Button(model == settings.llmBackend.defaultModel ? "\(model) (default)" : model) {
                                    settings.llmModel = model
                                }
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }
                }
                Text("Default for \(settings.llmBackend.displayName) is `\(settings.llmBackend.defaultModel)`.")
                    .font(.system(size: 11))
                    .foregroundStyle(ZapTheme.inkSoft)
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
            .animation(.zapHover, value: isHovering)
        }
        .buttonStyle(ZapButtonStyle())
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
/// models picker, and a recommended-model pull CTA, via `OllamaService`.
private struct OllamaConfigView: View {
    @ObservedObject var settings: AppSettings
    @State private var probeStatus: ProbeStatus = .idle
    @State private var installedModels: [OllamaService.InstalledModel] = []
    @State private var pullStatus: String = ""
    @State private var pullFraction: Double? = nil
    @State private var isPulling = false

    private static let recommendedModel = LLMBackend.ollama.defaultModel
    private static let recommendedSizeLabel = "~6.6 GB"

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
            case .idle, .probing: ZapTheme.inkSoft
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
                        .foregroundStyle(ZapTheme.inkSoft)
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
                        .buttonStyle(ZapButtonStyle())
                    }
                }
                .animation(.zapFade, value: settings.ollamaBaseURL == AppSettings.LocalDefaults.ollamaBaseURL)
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
                        .contentTransition(.opacity)
                }
                if case .unreachable = probeStatus, !isOllamaAppInstalled {
                    Link("Install Ollama →",
                         destination: URL(string: "https://ollama.com/download")!)
                        .font(.caption)
                        .foregroundStyle(ZapTheme.amber)
                }
            }
            .animation(.zapFade, value: probeStatus)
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
                        .foregroundStyle(ZapTheme.inkSoft)
                    Spacer()
                    Button(action: refreshTags) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(ZapTheme.inkSoft)
                    }
                    .buttonStyle(ZapButtonStyle())
                    .help("Refresh installed models")
                }
                if installedModels.isEmpty {
                    Text("No models installed yet — pull one below or run `ollama pull qwen3.5:9b` in Terminal.")
                        .font(.system(size: 11))
                        .foregroundStyle(ZapTheme.inkSoft)
                    TextField(settings.llmBackend.defaultModel, text: $settings.llmModel)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 320)
                } else {
                    Picker("", selection: $settings.llmModel) {
                        ForEach(installedModels) { model in
                            Text("\(model.name)  ·  \(model.humanSize)\(model.seesImages == false ? "  ·  text only" : model.seesImages == true ? "  ·  sees images" : "")")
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
                if pickedModelIsTextOnly {
                    Label("`\(settings.llmModel)` can't read images. Zap works from your screen, so pick a vision model.",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ZapTheme.amber)
                }
                Text("Recommended: `qwen3.5:9b` for a 16 GB Mac. With 32 GB or more, `qwen3.8:27b` (~18 GB) points more precisely. Both read images.")
                    .font(.system(size: 11))
                    .foregroundStyle(ZapTheme.inkSoft)
            }
            .animation(.zapFade, value: pickedModelIsTextOnly)
            .animation(.zapFade, value: installedModels.isEmpty)
        }
    }

    private var pickedModelIsTextOnly: Bool {
        installedModels.first(where: { $0.name == settings.llmModel })?.seesImages == false
    }

    // MARK: Recommended model pull

    private var recommendedCard: some View {
        GroupCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("Recommended model".uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(2)
                    .foregroundStyle(ZapTheme.inkSoft)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Qwen 3.5 9B")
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
            .animation(.zapFade, value: isPulling)
            .animation(.zapFade, value: isRecommendedInstalled)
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
                            .foregroundStyle(ZapTheme.inkSoft)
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
                            .buttonStyle(ZapButtonStyle())
                        }
                    }
                    .animation(.zapFade, value: settings.customLocalBaseURL == AppSettings.LocalDefaults.customLocalBaseURL)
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
                            .contentTransition(.opacity)
                    }
                    .animation(.zapFade, value: probeStatus)
                    Text("Full URL including `/v1` if your server expects it. Examples: FastVLM `http://127.0.0.1:8080/v1`, LM Studio `http://localhost:1234/v1`, llama.cpp server `http://localhost:8080/v1`, OpenRouter `https://openrouter.ai/api/v1`.")
                        .font(.system(size: 11))
                        .foregroundStyle(ZapTheme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            ModelField(settings: settings)

            GroupCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Bearer token (optional)".uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(2)
                        .foregroundStyle(ZapTheme.inkSoft)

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
                        .buttonStyle(ZapButtonStyle())
                    }

                    HStack(spacing: 8) {
                        PrimaryButton(title: "Save", action: saveToken)
                        GhostButton(title: "Clear", action: clearToken)
                        Spacer()
                        Text(tokenStatus)
                            .font(.caption)
                            .foregroundStyle(tokenStatusColor)
                            .contentTransition(.opacity)
                            .animation(.zapFade, value: tokenStatus)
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
        return tokenDraft.isEmpty ? ZapTheme.inkSoft : ZapTheme.aurora
    }

    private func reload() {
        settings.warmAPIKeyCache()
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
    /// actually listening.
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
            return .unreachable("Couldn't connect to \(host)\(port). Is the server running?")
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
        case .idle, .probing: ZapTheme.inkSoft
        case .ok: ZapTheme.aurora
        case .unreachable: ZapTheme.mars
        }
    }
}

/// The open Settings window and the tab it should show next.
@MainActor
final class SettingsWindowHandle {
    static let shared = SettingsWindowHandle()
    weak var window: NSWindow?
    /// Tab the SettingsView should switch to the next time it appears.
    /// Set by `SettingsWindow.show(tab:)`.
    var requestedTab: SettingsTab? {
        didSet {
            // Broadcast to whichever SettingsView is currently mounted so
            // a SECOND deep-link invocation while the window is already
            // open still switches tabs (onAppear has already fired by
            // then and won't pick up a freshly-set requestedTab on its own).
            // A new window reads the request when it is created; only an open one needs telling.
            if let tab = requestedTab, window != nil {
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

// MARK: - Hotkeys section

private struct HotkeysSection: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SectionHeader(
                "Hotkeys",
                title: "Bind",
                italic: "anything.",
                blurb: "Each action has its own global hotkey. Click a row, then press the keys you want, including modifiers. Holding the right ⌘ key always speaks to Zap, and Esc stops a guide."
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
    @State private var rejection: String?

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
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
            if let rejection {
                Text(rejection)
                    .font(.system(size: 11))
                    .foregroundStyle(ZapTheme.mars)
            }
        }
        .padding(.vertical, 4)
    }

    private var recorderField: some View {
        HStack(spacing: 6) {
            Button(action: toggleRecording) {
                Text(isRecording ? "Press a key combo…" : settings.displayName(for: action))
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(isRecording ? ZapTheme.amber : ZapTheme.ink)
                    .contentTransition(.opacity)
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
                    .animation(.zapFade, value: isRecording)
            }
            .buttonStyle(ZapButtonStyle())

            Button {
                settings.resetBinding(for: action)
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11))
                    .foregroundStyle(ZapTheme.inkSoft)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.white.opacity(0.05)))
            }
            .buttonStyle(ZapButtonStyle())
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
        HotkeyManager.shared.paused = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            guard event.type == .keyDown else { return event }
            // Ignore plain Esc (cancel)
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }
            let mods = event.modifierFlags.intersection([.command, .shift, .option, .control])
            // Refused combos keep recording so the user can try another.
            if let reason = settings.setBinding(HotkeyBinding(keyCode: event.keyCode, flags: mods.rawValue), for: action) {
                NSSound.beep()
                rejection = reason
                return nil
            }
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        rejection = nil
        isRecording = false
        HotkeyManager.shared.paused = false
    }
}

// MARK: - Overlay section

/// How Zap points and talks while it answers or guides.
private struct OverlaySection: View {
    @AppStorage(OverlayPreferences.speakKey) private var speak = true
    @AppStorage(OverlayPreferences.captionsKey) private var captions = true
    @AppStorage(OverlayPreferences.fadingKey) private var fading = true
    @AppStorage(OverlayPreferences.voiceKey) private var engine = "apple"
    @AppStorage(OverlayPreferences.kokoroVoiceKey) private var kokoroVoice = "af_heart"
    @AppStorage(LanguagePreference.defaultsKey) private var language = LanguagePreference.english
    @ObservedObject private var kokoro = KokoroVoice.shared
    // macOS keeps the login item, so read it here rather than storing a copy that can drift.
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SectionHeader(
                "Overlay",
                title: "How Zap",
                italic: "points.",
                blurb: "Zap rings the control or text you need on your real screen. Choose what comes with the ring."
            )
            GroupCard {
                toggle("Speak answers and steps aloud", "Each step and answer is read out in your language.", $speak)
                Divider().opacity(0.08)
                // Not under the speak switch: it also sets what the mic listens for and Zap's own lines.
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Language").font(.system(size: 13, weight: .semibold)).foregroundStyle(ZapTheme.ink)
                        Text("The language you speak to Zap and hear back. If macOS has no speech model for it, listening stays in English.")
                            .font(.system(size: 12)).foregroundStyle(ZapTheme.inkSoft)
                            .fixedSize(horizontal: false, vertical: true)
                        // Only ~10 of Zap's own phrases are translated so far.
                        if language != .english {
                            Text("Beta: steps from the AI follow your language; some of Zap's own phrases are still in English.")
                                .font(.system(size: 12)).foregroundStyle(ZapTheme.inkSoft)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    Picker("Language", selection: $language) {
                        Text("English").tag(LanguagePreference.english)
                        Text("हिन्दी · Hindi (beta)").tag(LanguagePreference.hindi)
                        Text("ਪੰਜਾਬੀ · Punjabi (beta)").tag(LanguagePreference.punjabi)
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.vertical, 4)
                Divider().opacity(0.08)
                voice
                Divider().opacity(0.08)
                toggle("Show the step beside the ring", "A short label sits under the highlighted control.", $captions)
                Divider().opacity(0.08)
                toggle("Help less as I learn", "Full steps the first times, then a short cue, then you try first and Zap points only if you wait.", $fading)
            }
            GroupCard {
                toggle("Open Zap at login", "Start Zap in the notch when you log in to this Mac.",
                       Binding(get: { openAtLogin }, set: setOpenAtLogin))
                if let loginError {
                    Text(loginError)
                        .font(.system(size: 11))
                        .foregroundStyle(ZapTheme.mars)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func setOpenAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Could not change this: \(error.localizedDescription)"
        }
        let status = SMAppService.mainApp.status
        openAtLogin = status == .enabled
        // Switched off earlier in System Settings: only the user can allow it again there.
        if on, status == .requiresApproval { loginError = "Allow Zap in System Settings → General → Login Items." }
    }

    /// The Apple voice, or Kokoro: more natural, English only, downloaded once and run on this Mac.
    private var voice: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Voice").font(.system(size: 13, weight: .semibold)).foregroundStyle(ZapTheme.ink)
                    Text("Kokoro sounds more natural. It downloads once (about 95 MB), runs on this Mac and reads English; other languages keep the Apple voice.")
                        .font(.system(size: 12)).foregroundStyle(ZapTheme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Picker("Voice", selection: $engine) {
                    Text("Apple").tag("apple")
                    Text("Kokoro").tag("kokoro")
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            if engine == "kokoro" {
                Picker("Kokoro voice", selection: $kokoroVoice) {
                    ForEach(KokoroVoice.voices, id: \.self) { Text(KokoroVoice.label($0)).tag($0) }
                }
                .frame(maxWidth: 300)
                Text(kokoro.summary)
                    .font(.system(size: 12))
                    .foregroundStyle(kokoro.status == .ready && kokoro.problem == nil ? ZapTheme.aurora : ZapTheme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            GhostButton(title: "Test voice") {
                if engine == "kokoro" { kokoro.prepare() } // starts or retries; does nothing once ready
                Speaker.shared.speak("Hi, I'm Zap. This is how I'll read your steps.")
            }
        }
        .disabled(!speak)
        .opacity(speak ? 1 : 0.5)
        .padding(.vertical, 4)
        .onChange(of: engine) { _, picked in
            if picked == "kokoro" { kokoro.prepare() }
        }
    }

    /// Text on the left, the switch at the right edge, so every switch lines up.
    private func toggle(_ title: String, _ detail: String, _ value: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(ZapTheme.ink)
                Text(detail).font(.system(size: 12)).foregroundStyle(ZapTheme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Toggle(title, isOn: value)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(ZapTheme.mars)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - History section

/// Everything Zap answered or walked you through, newest first.
private struct HistorySection: View {
    @ObservedObject private var store = NotchModel.shared.session.store
    @State private var confirmClear = false
    @State private var expanded: Set<UUID> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            SectionHeader(
                "History",
                title: "What you",
                italic: "did.",
                blurb: "Questions you asked and tasks Zap walked you through. Click one to open it in the notch."
            )
            GroupCard {
                if store.entries.isEmpty {
                    Text("Nothing yet. Ask Zap something or let it walk you through a task.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(ZapTheme.inkSoft)
                        .padding(.vertical, 6)
                } else {
                    // Up to 500 entries: lazy so only rows near the visible part of the page's ScrollView are built.
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(store.entries.sorted { $0.date > $1.date }) { entry in
                            row(entry)
                            Divider().opacity(0.08)
                        }
                    }
                    HStack {
                        Spacer()
                        GhostButton(title: "Clear history") { confirmClear = true }
                    }
                    .padding(.top, 4)
                }
            }
            .animation(reduceMotion ? nil : .zapFade, value: store.entries.count)
        }
        .confirmationDialog("Clear all history?", isPresented: $confirmClear) {
            Button("Clear all", role: .destructive) {
                store.removeAll()
                // Task text also lives in learned plans, the recent-task trail and per-task run counts.
                GuideClient.shared.forgetAllPlans()
                RecentTasks.shared.clear()
                LearnerProgress.clear()
            }
        } message: {
            Text("Every saved question, answer and task is removed from this Mac. This cannot be undone.")
        }
    }

    private func row(_ entry: HistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 10) {
            Circle()
                .fill(entry.steps != nil ? ZapTheme.aurora : ZapTheme.plasma)
                .frame(width: 7, height: 7)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.question.isEmpty ? entry.topic : entry.question)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ZapTheme.ink)
                    .lineLimit(1)
                Text(detail(entry))
                    .font(.system(size: 11.5))
                    .foregroundStyle(ZapTheme.inkSoft)
            }
            Spacer(minLength: 8)
            Button {
                Task { await NotchModel.shared.reopen(entry); NotchModel.shared.open(NotchModel.shared.page) }
            } label: {
                Image(systemName: "arrow.up.forward.app").foregroundStyle(ZapTheme.inkSoft)
            }
            .buttonStyle(ZapButtonStyle())
            .help(entry.steps != nil ? "Walk through this task again" : "Open this answer")
            Button { store.delete(entry) } label: {
                Image(systemName: "trash").foregroundStyle(ZapTheme.inkSoft)
            }
            .buttonStyle(ZapButtonStyle())
            .help("Delete")
            Button {
                if expanded.contains(entry.id) { expanded.remove(entry.id) } else { expanded.insert(entry.id) }
            } label: {
                Image(systemName: expanded.contains(entry.id) ? "chevron.up" : "chevron.down").foregroundStyle(ZapTheme.inkSoft)
            }
            .buttonStyle(ZapButtonStyle())
            .help("What was done")
        }
        if expanded.contains(entry.id) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(Self.details(entry).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(size: 11.5))
                        .foregroundStyle(ZapTheme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .textSelection(.enabled)
            .padding(.leading, 17)
        }
        }
        .padding(.vertical, 4)
    }

    /// Everything kept about an entry, in order: how the last run went and each step of it, or
    /// the question's answer and the conversation after it. Older entries show what they have.
    static func details(_ entry: HistoryEntry) -> [String] {
        if let steps = entry.steps {
            let log = entry.log.flatMap { $0.isEmpty ? nil : $0 }
                ?? steps.enumerated().map { "\($0.offset + 1). \($0.element)" }
            return [entry.outcome].compactMap { $0 } + log
        }
        return ["Zap: \(entry.nudge)"] + (entry.thread ?? [])
    }

    private func detail(_ entry: HistoryEntry) -> String {
        let runs = max(NotchModel.runs(entry), 1)
        let kind = entry.steps.map { "Task · \($0.count) steps · \(runs == 1 ? "1 run" : "\(runs) runs")" } ?? "Question"
        let app = entry.app.isEmpty ? "" : " · \(entry.app)"
        return "\(kind)\(app) · \(NotchModel.ago(entry.date))"
    }
}

// MARK: - Privacy section

private struct PrivacySection: View {
    @ObservedObject private var settings = AppSettings.shared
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
                    title: "Voice",
                    text: "What you say is turned into text by Apple Speech, which may use Apple's servers. Only the text reaches Zap."
                )
                privacyRow(
                    icon: "photo",
                    title: "Screen + on-screen text",
                    text: ModelRoute(provider: settings.llmBackend, chosenModel: "", apiKey: "",
                                     ollamaBaseURL: settings.ollamaBaseURL, customBaseURL: settings.customLocalBaseURL).onDevice
                        ? "When you ask or start a guide, a screenshot, the text and controls on screen, and your words go to the model running on this Mac. Nothing leaves it."
                        : settings.llmBackend.needsAPIKey
                            ? "When you ask or start a guide, a screenshot, the text and controls on screen, and your words go to \(settings.llmBackend.displayName) with your own key. Their privacy policy applies."
                            : "When you ask or start a guide, a screenshot, the text and controls on screen, and your words go to the server at your \(settings.llmBackend.displayName) address, which is not this Mac. Its privacy policy applies."
                )
                privacyRow(
                    icon: "clock.arrow.circlepath",
                    title: "History",
                    text: "Your questions, answers and guided tasks stay on this Mac. Delete any of them in History."
                )
                privacyRow(
                    icon: "chart.bar.xaxis",
                    title: "Telemetry",
                    text: "None. Zap has no analytics, no crash reporter, no remote configuration."
                )
            }
            HStack {
                Spacer()
                GhostButton(title: "Show logs in Finder", action: revealLogs)
            }
            Text(SettingsView.versionLine(Bundle.main.infoDictionary))
                .font(.system(size: 11))
                .foregroundStyle(ZapTheme.inkSoft)
                .textSelection(.enabled)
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

    private func revealLogs() {
        let file = DebugLogger.logFileURL
        // The file may have been deleted since launch; then show its folder.
        let target = FileManager.default.fileExists(atPath: file.path) ? file : DebugLogger.logFolder
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }
}
