import AVFoundation
import Speech
import SwiftUI

struct HUDView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var conversationStore = ConversationStore.shared
    @StateObject private var commandSpeech = CommandSpeechRecognizer()
    @State private var commandText = ""
    @State private var isHoveringClose = false

    @ViewBuilder
    var body: some View {
        Group {
            switch settings.widgetOverlayStyle {
            case .full:
                fullWidget
            case .compactDots:
                compactDotsWidget
            }
        }
        .onAppear {
            coordinator.refreshHUDOverlay()
        }
        .onChange(of: settings.widgetOverlayStyle) { _, _ in
            coordinator.refreshHUDOverlay()
        }
        .onChange(of: coordinator.compactCommandExpanded) { _, _ in
            coordinator.refreshHUDOverlay()
        }
    }

    private var fullWidget: some View {
        VStack(spacing: 0) {
            header
            content
            statusArea
            recentSection
            Divider().opacity(0.12)
            footer
        }
        .frame(width: 396)
        .background(ZapBackground())
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.16), Color.white.opacity(0.04)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: .black.opacity(0.40), radius: 14, x: 0, y: 6)
        .padding(8)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var recentSection: some View {
        let recent = Array(conversationStore.conversations.prefix(3))
        if !recent.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("RECENT")
                        .font(.system(size: 9, weight: .semibold))
                        .tracking(1.5)
                        .foregroundStyle(ZapTheme.inkFaint)
                    Spacer()
                    Button {
                        coordinator.openSettingsWindow()
                    } label: {
                        Text("View all →")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(ZapTheme.amber)
                    }
                    .buttonStyle(.plain)
                    .help("Opens History tab in Settings")
                }
                VStack(spacing: 4) {
                    ForEach(recent) { convo in
                        RecentRow(conversation: convo) {
                            coordinator.openSettingsWindow()
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    private var compactDotsWidget: some View {
        let expanded = coordinator.compactCommandExpanded
        return VStack(spacing: 8) {
            HStack(spacing: 10) {
                PlanetCometButton(isListening: commandSpeech.isListening) {
                    if !expanded {
                        coordinator.compactCommandExpanded = true
                    } else {
                        toggleCommandListening()
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(expanded ? "Command bar" : "Tap planet to command")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ZapTheme.ink)
                    Text(expanded ? "Type or speak: guide / live chat / make context" : "Guide · Live chat · Make context")
                        .font(.system(size: 10.5))
                        .foregroundStyle(ZapTheme.inkSoft)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                Button {
                    settings.widgetOverlayStyle = .full
                } label: {
                    Image(systemName: "rectangle.expand.vertical")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ZapTheme.inkSoft)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.white.opacity(0.07)))
                }
                .buttonStyle(.plain)
                .help("Open full widget")
            }

            if expanded {
                HStack(spacing: 8) {
                    TextField("guide / live chat / make context", text: $commandText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(ZapTheme.ink)
                        .onSubmit { submitUnifiedCommand(commandText) }
                    Button {
                        toggleCommandListening()
                    } label: {
                        Image(systemName: commandSpeech.isListening ? "stop.fill" : "mic.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(commandSpeech.isListening ? ZapTheme.mars : ZapTheme.inkSoft)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.white.opacity(0.07)))
                    }
                    .buttonStyle(.plain)
                    Button {
                        submitUnifiedCommand(commandText)
                    } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(ZapTheme.mars))
                    }
                    .buttonStyle(.plain)
                    Button {
                        if commandSpeech.isListening { commandSpeech.stop(submit: false) }
                        commandText = ""
                        coordinator.compactCommandExpanded = false
                    } label: {
                        CloseGlyph()
                            .frame(width: 24, height: 24)
                            .background(Circle().fill(Color.white.opacity(0.07)))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.06))
                )

                if let error = commandSpeech.errorText, !error.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(ZapTheme.amber)
                        Text(error)
                            .font(.system(size: 10.5))
                            .foregroundStyle(ZapTheme.ink)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                }
            }
        }
        .onChange(of: commandSpeech.transcript) { _, newValue in
            if commandSpeech.isListening { commandText = newValue }
        }
        .onChange(of: commandSpeech.finalTranscript) { _, newValue in
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                submitUnifiedCommand(trimmed)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            ZapBackground(compact: true)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(ZapTheme.surfaceStroke, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.40), radius: 14, x: 0, y: 6)
        )
        .frame(
            width: expanded ? HUDView.compactPlanetExpandedSize.width : HUDView.compactPlanetCollapsedSize.width,
            height: expanded ? HUDView.compactPlanetExpandedSize.height : HUDView.compactPlanetCollapsedSize.height
        )
        .preferredColorScheme(.dark)
    }

    static let compactPlanetCollapsedSize = NSSize(width: 312, height: 66)
    static let compactPlanetExpandedSize = NSSize(width: 420, height: 144)
    static let fullWidgetSize = NSSize(width: 436, height: 508)

    private func submitUnifiedCommand(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if commandSpeech.isListening {
            commandSpeech.stop(submit: false)
        }
        commandText = ""
        coordinator.compactCommandExpanded = false
        Task { await coordinator.runUnifiedCommand(trimmed) }
    }

    private func toggleCommandListening() {
        if commandSpeech.isListening {
            commandSpeech.stop(submit: true)
        } else {
            commandSpeech.start()
        }
    }

    private func buildCompactMenu() -> NSMenu {
        let menu = NSMenu()
        let target = CompactMenuTarget(coordinator: coordinator, settings: settings)

        let fullItem = NSMenuItem(title: "Open Full Widget", action: #selector(CompactMenuTarget.openFullWidget(_:)), keyEquivalent: "")
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(CompactMenuTarget.openSettings(_:)), keyEquivalent: ",")
        let permItem = NSMenuItem(title: "Permissions…", action: #selector(CompactMenuTarget.openPermissions(_:)), keyEquivalent: "")
        let quitItem = NSMenuItem(title: "Quit Zap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        for item in [fullItem, settingsItem, permItem] {
            item.target = target
        }
        menu.items = [fullItem, settingsItem, permItem, .separator(), quitItem]
        objc_setAssociatedObject(menu, &CompactMenuTarget.assocKey, target, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return menu
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            ZapWordmark()
            providerBadge
                .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 6 }
            Spacer()
            Button {
                coordinator.toggleHUD()
            } label: {
                CloseGlyph()
                    .frame(width: 22, height: 22)
                    .background(
                        Circle().fill(Color.white.opacity(isHoveringClose ? 0.14 : 0.06))
                    )
            }
            .buttonStyle(.plain)
            .onHover { isHoveringClose = $0 }
            .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 6 }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 10)
    }

    private var captureModeTitle: String {
        if coordinator.isProcessingContext { return "Preparing…" }
        return coordinator.isRecordingContext ? "Stop & Send" : "Capture"
    }

    private var captureModeSubtitle: String {
        if coordinator.isProcessingContext { return "Summarizing…" }
        return coordinator.isRecordingContext ? "Recording…" : "Screen → clipboard"
    }

    private var providerBadge: some View {
        let hasKey = settings.apiKey != nil
        return HStack(spacing: 5) {
            Circle()
                .fill(hasKey ? ZapTheme.aurora : ZapTheme.amber)
                .frame(width: 5, height: 5)
            Text(settings.llmBackend.displayName)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(ZapTheme.inkSoft)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            Capsule().fill(Color.white.opacity(0.05))
        )
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
        .help(hasKey ? "API key saved" : "No API key set yet — open Settings.")
    }

    // MARK: - Content

    private var content: some View {
        // Three equal-weight mode tiles. Capture used to be a dominating
        // hero button on its own row, which made Ask + Live feel like
        // afterthoughts even though Live is the highest-engagement mode.
        // Putting all three on equal footing matches how users actually
        // think about Zap ("I have three things I can do").
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                MiniModeButton(
                    title: captureModeTitle,
                    subtitle: captureModeSubtitle,
                    hotkeyHint: settings.displayName(for: .captureContext),
                    gradient: [ZapTheme.amber, ZapTheme.mars],
                    isActive: coordinator.isRecordingContext || coordinator.isProcessingContext,
                    glyph: {
                        if coordinator.isProcessingContext {
                            AnyView(
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(ZapTheme.amber)
                                    .frame(width: 18, height: 18)
                            )
                        } else if coordinator.isRecordingContext {
                            AnyView(StopGlyph())
                        } else {
                            AnyView(RecordGlyph())
                        }
                    },
                    action: { Task { await coordinator.toggleContextMode() } },
                    isDisabled: coordinator.isProcessingContext
                )
                MiniModeButton(
                    title: "Ask",
                    subtitle: "About this screen",
                    hotkeyHint: settings.displayName(for: .ask),
                    gradient: [Color(red: 1.00, green: 0.82, blue: 0.54), ZapTheme.amber],
                    isActive: false,
                    glyph: { QuoteGlyph() },
                    action: { coordinator.showAskMode() }
                )
                MiniModeButton(
                    title: coordinator.liveEnabled ? "Stop Live" : "Live",
                    subtitle: coordinator.liveEnabled ? "Watching…" : "Voice chat",
                    hotkeyHint: settings.displayName(for: .live),
                    gradient: [ZapTheme.plasma, ZapTheme.mars],
                    isActive: coordinator.liveEnabled,
                    glyph: { coordinator.liveEnabled ? AnyView(StopGlyph()) : AnyView(WaveformGlyph()) },
                    action: { coordinator.toggleLiveMode() }
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 12)
    }

    // MARK: - Status area (recording + toast + live)

    @ViewBuilder
    private var statusArea: some View {
        if coordinator.isRecordingContext {
            recordingBanner
        } else if coordinator.isProcessingContext {
            processingBanner
        }
        if let toast = coordinator.pipeline.toastMessage {
            toastBanner(toast)
        }
    }

    private var recordingBanner: some View {
        HStack(spacing: 10) {
            PulsingDot(color: ZapTheme.mars)
            Text("Recording context…")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ZapTheme.ink)
            Spacer()
            Text("auto-stops in 10s")
                .font(.system(size: 11))
                .foregroundStyle(ZapTheme.inkFaint)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(ZapTheme.mars.opacity(0.08))
        .overlay(Rectangle().fill(ZapTheme.mars.opacity(0.22)).frame(height: 1), alignment: .top)
    }

    private var processingBanner: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
                .tint(ZapTheme.amber)
            Text("Preparing summary…")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(ZapTheme.ink)
            Spacer()
            Text("transcribing & summarizing")
                .font(.system(size: 11))
                .foregroundStyle(ZapTheme.inkFaint)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(ZapTheme.amber.opacity(0.08))
        .overlay(Rectangle().fill(ZapTheme.amber.opacity(0.22)).frame(height: 1), alignment: .top)
    }

    private func toastBanner(_ text: String) -> some View {
        let isError = text.localizedCaseInsensitiveContains("fail") ||
            text.localizedCaseInsensitiveContains("unavailable") ||
            text.localizedCaseInsensitiveContains("Grant")
        let tint = isError ? ZapTheme.amber : ZapTheme.aurora
        return HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                .foregroundStyle(tint)
                .font(.system(size: 12))
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(ZapTheme.ink)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(tint.opacity(0.08))
        .overlay(Rectangle().fill(tint.opacity(0.22)).frame(height: 1), alignment: .top)
    }

    private func livePreview(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "dot.radiowaves.left.and.right")
                Text("Live")
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(ZapTheme.plasma)

            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(ZapTheme.ink)
                .lineLimit(5)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(ZapTheme.plasma.opacity(0.08))
        .overlay(Rectangle().fill(ZapTheme.plasma.opacity(0.24)).frame(height: 1), alignment: .top)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 0) {
            TextLink("Guide") { WayloModule.showGuide() }
            FooterDot()
            TextLink("Study") { coordinator.showStudy() }
            FooterDot()
            TextLink("History") { coordinator.openSettingsWindow(initialTab: .history) }
            FooterDot()
            TextLink("Settings") { coordinator.openSettingsWindow() }
            FooterDot()
            TextLink("Permissions") { coordinator.openPermissionsWindow() }
            FooterDot()
            TextLink("Quit") { NSApplication.shared.terminate(nil) }
            Spacer()
            HotkeyChip(text: settings.displayName(for: .toggleHUD), help: "Toggle this HUD")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }
}

