import AppKit
import AVFoundation
import Combine
import Speech
import SwiftUI

@MainActor
final class LiveGuideOverlayModel: ObservableObject {
    enum Phase {
        case idle
        case thinking
        case highlight
        case error
    }

    @Published var phase: Phase = .idle
    @Published var instruction: String = ""
    @Published var xNorm: Double = 0.5
    @Published var yNorm: Double = 0.5
    @Published var radiusNorm: Double = 0.045
    @Published var lastXNorm: Double = 0.5
    @Published var lastYNorm: Double = 0.5
    @Published var lastRadiusNorm: Double = 0.045
    @Published var hasLastHighlight: Bool = false
    @Published var done: Bool = false
    @Published var errorMessage: String?
    @Published var stepNumber: Int = 0

    func setThinking() {
        phase = .thinking
        errorMessage = nil
    }

    func apply(result: LiveGuideStepResult) {
        instruction = result.instruction
        xNorm = result.xNorm
        yNorm = result.yNorm
        radiusNorm = result.radiusNorm ?? 0.045
        lastXNorm = xNorm
        lastYNorm = yNorm
        lastRadiusNorm = radiusNorm
        hasLastHighlight = true
        done = result.done
        stepNumber += 1
        phase = .highlight
    }

    func setError(_ message: String) {
        errorMessage = message
        phase = .error
    }

    func reset() {
        phase = .idle
        instruction = ""
        errorMessage = nil
        done = false
        stepNumber = 0
        lastXNorm = 0.5
        lastYNorm = 0.5
        lastRadiusNorm = 0.045
        hasLastHighlight = false
    }
}

// MARK: - Main Overlay Content

private struct LiveGuideOverlayContent: View {
    @ObservedObject var model: LiveGuideOverlayModel
    private let hudMaxWidth: CGFloat = 520
    private let chromeBottomInset: CGFloat = 36
    private let sideInset: CGFloat = 24
    private var liveGuideHotkey: String {
        AppSettings.shared.displayName(for: .liveGuide)
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let minSide = max(1, min(w, h))
            let cx = CGFloat(model.xNorm) * w
            let cy = CGFloat(model.yNorm) * h
            let ringR = CGFloat(model.radiusNorm) * minSide
            let lastCx = CGFloat(model.lastXNorm) * w
            let lastCy = CGFloat(model.lastYNorm) * h
            let lastRingR = CGFloat(model.lastRadiusNorm) * minSide

            ZStack(alignment: .topLeading) {
                // Spotlight dimming layer
                if model.phase == .highlight {
                    SpotlightDimLayer(
                        cx: cx,
                        cy: cy,
                        spotRadius: max(ringR * 2.5, 60),
                        done: model.done
                    )
                    .transition(.opacity)
                }

                // Thinking phase
                if model.phase == .thinking {
                    ZStack {
                        if model.hasLastHighlight {
                            SpotlightDimLayer(
                                cx: lastCx,
                                cy: lastCy,
                                spotRadius: max(lastRingR * 2.5, 60),
                                done: false
                            )
                            .opacity(0.5)

                            TargetRing(
                                x: lastCx,
                                y: lastCy,
                                ringRadius: lastRingR,
                                done: false,
                                dimmed: true,
                                stepNumber: model.stepNumber
                            )
                        }

                        ThinkingPill()
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .padding(.bottom, chromeBottomInset)
                            .transition(.asymmetric(
                                insertion: .scale(scale: 0.85).combined(with: .opacity),
                                removal: .opacity
                            ))
                    }
                }

                // Error phase
                if model.phase == .error, let err = model.errorMessage {
                    ErrorCard(message: err)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, chromeBottomInset)
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.9).combined(with: .opacity),
                            removal: .opacity
                        ))
                }

                // Highlight phase: ring + beam + instruction card
                if model.phase == .highlight {
                    TargetRing(
                        x: cx,
                        y: cy,
                        ringRadius: ringR,
                        done: model.done,
                        dimmed: false,
                        stepNumber: model.stepNumber
                    )
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.3).combined(with: .opacity),
                        removal: .opacity
                    ))
                }

                // Instruction card at bottom
                VStack {
                    Spacer()
                    if model.phase == .highlight, !model.instruction.isEmpty {
                        InstructionCard(
                            instruction: model.instruction,
                            done: model.done,
                            stepNumber: model.stepNumber,
                            hotkeyHint: liveGuideHotkey,
                            maxWidth: min(hudMaxWidth, w - (sideInset * 2))
                        )
                        .padding(.horizontal, sideInset)
                        .padding(.bottom, chromeBottomInset)
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity),
                            removal: .opacity
                        ))
                    }
                }
                .frame(width: w, height: h)

                // Animated beam from card to target
                if model.phase == .highlight, !model.instruction.isEmpty {
                    AnimatedBeam(
                        fromX: w / 2,
                        fromY: h - chromeBottomInset - 20,
                        toX: cx,
                        toY: cy + ringR + 4,
                        done: model.done
                    )
                    .allowsHitTesting(false)
                }
            }
            .animation(.spring(response: 0.5, dampingFraction: 0.78), value: model.phase)
            .animation(.spring(response: 0.55, dampingFraction: 0.8), value: model.xNorm)
            .animation(.spring(response: 0.55, dampingFraction: 0.8), value: model.yNorm)
            .animation(.spring(response: 0.55, dampingFraction: 0.8), value: model.radiusNorm)
        }
    }
}

