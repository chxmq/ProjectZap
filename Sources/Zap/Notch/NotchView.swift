import SwiftUI

/// Zap's single interface: the notch itself, grown. Closed it is the notch; while a guide runs,
/// wings beside it carry the bolt and the step count; open, it drops into the panel that holds
/// the field, an answer, the guide, or History.
struct NotchView: View {
    /// The visible panel body: the open shape less its inward-curved top corners.
    static let bodyWidth = NotchLayout.openWidth - 2 * NotchShape.expanded.top

    @ObservedObject var stage: NotchStage
    @ObservedObject private var notch = NotchModel.shared
    @ObservedObject private var session = NotchModel.shared.session
    @ObservedObject private var engine = GuidanceEngine.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let layout = stage.layout
        let phase = stage.phase
        let size = layout.size(for: phase, contentHeight: stage.contentHeight)
        ZStack(alignment: .top) {
            surface(height: size.height)
            if phase == .live {
                wings.transition(.opacity)
            }
            if phase == .open {
                VStack(spacing: 0) {
                    header.frame(height: layout.notchHeight)
                    panel
                }
                .transition(reveal)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipShape(NotchShape(phase: phase))
        .shadow(color: .black.opacity(phase == .open ? 0.5 : 0), radius: 16, y: 8)
        .offset(x: layout.notch.midX - layout.canvas.midX)
        .frame(width: NotchLayout.canvasSize.width, height: NotchLayout.canvasSize.height, alignment: .top)
        .animation(motion(for: phase), value: phase)
        .animation(motion(for: phase), value: stage.contentHeight)
        .preferredColorScheme(.dark)
    }

    // MARK: Motion

    private func motion(for phase: NotchPhase) -> Animation {
        if reduceMotion { return .easeInOut(duration: 0.15) }
        switch phase {
        case .open: return .spring(response: 0.42, dampingFraction: 0.8)
        case .peek: return .interactiveSpring(response: 0.38, dampingFraction: 0.8)
        case .closed, .live: return .spring(response: 0.45, dampingFraction: 1)
        }
    }

    /// Content condenses out of the notch: from blurred and squashed against the top to sharp.
    private var reveal: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .modifier(active: Reveal(hidden: 1), identity: Reveal(hidden: 0)),
                           removal: .opacity.animation(.easeOut(duration: 0.12)))
    }

    // MARK: Surface

    /// Black where it meets the notch, fading into Zap's plum below it when open.
    private func surface(height: CGFloat) -> some View {
        ZStack {
            Color.black
            if stage.phase == .open {
                ZapBackground(compact: true)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                                 .init(color: .black, location: min(1, (stage.layout.notchHeight + 40) / max(height, 1)))],
                                         startPoint: .top, endPoint: .bottom))
                    .transition(.opacity)
            }
        }
    }

    // MARK: Live: the guide in the wings

    private var wings: some View {
        HStack(spacing: 0) {
            LightningBoltShape()
                .fill(ZapTheme.marsGradient)
                .frame(width: 10, height: 15)
                .shadow(color: ZapTheme.mars.opacity(0.6), radius: 4)
                .frame(maxWidth: .infinity)
            Color.clear.frame(width: stage.layout.notch.width)
            stepCount.frame(maxWidth: .infinity)
        }
        .padding(.horizontal, NotchShape.compact.top)
        .frame(height: stage.layout.notchHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(engine.stepCount > 0 ? "Zap guide, step \(engine.currentStepIndex + 1) of \(engine.stepCount)" : "Zap guide")
    }

    @ViewBuilder
    private var stepCount: some View {
        if engine.stepCount == 0 || engine.state == .locating {
            ProgressView().controlSize(.mini).tint(ZapTheme.amber)
        } else {
            Text("\(min(engine.currentStepIndex + 1, engine.stepCount))/\(engine.stepCount)")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ZapTheme.amber)
                .contentTransition(.numericText())
                .animation(.snappy, value: engine.currentStepIndex)
        }
    }

    // MARK: Open: the band beside the notch, then the panel

    private var header: some View {
        HStack(spacing: 0) {
            ZapWordmark(size: .small)
                .frame(maxWidth: .infinity, alignment: .leading)
            Color.clear.frame(width: stage.layout.notch.width)
            headerStatus
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, NotchShape.expanded.top + 12)
    }

    @ViewBuilder
    private var headerStatus: some View {
        if session.busy || notch.planning {
            ProgressView().controlSize(.small).tint(ZapTheme.amber)
        } else if !engine.isRunning {
            HotkeyChip(text: AppSettings.shared.displayName(for: .openZap), help: "Open Zap from anywhere")
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 16)
            if showsFooter { footer }
        }
        .frame(width: Self.bodyWidth)
        .fixedSize(horizontal: false, vertical: true)
        .background(GeometryReader { Color.clear.preference(key: ContentHeightKey.self, value: $0.size.height) })
        .onPreferenceChange(ContentHeightKey.self) { stage.contentHeight = $0 }
        .onExitCommand { stage.send(.escape) }
    }

    private var showsFooter: Bool { !engine.isRunning && engine.state != .complete && session.diagnosis == nil && !session.busy }

    @ViewBuilder
    private var content: some View {
        if engine.isRunning {
            GuideSection(engine: engine)
        } else if engine.state == .complete {
            DoneSection(engine: engine, onClose: { stage.send(.escape) }) { engine.state = .idle; notch.clear() }
        } else if session.busy || session.diagnosis != nil {
            AnswerSection(session: session, notch: notch)
        } else if notch.planning {
            Working(text: "Planning your steps…")
        } else {
            switch notch.page {
            case .home: HomeSection(notch: notch, session: session)
            case .history: HistorySection(notch: notch)
            case .saved(let id): SavedSection(notch: notch, entry: notch.entry(id))
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 0) {
            FooterLink(notch.page == .history ? "Back" : "History") {
                notch.page = notch.page == .history ? .home : .history
            }
            Text("·").font(.system(size: 12)).foregroundStyle(ZapTheme.inkFaint).padding(.horizontal, 2)
            FooterLink("Settings") { SettingsWindow.show() }
            Spacer()
            Text("Hold").font(.system(size: 11.5)).foregroundStyle(ZapTheme.inkSoft)
            HotkeyChip(text: "right ⌘", help: "Hold the right Command key and speak").padding(.horizontal, 5)
            Text("to speak").font(.system(size: 11.5)).foregroundStyle(ZapTheme.inkSoft)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .overlay(Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1), alignment: .top)
    }
}

private struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// `hidden` 1 is blurred, squashed against the top and transparent; 0 is the content as it is.
private struct Reveal: ViewModifier {
    let hidden: CGFloat
    func body(content: Content) -> some View {
        content
            .blur(radius: 8 * hidden)
            .scaleEffect(x: 1, y: 1 - 0.4 * hidden, anchor: .top)
            .opacity(1 - hidden)
    }
}

// MARK: - Home: one field, then Recent

private struct HomeSection: View {
    @ObservedObject var notch: NotchModel
    @ObservedObject var session: AnswerSession
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !notch.missingPermissions.isEmpty {
                Notice(text: "Zap needs \(notch.missingPermissions.joined(separator: " and ")) to see and point at your screen.",
                       action: "Allow") { GuideModule.showOnboarding() }
                    .padding(.bottom, 12)
            }
            if let status = session.status, !status.isEmpty {
                Notice(text: status, action: status.contains("Settings") ? "Settings" : nil) {
                    SettingsWindow.show()
                }
                .padding(.bottom, 12)
            }
            InputField(placeholder: notch.listening ? "Listening…" : "Ask about your screen, or say what to do",
                       text: $notch.text, listening: notch.listening, focused: $focused,
                       onMic: { notch.toggleListening() },
                       onSend: { Task { await notch.submit() } })
            recent
        }
        .onAppear { focused = true }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
            if note.object is NotchCanvas { focused = true }
        }
    }

    @ViewBuilder
    private var recent: some View {
        let items = Array(notch.history.prefix(4))
        SectionLabel("Recent")
            .padding(.top, 16)
            .padding(.bottom, 4)
        if items.isEmpty {
            Text("Try “make a new folder on the Desktop” or “what does this error mean?”")
                .font(.system(size: 12.5))
                .foregroundStyle(ZapTheme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
        } else {
            VStack(spacing: 2) {
                ForEach(items) { entry in
                    HistoryRow(entry: entry) { Task { await notch.reopen(entry) } }
                }
            }
        }
    }
}