private struct PlanetCometButton: View {
    let isListening: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                ZapTheme.aurora.opacity(0.95),
                                ZapTheme.plasma.opacity(0.88),
                                ZapTheme.mars.opacity(0.76),
                            ],
                            center: .center,
                            startRadius: 2,
                            endRadius: 26
                        )
                    )
                    .frame(width: 44, height: 44)
                    .overlay(
                        Circle()
                            .strokeBorder(Color.white.opacity(0.30), lineWidth: 1)
                    )
                    .shadow(color: ZapTheme.plasma.opacity(0.45), radius: 8, x: 0, y: 3)

                Circle()
                    .trim(from: 0.12, to: 0.92)
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.55), Color.white.opacity(0.0)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ),
                        style: StrokeStyle(lineWidth: 1.1, lineCap: .round)
                    )
                    .frame(width: 52, height: 30)
                    .rotationEffect(.degrees(-18))
                    .offset(x: 8, y: -8)

                Image(systemName: isListening ? "waveform" : "globe.americas.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
        }
        .buttonStyle(.plain)
    }
}

@MainActor
private final class CommandSpeechRecognizer: NSObject, ObservableObject {
    @Published var isListening = false
    @Published var transcript = ""
    @Published var finalTranscript = ""
    @Published var errorText: String?