// MARK: - Spotlight Dim Layer

private struct SpotlightDimLayer: View {
    let cx: CGFloat
    let cy: CGFloat
    let spotRadius: CGFloat
    let done: Bool

    var body: some View {
        Canvas { ctx, size in
            let dimColor = Color.black.opacity(0.42)
            let accentColor = (done ? ZapTheme.aurora : ZapTheme.amber).opacity(0.06)

            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(dimColor))

            let spotRect = CGRect(
                x: cx - spotRadius,
                y: cy - spotRadius,
                width: spotRadius * 2,
                height: spotRadius * 2
            )
            let spotPath = Path(ellipseIn: spotRect)
            ctx.blendMode = .destinationOut
            ctx.fill(spotPath, with: .radialGradient(
                Gradient(colors: [.white, .white.opacity(0.8), .clear]),
                center: CGPoint(x: cx, y: cy),
                startRadius: 0,
                endRadius: spotRadius
            ))

            ctx.blendMode = .normal
            ctx.fill(spotPath, with: .radialGradient(
                Gradient(colors: [accentColor, .clear]),
                center: CGPoint(x: cx, y: cy),
                startRadius: 0,
                endRadius: spotRadius * 0.8
            ))
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Target Ring (enhanced multi-layer)

private struct TargetRing: View {
    let x: CGFloat
    let y: CGFloat
    let ringRadius: CGFloat
    let done: Bool
    let dimmed: Bool
    let stepNumber: Int

    private var accent: Color { done ? ZapTheme.aurora : ZapTheme.amber }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: false)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let pulse = 0.94 + 0.06 * sin(t * 2.5)

            ZStack {
                // Outer glow ring
                Circle()
                    .stroke(accent.opacity(0.2), lineWidth: 2)
                    .frame(width: ringRadius * 2.6 * pulse, height: ringRadius * 2.6 * pulse)

                // Main ring
                Circle()
                    .stroke(accent.opacity(0.9), lineWidth: 3)
                    .frame(width: ringRadius * 2 * pulse, height: ringRadius * 2 * pulse)
                    .shadow(color: accent.opacity(0.5), radius: 12)

                // Center dot
                Circle()
                    .fill(accent)
                    .frame(width: 8, height: 8)
                    .shadow(color: accent, radius: 4)

                // Step badge or checkmark
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .background(Circle().fill(accent).frame(width: 22, height: 22))
                        .shadow(color: accent.opacity(0.6), radius: 6)
                        .offset(x: ringRadius * 1.2, y: -ringRadius * 1.2)
                } else if stepNumber > 0 {
                    Text("\(stepNumber)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(accent).shadow(color: accent.opacity(0.5), radius: 4))
                        .offset(x: ringRadius * 1.2, y: -ringRadius * 1.2)
                }
            }
            .opacity(dimmed ? 0.3 : 1)
            .position(x: x, y: y)
        }
    }
}