// MARK: - Answer: the subject, the reply, and where it is on screen

private struct AnswerSection: View {
    @ObservedObject var session: AnswerSession
    @ObservedObject var notch: NotchModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let d = session.diagnosis {
                HStack(alignment: .firstTextBaseline) {
                    Text(Self.sentence(d.topic))
                        .font(.system(size: 19, weight: .bold))
                        .tracking(-0.2)
                        .foregroundStyle(ZapTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    CloseButton { notch.clear() }
                }
                Text(meta(d))
                    .font(.system(size: 11.5))
                    .foregroundStyle(ZapTheme.inkSoft)
                    .padding(.top, 4)
                ScrollView {
                    Text(session.thread.last?.tutor ?? d.nudge)
                        .font(.system(size: 13.5))
                        .lineSpacing(3)
                        .foregroundStyle(ZapTheme.inkSoft)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxHeight: 220)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
                actions(d)
                    .padding(.top, 14)
                if session.busy {
                    Working(text: "Looking again…").padding(.top, 12)
                } else {
                    InputField(placeholder: notch.listening ? "Listening…" : "Ask a follow-up…",
                               text: $session.replyText, listening: notch.listening, focused: $focused, compact: true,
                               onMic: { notch.toggleListening() },
                               onSend: { Task { await session.sendReply() } })
                        .padding(.top, 14)
                }
            } else {
                Working(text: session.phase == .reading ? "Reading your screen…" : "Working it out…")
            }
        }
    }

    @ViewBuilder
    private func actions(_ d: ScreenAnswer) -> some View {
        HStack(spacing: 8) {
            // A how-to can be walked on screen; a mistake or exercise stays hint-first.
            if d.direct == true {
                PrimaryButton(title: "Show me on screen") { Task { await notch.guide(d.question) } }
            }
            SecondaryButton(title: "Explain more") {
                session.replyText = "Explain that in more detail, with a small example."
                Task { await session.sendReply() }
            }
            .disabled(session.busy)
        }
    }

    private func meta(_ d: ScreenAnswer) -> String {
        let asked = session.thread.last.map { "You asked “\($0.student)”" } ?? "You asked “\(d.question)”"
        if session.solved { return "\(asked) · solved" }
        return session.ringed ? "\(asked) · ringed on your screen" : asked
    }

    static func sentence(_ s: String) -> String {
        guard let first = s.first else { return s }
        return first.uppercased() + s.dropFirst()
    }
}

// MARK: - Guide: the current step, big, with the steps as a bar

private struct GuideSection: View {
    @ObservedObject var engine: GuidanceEngine
    @ObservedObject private var notch = NotchModel.shared
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(headline)
                .font(.system(size: 21, weight: .bold))
                .tracking(-0.2)
                .foregroundStyle(ZapTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if !meta.isEmpty {
                Text(meta)
                    .font(.system(size: 11.5))
                    .foregroundStyle(ZapTheme.inkSoft)
                    .padding(.top, 4)
            }
            if let help = engine.helpLine {
                Notice(text: help, action: "Show me again") { engine.showAgain() }
                    .padding(.top, 12)
            }
            if engine.stepCount > 0 {
                StepBar(count: engine.stepCount, current: engine.currentStepIndex)
                    .padding(.top, 14)
            }
            if let next = engine.nextInstruction, engine.fade != .tryFirst {
                (Text("Next: ").foregroundStyle(ZapTheme.inkSoft) + Text(LearnerProgress.short(next)).foregroundStyle(ZapTheme.inkSoft))
                    .font(.system(size: 12))
                    .padding(.top, 8)
            }
            if !engine.statusMessage.isEmpty, engine.state == .manual || engine.state == .locating {
                Working(text: engine.state == .locating ? "Finding it on your screen…" : engine.statusMessage)
                    .padding(.top, 10)
            }
            HStack(spacing: 8) {
                if engine.fade == .tryFirst, engine.awaitingReveal {
                    PrimaryButton(title: "Show me now") { engine.revealNow() }
                } else {
                    SecondaryButton(title: "Back") { engine.previousStep() }
                        .disabled(engine.currentStepIndex == 0)
                    SecondaryButton(title: "Next") { engine.nextStep() }
                }
                Spacer()
                QuietButton(title: "Stop") { engine.stopGuidance() }
            }
            .padding(.top, 14)
            // Typed or spoken, it goes to the guide as a correction ("that's the wrong chat").
            InputField(placeholder: notch.listening ? "Listening…" : "Stuck? Tell me what's wrong",
                       text: $notch.text, listening: notch.listening, focused: $focused, compact: true,
                       onMic: { notch.toggleListening() },
                       onSend: { Task { await notch.submit() } })
                .padding(.top, 12)
        }
        .onChange(of: engine.helpLine) { _, help in if help != nil { focused = true } }
    }

    private var headline: String {
        if engine.fade == .tryFirst, engine.state != .manual { return "You've done this before. Go ahead." }
        return engine.currentInstruction.isEmpty ? "Planning your steps…" : engine.currentInstruction
    }

    private var meta: String {
        let task = AnswerSection.sentence(engine.currentTask)
        guard !task.isEmpty else { return "" }
        switch engine.fade {
        case .full: return task
        case .short: return "\(task) · short cues this time"
        case .tryFirst: return "\(task) · I'll point if you wait"
        }
    }
}