    private let audioEngine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale.current)
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    func start() {
        finalTranscript = ""
        transcript = ""
        errorText = nil

        guard PermissionChecker.microphoneStatus == .authorized else {
            errorText = "Microphone permission is required."
            return
        }
        guard PermissionChecker.speechAuthorizationStatus == .authorized else {
            errorText = "Speech Recognition permission is required."
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            errorText = "Speech recognizer unavailable."
            return
        }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }
        recognitionRequest = req

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            errorText = "Microphone isn't ready yet."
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
            errorText = "Could not start audio: \(error.localizedDescription)"
            return
        }

        isListening = true
        recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
            Task { @MainActor in
                guard let self else { return }
                if let result {
                    self.transcript = result.bestTranscription.formattedString
                    if result.isFinal {
                        self.stop(submit: true)
                    }
                }
                if let error {
                    self.errorText = error.localizedDescription
                    self.stop(submit: false)
                }
            }
        }
    }

    func stop(submit: Bool) {
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
        isListening = false
        if submit {
            let trimmed = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                finalTranscript = trimmed
            }
        }
    }
}

// MARK: - Recent activity strip

/// Compact one-liner shown for each recent conversation in the full HUD.
/// Tapping any row opens History so the user can see the full transcript.
private struct RecentRow: View {
    let conversation: Conversation
    let onTap: () -> Void
    @State private var isHovering = false