// MARK: - Animated Beam (card → target connector)

private struct AnimatedBeam: View {
    let fromX: CGFloat
    let fromY: CGFloat
    let toX: CGFloat
    let toY: CGFloat
    let done: Bool

    private var accent: Color { done ? ZapTheme.aurora : ZapTheme.amber }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let dashPhase = CGFloat(t * 30.0).truncatingRemainder(dividingBy: 20)

            Canvas { ctx, _ in
                var path = Path()
                let midY = (fromY + toY) / 2
                path.move(to: CGPoint(x: fromX, y: fromY))
                path.addCurve(
                    to: CGPoint(x: toX, y: toY),
                    control1: CGPoint(x: fromX, y: midY),
                    control2: CGPoint(x: toX, y: midY)
                )

                ctx.stroke(
                    path,
                    with: .linearGradient(
                        Gradient(colors: [accent.opacity(0.04), accent.opacity(0.25), accent.opacity(0.04)]),
                        startPoint: CGPoint(x: fromX, y: fromY),
                        endPoint: CGPoint(x: toX, y: toY)
                    ),
                    style: StrokeStyle(lineWidth: 1.2, lineCap: .round, dash: [6, 4], dashPhase: dashPhase)
                )
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Thinking Pill

private struct ThinkingPill: View {
    var body: some View {
        HStack(spacing: 10) {
            ThinkingDots()
            Text("Analyzing screen…")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ZapTheme.ink)
                .lineLimit(1)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(
            ZStack {
                Color(red: 0.04, green: 0.024, blue: 0.071).opacity(0.92)
                RoundedRectangle(cornerRadius: 100, style: .continuous)
                    .fill(ZapTheme.amber.opacity(0.04))
            }
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke(ZapTheme.amber.opacity(0.38), lineWidth: 1)
        )
        .clipShape(Capsule(style: .continuous))
        .shadow(color: .black.opacity(0.55), radius: 16, x: 0, y: 8)
    }
}

private struct ThinkingDots: View {
    @State private var active = 0

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(ZapTheme.amber)
                    .frame(width: 6, height: 6)
                    .scaleEffect(active == i ? 1.3 : 0.7)
                    .opacity(active == i ? 1 : 0.4)
            }
        }
        .onAppear {
            Timer.scheduledTimer(withTimeInterval: 0.35, repeats: true) { _ in
                withAnimation(.easeInOut(duration: 0.25)) {
                    active = (active + 1) % 3
                }
            }
        }
    }
}

// MARK: - Error Card

private struct ErrorCard: View {
    let message: String

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(ZapTheme.mars)
                    .font(.system(size: 14))
                Text("Guide error")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(ZapTheme.mars)
            }
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(ZapTheme.inkSoft)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(maxWidth: 420)
        .background(Color(red: 0.04, green: 0.024, blue: 0.071).opacity(0.92))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(ZapTheme.mars.opacity(0.45), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.55), radius: 16, x: 0, y: 8)
    }
}

// MARK: - Instruction Card

private struct InstructionCard: View {
    let instruction: String
    let done: Bool
    let stepNumber: Int
    let hotkeyHint: String
    let maxWidth: CGFloat

