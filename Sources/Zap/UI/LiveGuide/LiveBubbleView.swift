import SwiftUI

struct LiveBubbleView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject private var session: VoiceLiveSession
    @State private var isExpanded = true

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self._session = ObservedObject(wrappedValue: coordinator.pipeline.voiceLive)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            if isExpanded {
                Divider().opacity(0.12)
                content
                Divider().opacity(0.12)
                footer
            }
        }
        // The whole panel is now user-resizable from any edge (see
        // FloatingPanel.resizeStorageKey). We fill whatever size the
        // user has picked instead of locking to a fixed width, and keep
        // a sensible minimum so the chrome doesn't collapse on itself.
        .frame(
            minWidth: 320,
            maxWidth: .infinity,
            minHeight: isExpanded ? 200 : 56,
            maxHeight: .infinity
        )
        .background(ZapBackground(compact: true))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(stateColor.opacity(0.40), lineWidth: 1)
        )
        .overlay(alignment: .bottomTrailing) {
            // Visible affordance for the native resize edge — without this
            // a borderless panel gives no hint that it's draggable.
            ResizeGrip()
                .padding(4)
                .allowsHitTesting(false)
        }
        .shadow(color: stateColor.opacity(0.18), radius: 12, x: 0, y: 5)
        .padding(6)
        .preferredColorScheme(.dark)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 8) {
            ZapWordmark(size: .small)
            Text("·")
                .font(.system(size: 11))
                .foregroundStyle(ZapTheme.inkFaint)
            stateIndicator
            Text(stateTitle)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(stateColor)
            Text(stateSubtitle)
                .font(.system(size: 12, weight: .regular, design: .serif))
                .italic()
                .foregroundStyle(ZapTheme.inkSoft)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer()
            Text("turn \(session.turnCount + 1)")
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(ZapTheme.inkFaint)
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { isExpanded.toggle() }
            } label: {
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(ZapTheme.inkSoft)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
            Button {
                coordinator.toggleLiveMode()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(ZapTheme.inkSoft)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    // MARK: - Content

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Real-time audio level when listening — reassures the user we're hearing them.
            if case .listening = session.state {
                AudioLevelMeter(level: session.audioLevel, accent: ZapTheme.aurora)
                    .frame(height: 24)
                    .transition(.opacity)
            }

            if !session.userTranscript.isEmpty {
                // Cap the user-said block so a long voice transcript can't
                // squeeze the AI answer off-screen — but leave the AI block
                // free to consume whatever space remains.
                turnBlock(
                    label: "You said",
                    text: session.userTranscript,
                    color: ZapTheme.inkSoft,
                    fillsRemaining: false
                )
                .frame(maxHeight: 110)
            }

            // The AI response fills whatever vertical room the user has
            // given the panel. Make the panel taller → more answer visible.
            // While Zap is thinking the placeholder is replaced by an
            // EQ-style bar animation so the user has a clear, alive
            // signal that we're working on it (rather than an ambiguous
            // "…" that's easy to mistake for a stalled session).
            turnBlock(
                label: "Zap",
                text: session.aiResponse.isEmpty ? aiPlaceholder : session.aiResponse,
                color: ZapTheme.amber,
                fillsRemaining: true,
                placeholder: session.aiResponse.isEmpty,
                showThinkingBars: session.state == .thinking && session.aiResponse.isEmpty
            )

            if case let .error(msg) = session.state {
                errorBlock(msg)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(.easeInOut(duration: 0.18), value: session.state)
    }

    /// Hint text shown in the AI block before the first response so the
    /// panel has something to display while the user pre-sizes it.
    private var aiPlaceholder: String {
        switch session.state {
        case .speaking, .thinking: return "…"
        case .error: return ""
        default:
            return "Just talk. Zap will hear you, look at your screen, and answer out loud.\n\nDrag any edge of this panel to resize it — make it as tall as you want for long answers."
        }
    }

    private func turnBlock(
        label: String,
        text: String,
        color: Color,
        fillsRemaining: Bool,
        placeholder: Bool = false,
        showThinkingBars: Bool = false
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(color)
            ScrollView(.vertical, showsIndicators: true) {
                Group {
                    // The "You said" block is verbatim transcript — render
                    // as plain text so a literal '*' the user spoke isn't
                    // accidentally interpreted as markdown. The "Zap" block
                    // is model output that may sneak in **bold** etc., so
                    // we route it through MarkdownText to avoid showing
                    // raw asterisks. While Zap is composing a response we
                    // swap the placeholder for an EQ-style bar animation
                    // so the user can see Zap is alive and working.
                    if showThinkingBars {
                        HStack(spacing: 10) {
                            ThinkingBars(
                                color: ZapTheme.amber,
                                barCount: 5,
                                barWidth: 3,
                                spacing: 3,
                                minHeight: 4,
                                maxHeight: 22
                            )
                            .frame(height: 22)
                            Text("thinking")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(ZapTheme.inkSoft)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 4)
                    } else if fillsRemaining, !placeholder {
                        MarkdownText(
                            text,
                            font: .system(size: 12.5),
                            color: ZapTheme.ink
                        )
                    } else {
                        Text(text)
                            .font(.system(size: 12.5))
                            .foregroundStyle(placeholder ? ZapTheme.inkFaint : ZapTheme.ink)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, placeholder ? 4 : 0)
            }
            .frame(maxWidth: .infinity, maxHeight: fillsRemaining ? .infinity : nil, alignment: .topLeading)
        }
    }

    private func errorBlock(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Live paused", systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ZapTheme.mars)
            Text(message)
                .font(.system(size: 12))
                .foregroundStyle(ZapTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button {
                    coordinator.pipeline.voiceLive.retryAfterError()
                } label: {
                    Label("Retry", systemImage: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(ZapTheme.marsGradient)
                        )
                        .foregroundStyle(Color(red: 0.1, green: 0.05, blue: 0.06))
                }
                .buttonStyle(.plain)

                if message.localizedCaseInsensitiveContains("api key") {
                    Button {
                        coordinator.openSettingsWindow()
                    } label: {
                        Text("Open Settings")
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
                            )
                            .foregroundStyle(ZapTheme.ink)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(ZapTheme.mars.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(ZapTheme.mars.opacity(0.32), lineWidth: 1)
        )
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 8) {
            if session.state == .speaking {
                Button {
                    coordinator.pipeline.voiceLive.interruptSpeech()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 9, weight: .bold))
                        Text("Stop")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .foregroundStyle(ZapTheme.mars)
                    .background(
                        Capsule().fill(ZapTheme.mars.opacity(0.16))
                    )
                    .overlay(
                        Capsule().strokeBorder(ZapTheme.mars.opacity(0.45), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help("Stop Zap mid-sentence and start listening again")
                .keyboardShortcut(.escape, modifiers: [])
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
            }

            Button {
                coordinator.showChatbox()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 9, weight: .bold))
                    Text("Back")
                        .font(.system(size: 11, weight: .semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .foregroundStyle(ZapTheme.inkSoft)
                .background(
                    Capsule().fill(Color.white.opacity(0.06))
                )
                .overlay(
                    Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .help("Pause voice chat and return to chatbox")

            Button {
                if !session.aiResponse.isEmpty {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(session.aiResponse, forType: .string)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.on.doc")
                    Text("Copy")
                }
                .font(.system(size: 11))
            }
            .buttonStyle(.plain)
            .foregroundStyle(ZapTheme.inkSoft)

            Spacer()

            Text("listens · sees · guides")
                .font(.system(size: 10))
                .foregroundStyle(ZapTheme.inkFaint)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .animation(.easeOut(duration: 0.15), value: session.state)
    }

    // MARK: - State helpers

    private var stateColor: Color {
        switch session.state {
        case .idle: return ZapTheme.inkFaint
        case .listening: return ZapTheme.aurora
        case .thinking: return ZapTheme.amber
        case .speaking: return ZapTheme.plasma
        case .error: return ZapTheme.mars
        }
    }

    private var stateTitle: String {
        switch session.state {
        case .idle: return "Idle"
        case .listening: return "Listening"
        case .thinking: return "Thinking"
        case .speaking: return "Speaking"
        case .error: return "Paused"
        }
    }

    private var stateSubtitle: String {
        switch session.state {
        case .idle: return "press Live to start"
        case .listening: return "say something"
        case .thinking: return "looking at your screen"
        case .speaking: return "answering aloud"
        case .error: return "needs attention"
        }
    }

    @ViewBuilder
    private var stateIndicator: some View {
        switch session.state {
        case .listening:
            PulsingDot(color: ZapTheme.aurora)
        case .thinking:
            ThinkingBars(color: ZapTheme.amber, barCount: 4, barWidth: 2, spacing: 2, minHeight: 3, maxHeight: 11)
        case .speaking:
            Image(systemName: "waveform")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(ZapTheme.plasma)
                .symbolEffect(.variableColor.iterative, options: .repeating)
        case .error:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11))
                .foregroundStyle(ZapTheme.mars)
        case .idle:
            Image(systemName: "circle.dashed")
                .font(.system(size: 11))
                .foregroundStyle(ZapTheme.inkFaint)
        }
    }
}

// MARK: - Thinking bars

/// Continuously animated EQ-style bars used while Live is composing a
/// response. Driven by `TimelineView(.animation)` so the layout updates
/// every frame without us managing a `Timer` or `withAnimation` loop —
/// each bar height is a phase-shifted sine wave on the current time.
///
/// The default sizing is tuned for the in-line "Zap is thinking" strip
/// inside the AI block. The state-pill icon variant passes smaller
/// `barWidth` / `maxHeight` to match the rest of the indicator glyphs.
struct ThinkingBars: View {
    var color: Color = ZapTheme.amber
    var barCount: Int = 5
    var barWidth: CGFloat = 3
    var spacing: CGFloat = 3
    var minHeight: CGFloat = 4
    var maxHeight: CGFloat = 22
    /// Bars per second — visually most "thinking-like" around 1.5-2.
    var speed: Double = 1.7

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: false)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: spacing) {
                ForEach(0 ..< barCount, id: \.self) { i in
                    Capsule(style: .continuous)
                        .fill(color)
                        .frame(width: barWidth, height: height(for: i, time: t))
                        .opacity(0.55 + 0.45 * normalized(for: i, time: t))
                }
            }
            .frame(height: maxHeight, alignment: .center)
        }
        .accessibilityLabel("Zap is thinking")
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func normalized(for index: Int, time: Double) -> CGFloat {
        // Each bar gets its own phase so they don't move in lockstep.
        // The 0.55 factor staggers neighbours far enough apart to read
        // as a clean wave but close enough to feel coherent.
        let phase = Double(index) * 0.55
        let s = sin(time * .pi * 2 * speed + phase)
        return CGFloat((s + 1.0) / 2.0)
    }

    private func height(for index: Int, time: Double) -> CGFloat {
        let n = normalized(for: index, time: time)
        return minHeight + (maxHeight - minHeight) * n
    }
}

// MARK: - Audio level meter

struct AudioLevelMeter: View {
    let level: Float
    let accent: Color

    private let barCount = 28

    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 3) {
                ForEach(0 ..< barCount, id: \.self) { idx in
                    let height = barHeight(for: idx, full: geo.size.height)
                    RoundedRectangle(cornerRadius: 2)
                        .fill(barColor(for: idx))
                        .frame(width: max(2, (geo.size.width - CGFloat(barCount - 1) * 3) / CGFloat(barCount)),
                               height: height)
                        .frame(maxHeight: geo.size.height, alignment: .center)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(.linear(duration: 0.07), value: level)
    }

    private func barHeight(for index: Int, full: CGFloat) -> CGFloat {
        // Center-weighted: bars in the middle react more strongly.
        let center = CGFloat(barCount) / 2
        let distance = abs(CGFloat(index) - center) / center
        let envelope = 1.0 - distance * 0.55
        let l = CGFloat(level)
        let h = full * (0.18 + 0.82 * l * envelope)
        return max(2, h)
    }

    private func barColor(for index: Int) -> Color {
        let l = CGFloat(level)
        let center = CGFloat(barCount) / 2
        let distance = abs(CGFloat(index) - center) / center
        let active = l > 0.05 + distance * 0.5
        return active ? accent : accent.opacity(0.18)
    }
}