    private var kindAccent: Color {
        switch conversation.kind {
        case .live: ZapTheme.plasma
        case .ask: ZapTheme.amber
        case .context: ZapTheme.mars
        case .liveGuide: ZapTheme.aurora
        }
    }

    private var relativeTime: String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .abbreviated
        return f.localizedString(for: conversation.startedAt, relativeTo: Date())
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Circle()
                    .fill(kindAccent)
                    .frame(width: 6, height: 6)
                Text(conversation.title.isEmpty ? "(untitled)" : conversation.title)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ZapTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                Text(relativeTime)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(ZapTheme.inkFaint)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovering ? Color.white.opacity(0.06) : .clear)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Open in History")
    }
}

// MARK: - Wordmark
//
// Custom-drawn lightning bolt + "Zap" wordmark, plays on the brand name.
// The bolt uses a warm amber-to-Mars gradient with a soft Mars-colored glow.
// Re-used everywhere the brand should appear so the visual identity is
// consistent across HUD, Ask, Live, Settings, Permissions, and the
// Recording pill.

struct ZapWordmark: View {
    enum Size {
        case extraSmall, small, medium, large

        var fontSize: CGFloat {
            switch self {
            case .extraSmall: 12
            case .small: 14
            case .medium: 17
            case .large: 21
            }
        }

        var boltWidth: CGFloat {
            switch self {
            case .extraSmall: 7
            case .small: 9
            case .medium: 11
            case .large: 13
            }
        }

        var boltHeight: CGFloat {
            switch self {
            case .extraSmall: 11
            case .small: 14
            case .medium: 17
            case .large: 20
            }
        }

        var spacing: CGFloat {
            switch self {
            case .extraSmall: 3
            case .small: 4
            case .medium: 5
            case .large: 6
            }
        }

        var glowRadius: CGFloat {
            switch self {
            case .extraSmall: 3
            case .small: 4
            case .medium: 5
            case .large: 6
            }
        }
    }