    private var accent: Color { done ? ZapTheme.aurora : ZapTheme.amber }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Step header
            HStack(spacing: 8) {
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ZapTheme.aurora)
                } else {
                    Text("STEP \(stepNumber)")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .tracking(1.2)
                        .foregroundStyle(accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule().fill(accent.opacity(0.15))
                        )
                }
                Spacer()
                if !done {
                    HotkeyChip(text: hotkeyHint, help: "Next step")
                }
            }

            // Instruction text
            Text(instruction)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(done ? ZapTheme.aurora : ZapTheme.ink)
                .fixedSize(horizontal: false, vertical: true)

            // Footer hint
            if done {
                Text("Goal complete! Press Esc to close the overlay.")
                    .font(.system(size: 12))
                    .foregroundStyle(ZapTheme.inkFaint)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "cursorarrow.click.2")
                        .font(.system(size: 10))
                        .foregroundStyle(ZapTheme.inkFaint)
                    Text("Click the highlighted control, then press")
                        .foregroundStyle(ZapTheme.inkFaint)
                    Text(hotkeyHint)
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(ZapTheme.inkSoft)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.white.opacity(0.08))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .stroke(Color.white.opacity(0.18), lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    Text("for next step.")
                        .foregroundStyle(ZapTheme.inkFaint)
                }
                .font(.system(size: 11.5))
                .lineLimit(2)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: maxWidth, alignment: .leading)
        .background(
            ZStack {
                Color(red: 0.04, green: 0.024, blue: 0.071).opacity(0.90)
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(accent.opacity(0.03))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [accent.opacity(0.4), accent.opacity(0.12)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 1
                )
        )
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.5), radius: 24, x: 0, y: 14)
    }
}

// MARK: - Overlay Controller

@MainActor
final class LiveGuideOverlayController: NSObject, AVSpeechSynthesizerDelegate {
    let model = LiveGuideOverlayModel()
    private var panel: NSPanel?
    private let synthesizer = AVSpeechSynthesizer()
    /// The screen the overlay is currently aligned to (for AX element collection).
    private(set) var currentScreen: NSScreen?
    /// Called when TTS finishes speaking an instruction.
    var onSpeechFinished: (() -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    nonisolated func speechSynthesizer(_: AVSpeechSynthesizer, didFinish _: AVSpeechUtterance) {
        Task { @MainActor in self.onSpeechFinished?() }
    }

    nonisolated func speechSynthesizer(_: AVSpeechSynthesizer, didCancel _: AVSpeechUtterance) {
        Task { @MainActor in self.onSpeechFinished?() }
    }

    func prepareIfNeeded() {
        if panel == nil {
            let rect = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 800, height: 600)
            let p = NSPanel(
                contentRect: rect,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .screenSaver
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.isReleasedWhenClosed = false
            let host = NSHostingController(rootView: LiveGuideOverlayContent(model: model))
            p.contentViewController = host
            panel = p
        }
    }

    func alignToScreen(_ screen: NSScreen) {
        prepareIfNeeded()
        guard let panel else { return }
        panel.setFrame(screen.frame, display: true)
        currentScreen = screen
    }

    func hide() {
        synthesizer.stopSpeaking(at: .immediate)
        panel?.orderOut(nil)
        model.reset()
    }

    func orderOutForScreenCapture() {
        panel?.orderOut(nil)
    }

    func orderFrontAfterScreenCapture() {
        panel?.orderFrontRegardless()
    }

    // MARK: - Voice Assistance

    func speakInstruction(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            onSpeechFinished?()
            return
        }

        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: trimmed)
        let settings = AppSettings.shared
        utterance.voice = VoiceLiveSession.resolveVoice(identifier: settings.liveVoiceIdentifier)
        utterance.rate = max(0.35, min(0.60, settings.liveSpeechRate))
        utterance.pitchMultiplier = 1.05
        utterance.preUtteranceDelay = 0.3
        utterance.volume = 0.85
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}

// MARK: - Guide Voice Listener

/// Lightweight speech recognizer that runs during Live Guide to accept
/// simple voice commands: "next" / "done" / "stop" / "okay" (and Hindi
/// equivalents). Fires callbacks so the coordinator can advance or stop
/// the guide hands-free.
@MainActor
final class GuideVoiceListener: NSObject {
    enum Command {
        case next
        case stop
    }

    var onCommand: ((Command) -> Void)?

    private let audioEngine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var debounceTask: Task<Void, Never>?
    private var isRunning = false
    /// Prevents re-entering startListening while TTS is active.
    private(set) var isPaused = false