private struct DoneSection: View {
    @ObservedObject var engine: GuidanceEngine
    let onClose: () -> Void
    let onDone: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(TaskTitle.make(planTitle: engine.planTitle, request: engine.currentTask))
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(ZapTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                CloseButton(action: onClose)
            }
            Text(nextTime)
                .font(.system(size: 13))
                .foregroundStyle(ZapTheme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            if engine.stepCount > 0 {
                StepBar(count: engine.stepCount, current: engine.stepCount).padding(.top, 14)
            }
            HStack { PrimaryButton(title: "Ask something else", action: onDone) }.padding(.top, 14)
        }
    }

    /// What changes next time, as the guide backs off.
    private var nextTime: String {
        switch LearnerProgress.fade(afterCompletions: LearnerProgress.completions(of: engine.currentTask)) {
        case .full: return "Do it again soon and I'll help a little less."
        case .short: return "Next time I'll give short cues only."
        case .tryFirst: return "Next time you go first; I'll point only if you wait."
        }
    }
}

// MARK: - History

private struct HistorySection: View {
    @ObservedObject var notch: NotchModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("History")
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(ZapTheme.ink)
            Text("Questions you asked and tasks Zap walked you through.")
                .font(.system(size: 11.5))
                .foregroundStyle(ZapTheme.inkSoft)
                .padding(.top, 4)
                .padding(.bottom, 10)
            if notch.history.isEmpty {
                Text("Nothing yet.").font(.system(size: 13)).foregroundStyle(ZapTheme.inkSoft).padding(8)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(notch.history) { entry in
                            HistoryRow(entry: entry) { Task { await notch.reopen(entry) } }
                                .contextMenu { Button("Delete", role: .destructive) { notch.session.store.delete(entry) } }
                        }
                    }
                }
                .frame(maxHeight: 250)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct SavedSection: View {
    @ObservedObject var notch: NotchModel
    let entry: HistoryEntry?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let entry {
                HStack(alignment: .firstTextBaseline) {
                    Text(AnswerSection.sentence(entry.topic))
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(ZapTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    CloseButton { notch.page = .history }
                }
                Text("You asked “\(entry.question)” in \(entry.app) · \(NotchModel.ago(entry.date))")
                    .font(.system(size: 11.5))
                    .foregroundStyle(ZapTheme.inkSoft)
                    .padding(.top, 4)
                Text(entry.nudge)
                    .font(.system(size: 13.5))
                    .lineSpacing(3)
                    .foregroundStyle(ZapTheme.inkSoft)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10)
                HStack { SecondaryButton(title: "Ask again on this screen") { Task { await notch.ask(entry.question) } } }
                    .padding(.top, 14)
            }
        }
    }
}

// MARK: - Pieces