    var size: Size = .large
    var showsText: Bool = true

    var body: some View {
        HStack(spacing: size.spacing) {
            LightningBoltShape()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 1.00, green: 0.82, blue: 0.54),
                            ZapTheme.mars,
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: size.boltWidth, height: size.boltHeight)
                .shadow(color: ZapTheme.mars.opacity(0.5), radius: size.glowRadius, x: 0, y: 1)
            if showsText {
                Text("Zap")
                    .font(.system(size: size.fontSize, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(ZapTheme.ink)
            }
        }
    }
}

struct LightningBoltShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            let w = rect.width
            let h = rect.height
            p.move(to: CGPoint(x: w * 0.62, y: 0))
            p.addLine(to: CGPoint(x: 0, y: h * 0.58))
            p.addLine(to: CGPoint(x: w * 0.38, y: h * 0.58))
            p.addLine(to: CGPoint(x: w * 0.20, y: h))
            p.addLine(to: CGPoint(x: w, y: h * 0.42))
            p.addLine(to: CGPoint(x: w * 0.62, y: h * 0.42))
            p.addLine(to: CGPoint(x: w * 0.78, y: 0))
            p.closeSubpath()
        }
    }
}

// MARK: - Custom glyphs (replace SF Symbols)

/// Hollow ring with a filled centre — clean abstract record icon.
struct RecordGlyph: View {
    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(.white.opacity(0.95), lineWidth: 1.6)
                .frame(width: 18, height: 18)
            Circle()
                .fill(.white)
                .frame(width: 8, height: 8)
        }
    }
}

/// Solid square — abstract stop icon.
struct StopGlyph: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            .fill(.white)
            .frame(width: 12, height: 12)
    }
}

/// Typographic double-quote — abstract "ask" icon.
struct QuoteGlyph: View {
    var body: some View {
        Text("\u{201C}")
            .font(.system(size: 26, weight: .black, design: .serif))
            .foregroundStyle(.white)
            .offset(y: 6)
    }
}

/// Five vertical bars at varying heights — abstract waveform / "live" icon.
struct WaveformGlyph: View {
    var heights: [CGFloat] = [4, 8, 14, 8, 4]
    var body: some View {
        HStack(alignment: .center, spacing: 2) {
            ForEach(heights.indices, id: \.self) { i in
                Capsule()
                    .fill(.white)
                    .frame(width: 2, height: heights[i])
            }
        }
        .frame(height: 16)
    }
}

/// Two crossed strokes — abstract close icon.
struct CloseGlyph: View {
    var body: some View {
        ZStack {
            Capsule()
                .fill(ZapTheme.inkSoft)
                .frame(width: 10, height: 1.4)
                .rotationEffect(.degrees(45))
            Capsule()
                .fill(ZapTheme.inkSoft)
                .frame(width: 10, height: 1.4)
                .rotationEffect(.degrees(-45))
        }
    }
}

// MARK: - Footer link / divider components

private struct TextLink: View {
    let title: String
    let action: () -> Void
    @State private var isHovered = false

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(isHovered ? ZapTheme.ink : ZapTheme.inkSoft)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct FooterDot: View {
    var body: some View {
        Text("·")
            .font(.system(size: 12))
            .foregroundStyle(ZapTheme.inkFaint)
            .padding(.horizontal, 4)
    }
}

// MARK: - Hotkey chip used in headers / footers

struct HotkeyChip: View {
    let text: String
    var help: String? = nil

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(ZapTheme.inkSoft)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
            .help(help ?? text)
    }
}

// MARK: - Components

private struct MiniModeButton<Glyph: View>: View {
    let title: String
    let subtitle: String
    let hotkeyHint: String
    let gradient: [Color]
    let isActive: Bool
    let glyph: () -> Glyph
    let action: () -> Void
    var isDisabled: Bool = false
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 30, height: 30)
                            .shadow(color: (gradient.first ?? ZapTheme.mars).opacity(isHovered ? 0.45 : 0.25), radius: 8, x: 0, y: 3)
                        glyph()
                    }
                    Spacer(minLength: 0)
                    if isActive {
                        PulsingDot(color: gradient.first ?? ZapTheme.plasma, size: 6)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ZapTheme.ink)
                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(ZapTheme.inkSoft)
                        .lineLimit(1)
                }
                HStack {
                    Spacer()
                    HotkeyChip(text: hotkeyHint, help: "\(title) shortcut")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.white.opacity(isHovered ? 0.07 : 0.03))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(isActive ? 0.2 : 0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.55 : 1)
        .onHover { isHovered = $0 }
    }
}