    func start() {
        guard !isRunning else { return }
        guard PermissionChecker.microphoneStatus == .authorized,
              PermissionChecker.speechAuthorizationStatus == .authorized
        else { return }

        let lang = AppSettings.shared.sarvamLanguage
        if !lang.isEmpty, lang != "en-IN" {
            let localeID = lang.replacingOccurrences(of: "-IN", with: "_IN")
            recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeID))
                ?? SFSpeechRecognizer(locale: Locale(identifier: "hi_IN"))
                ?? SFSpeechRecognizer(locale: Locale.current)
        } else {
            recognizer = SFSpeechRecognizer(locale: Locale(identifier: "hi_IN"))
                ?? SFSpeechRecognizer(locale: Locale.current)
        }

        guard let recognizer, recognizer.isAvailable else { return }
        isRunning = true
        beginListening()
    }

    func stop() {
        isRunning = false
        isPaused = false
        debounceTask?.cancel()
        debounceTask = nil
        teardown()
        recognizer = nil
    }

    /// Pause listening while TTS speaks — mic picking up speaker audio
    /// causes false "next" triggers.
    func pause() {
        isPaused = true
        teardown()
    }

    /// Resume listening after TTS finishes.
    func resume() {
        guard isRunning else { return }
        isPaused = false
        // Small delay so the speaker audio fully fades out.
        debounceTask?.cancel()
        debounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard self.isRunning, !self.isPaused else { return }
            self.beginListening()
        }
    }

    private func beginListening() {
        guard isRunning, !isPaused else { return }
        guard let recognizer, recognizer.isAvailable else { return }

        teardown()

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            req.requiresOnDeviceRecognition = true
        }
        recognitionRequest = req

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return }

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.recognitionRequest?.append(buffer)
        }

        do {
            audioEngine.prepare()
            try audioEngine.start()
        } catch {
            input.removeTap(onBus: 0)
            return
        }

        recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                if let result {
                    let text = result.bestTranscription.formattedString
                    if let cmd = Self.parseCommand(text) {
                        self.teardown()
                        self.onCommand?(cmd)
                        // Restart listening after a brief pause so we catch the next command.
                        self.debounceTask?.cancel()
                        self.debounceTask = Task { @MainActor in
                            try? await Task.sleep(for: .seconds(2))
                            guard self.isRunning, !self.isPaused else { return }
                            self.beginListening()
                        }
                    }
                }
                if error != nil {
                    let nsErr = error! as NSError
                    if !nsErr.localizedDescription.lowercased().contains("cancel") {
                        // Restart on transient errors.
                        self.debounceTask?.cancel()
                        self.debounceTask = Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1))
                            guard self.isRunning, !self.isPaused else { return }
                            self.beginListening()
                        }
                    }
                }
            }
        }
    }

    private func teardown() {
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        recognitionRequest?.endAudio()
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequest = nil
    }

    private static let nextWords: Set<String> = [
        "next", "okay", "ok", "done", "yes", "continue",
        "aagey", "aage", "agla", "theek", "thik",
        "haan", "chalo", "agli"
    ]

    private static let nextPhrases: Set<String> = [
        "theek hai", "agli step", "go ahead", "next step"
    ]

    private static let stopWords: Set<String> = [
        "stop", "quit", "exit", "cancel",
        "ruko", "band", "bas", "khatam"
    ]

    private static let stopPhrases: Set<String> = [
        "band karo", "ruk jao"
    ]

    private static func parseCommand(_ transcript: String) -> Command? {
        let lower = transcript.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let words = lower.split(separator: " ").map(String.init)
        let lastWords = Array(words.suffix(4))
        let lastPhrase = lastWords.joined(separator: " ")

        for phrase in stopPhrases {
            if lastPhrase.hasSuffix(phrase) { return .stop }
        }
        for phrase in nextPhrases {
            if lastPhrase.hasSuffix(phrase) { return .next }
        }

        if let lastWord = lastWords.last {
            if stopWords.contains(lastWord) { return .stop }
            if nextWords.contains(lastWord) { return .next }
        }

        return nil
    }
}