private struct HistoryRow: View {
    let entry: HistoryEntry
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Circle()
                    .fill(entry.steps != nil ? ZapTheme.aurora : ZapTheme.plasma)
                    .frame(width: 6, height: 6)
                Text(entry.question.isEmpty ? entry.topic : entry.question)
                    .font(.system(size: 13))
                    .foregroundStyle(ZapTheme.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                Text(trailing)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(entry.steps != nil && NotchModel.runs(entry) >= 2 ? ZapTheme.amber : ZapTheme.inkSoft)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(hovering ? Color.white.opacity(0.06) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(entry.steps != nil ? "Walk through this task again" : "See this answer")
    }

    private var trailing: String {
        guard entry.steps != nil else { return NotchModel.ago(entry.date) }
        let runs = max(NotchModel.runs(entry), 1)
        return runs == 1 ? "1 run" : "\(runs) runs"
    }
}

private struct InputField: View {
    let placeholder: String
    @Binding var text: String
    var listening: Bool
    var focused: FocusState<Bool>.Binding
    var compact = false
    let onMic: () -> Void
    let onSend: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .foregroundStyle(ZapTheme.ink)
                .focused(focused)
                .onSubmit(onSend)
            RoundIcon(systemName: listening ? "stop.fill" : "mic.fill",
                      tint: listening ? ZapTheme.mars : ZapTheme.inkSoft,
                      help: listening ? "Stop listening" : "Speak instead of typing", action: onMic)
            if !compact || !text.isEmpty {
                Button(action: onSend) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(text.isEmpty ? ZapTheme.inkFaint : ZapTheme.onMars)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(text.isEmpty ? Color.white.opacity(0.12) : ZapTheme.mars))
                }
                .buttonStyle(.plain)
                .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                .help("Send")
                .accessibilityLabel("Send")
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 7)
        .frame(height: compact ? 40 : 44)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(focused.wrappedValue ? ZapTheme.amber.opacity(0.55) : Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}

private struct RoundIcon: View {
    let systemName: String
    var tint: Color = ZapTheme.inkSoft
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.white.opacity(0.07)))
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct CloseButton: View {
    let action: () -> Void
    var body: some View {
        RoundIcon(systemName: "xmark", help: "Close", action: action)
            .scaleEffect(0.86)
    }
}

struct StepBar: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<max(count, 0), id: \.self) { i in
                Capsule()
                    .fill(fill(i))
                    .frame(height: 6)
                    .shadow(color: i == current ? ZapTheme.mars.opacity(0.6) : .clear, radius: 5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(min(current + 1, count)) of \(count)")
    }

    private func fill(_ i: Int) -> AnyShapeStyle {
        if i < current { return AnyShapeStyle(ZapTheme.aurora) }
        if i == current { return AnyShapeStyle(ZapTheme.marsGradient) }
        return AnyShapeStyle(Color.white.opacity(0.12))
    }
}

private struct SectionLabel: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .tracking(1.5)
            .foregroundStyle(ZapTheme.inkSoft)
            .padding(.horizontal, 8)
    }
}

private struct Notice: View {
    let text: String
    var action: String?
    var perform: () -> Void = {}

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(ZapTheme.amber)
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(ZapTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let action { SecondaryButton(title: action, action: perform) }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(ZapTheme.amber.opacity(0.10)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(ZapTheme.amber.opacity(0.28), lineWidth: 1))
    }
}

private struct Working: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small).tint(ZapTheme.amber)
            Text(text).font(.system(size: 12.5)).foregroundStyle(ZapTheme.inkSoft)
        }
    }
}

private struct PrimaryButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(ZapTheme.onMars)
                .padding(.horizontal, 13)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(ZapTheme.marsGradient))
                .shadow(color: ZapTheme.mars.opacity(0.35), radius: 7, x: 0, y: 3)
        }
        .buttonStyle(.plain)
    }
}

private struct SecondaryButton: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(enabled ? ZapTheme.ink : ZapTheme.inkFaint)
                .padding(.horizontal, 13)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(hovering && enabled ? 0.10 : 0.06)))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct QuietButton: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(hovering ? ZapTheme.ink : ZapTheme.inkSoft)
                .padding(.horizontal, 10)
                .frame(height: 32)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

private struct FooterLink: View {
    let title: String
    let action: () -> Void
    @State private var hovering = false
    init(_ title: String, action: @escaping () -> Void) { self.title = title; self.action = action }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(hovering ? ZapTheme.ink : ZapTheme.inkSoft)
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