struct PulsingDot: View {
    var color: Color = .red
    var size: CGFloat = 8
    @State private var scale: CGFloat = 0.6
    @State private var opacity: Double = 0.6

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .scaleEffect(scale)
            .opacity(opacity)
            .onAppear {
                withAnimation(.easeInOut(duration: 0.85).repeatForever(autoreverses: true)) {
                    scale = 1.0
                    opacity = 1.0
                }
            }
    }
}

// MARK: - Compact action dots — three colored buttons, each its own role.

enum CompactDotKind {
    case capture
    case ask
    case live
    case liveGuide
    case menu

    var label: String {
        switch self {
        case .capture: "Capture context"
        case .ask: "Ask about screen"
        case .live: "Voice live"
        case .liveGuide: "Live Guide"
        case .menu: "More"
        }
    }

    var gradient: [Color] {
        switch self {
        case .capture: [ZapTheme.amber, ZapTheme.mars]
        case .ask: [Color(red: 1.00, green: 0.82, blue: 0.54), ZapTheme.amber]
        case .live: [ZapTheme.plasma, ZapTheme.mars]
        case .liveGuide: [ZapTheme.aurora, Color(red: 0.24, green: 0.55, blue: 0.98)]
        // Muted surface on the cosmic panel — subordinate to the three
        // saturated mode tiles.
        case .menu: [Color.white.opacity(0.10), Color.white.opacity(0.05)]
        }
    }

    /// Single accent color for shadow / halo / divider tints.
    var accent: Color {
        switch self {
        case .capture: ZapTheme.mars
        case .ask: ZapTheme.amber
        case .live: ZapTheme.plasma
        case .liveGuide: ZapTheme.aurora
        case .menu: ZapTheme.inkSoft
        }
    }
}

/// Square colored tile used inside the compact dock pill.
///
/// Design intent (after a few iterations with the user):
/// - **Colored**, not flat — Capture / Ask / Live each get their own
///   gradient identity that's recognizable at a glance, like macOS
///   shortcut tiles or iOS app icons.
/// - **Square rounded-rect**, not circular — the round "pebbles"
///   read as floating; squares with a subtle hairline border read
///   as embedded toolbar tiles.
/// - **No halos, no glows, no scale-on-hover** — those were the
///   things that made earlier revisions feel "irritating" and
///   "floaty". Hover lifts the glyph color a notch and adds a
///   barely-there inner highlight. Active gets a small status pip.
/// - **Menu button** is intentionally muted (no gradient) so the
///   user reads "three colorful actions, then a quiet 'more'
///   button" rather than four equal-weighted tiles.
struct CompactActionDot: View {
    let kind: CompactDotKind
    let isActive: Bool
    let hotkeyHint: String?
    let action: () -> Void
    var onContextMenu: (() -> Void)? = nil
    var attachedMenu: (() -> NSMenu)? = nil
    var isDisabled: Bool = false

    @State private var isHovering = false
    @State private var isPressed = false

    private static let tileSize: CGFloat = 32
    private static let cornerRadius: CGFloat = 8

    var body: some View {
        ZStack {
            tileBackground
            CompactDotGlyph(kind: kind, tint: glyphTint)
                .opacity(isPressed ? 0.85 : 1.0)

            if isActive {
                Circle()
                    .fill(Color.white)
                    .frame(width: 6, height: 6)
                    .overlay(
                        Circle().strokeBorder(ZapTheme.surface0, lineWidth: 1)
                    )
                    .offset(x: 11, y: 11)
            }
        }
        .frame(width: Self.tileSize, height: Self.tileSize)
        .contentShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .onHover { isHovering = $0 }
        .onTapGesture {
            guard !isDisabled else { return }
            isPressed = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                isPressed = false
            }
            if let menu = attachedMenu?() {
                MenuPopup.show(menu)
            } else {
                action()
            }
        }
        .opacity(isDisabled ? 0.5 : 1)
        .animation(.easeOut(duration: 0.12), value: isHovering)
        .animation(.easeOut(duration: 0.12), value: isActive)
        .animation(.easeOut(duration: 0.10), value: isPressed)
        .help(helpText)
    }

    /// Filled gradient square with a hairline top-highlight. The press
    /// state nudges the gradient stops slightly darker (no scale, no
    /// shadow change) so the click feels tactile without pebbling.
    @ViewBuilder
    private var tileBackground: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        shape
            .fill(
                LinearGradient(
                    colors: kind.gradient.map { $0.opacity(isPressed ? 0.85 : 1.0) },
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isHovering ? 0.40 : 0.22),
                            Color.white.opacity(0.04),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.8
                )
            )
            .frame(width: Self.tileSize, height: Self.tileSize)
    }

    /// Capture / Ask / Live tiles get white glyphs (high contrast on the
    /// saturated gradient). Menu uses warm ink on the subtle light tile.
    private var glyphTint: Color {
        switch kind {
        case .menu: return ZapTheme.inkSoft
        default: return .white
        }
    }

    private var helpText: String {
        if let hint = hotkeyHint, !hint.isEmpty {
            return "\(kind.label) — \(hint)"
        }
        return kind.label
    }
}

/// Slim glyphs rendered in a single tint color. Earlier the icons were
/// hard-coded white because they sat on top of a saturated gradient
/// disc; in the new flat layout the glyph itself carries the kind's
/// identity, so each one accepts an explicit `tint` from its parent.
private struct CompactDotGlyph: View {
    let kind: CompactDotKind
    var tint: Color = ZapTheme.inkSoft

    var body: some View {
        Group {
            switch kind {
            case .capture:
                ZStack {
                    Circle()
                        .strokeBorder(tint, lineWidth: 1.4)
                        .frame(width: 13, height: 13)
                    Circle()
                        .fill(tint)
                        .frame(width: 5, height: 5)
                }
            case .ask:
                Text("\u{201C}")
                    .font(.system(size: 17, weight: .bold, design: .serif))
                    .foregroundStyle(tint)
                    .offset(y: 4)
            case .live:
                HStack(alignment: .center, spacing: 1.5) {
                    ForEach([3.0, 6.0, 10.0, 6.0, 3.0], id: \.self) { h in
                        Capsule()
                            .fill(tint)
                            .frame(width: 1.6, height: h)
                    }
                }
            case .liveGuide:
                ZStack {
                    Circle()
                        .strokeBorder(tint, lineWidth: 1.2)
                        .frame(width: 12, height: 12)
                    Circle()
                        .fill(tint)
                        .frame(width: 3, height: 3)
                }
            case .menu:
                HStack(spacing: 2.5) {
                    ForEach(0 ..< 3, id: \.self) { _ in
                        Circle()
                            .fill(tint)
                            .frame(width: 3, height: 3)
                    }
                }
            }
        }
    }
}

/// Slim vertical separator placed between functional groups in the dock
/// (between the brand mark and actions, and between actions and menu) so
/// the user reads the layout as "logo · actions · more" rather than a
/// stripe of identical dots.
///
/// Hairline between action groups — matches ink-on-cosmic surfaces.
private struct DotDivider: View {
    var body: some View {
        Capsule()
            .fill(Color.white.opacity(0.14))
            .frame(width: 1, height: 18)
    }
}

/// Tiny helper to pop an `NSMenu` near the cursor without needing an NSView reference.
enum MenuPopup {
    static func show(_ menu: NSMenu) {
        let location = NSEvent.mouseLocation
        // `popUp` with nil view treats `at` as screen coordinates (macOS 10.13+).
        menu.popUp(positioning: nil, at: location, in: nil)
    }
}

@MainActor
final class CompactMenuTarget: NSObject {
    static var assocKey: UInt8 = 0

    private weak var coordinator: AppCoordinator?
    private let settings: AppSettings

    init(coordinator: AppCoordinator, settings: AppSettings) {
        self.coordinator = coordinator
        self.settings = settings
    }

    @objc func openFullWidget(_: Any?) {
        settings.widgetOverlayStyle = .full
    }

    @objc func openSettings(_: Any?) {
        coordinator?.openSettingsWindow()
    }

    @objc func openPermissions(_: Any?) {
        coordinator?.openPermissionsWindow()
    }
}
