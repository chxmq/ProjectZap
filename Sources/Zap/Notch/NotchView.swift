import SwiftUI

/// Zap's single interface, inside DynamicNotchKit's expanded notch: the field, an answer, the guide,
/// or History. DNK draws the notch shape and its black; this view brings Zap's plum and content.
struct NotchView: View {
    @ObservedObject private var notch = NotchModel.shared
    @ObservedObject private var session = NotchModel.shared.session
    @ObservedObject private var engine = GuidanceEngine.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The shown section's height, eased so DNK's notch grows and shrinks with it.
    @State private var bodyHeight: CGFloat?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            // Sections overlap while they crossfade.
            ZStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    statusLine
                    content
                        .padding(.horizontal, 16)
                        .padding(.top, 12)
                        .padding(.bottom, 16)
                    if showsFooter { footer }
                }
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
                    if bodyHeight == nil || reduceMotion {
                        bodyHeight = height
                    } else {
                        withAnimation(.smooth(duration: 0.35)) { bodyHeight = height }
                    }
                }
                .id(section)
                .transition(.opacity)
            }
            .modifier(EasedHeight(height: bodyHeight))
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35), value: section)
        }
        .frame(width: 422)
        .background(alignment: .top) { surface }
        .onExitCommand { NotchController.shared.dismiss() }
        .preferredColorScheme(.dark)
    }

    /// Zap's plum, fading up into DNK's black where it meets the notch. It overflows to DNK's edges,
    /// where DNK's notch shape clips it.
    private var surface: some View {
        ZapBackground(compact: true)
            .mask(VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 40)
                Color.black
            })
            .padding(.horizontal, -40)
            .padding(.bottom, -40)
    }

    private var header: some View {
        HStack {
            ZapWordmark(size: .small)
            Spacer()
            if session.busy || notch.planning {
                ProgressView().controlSize(.small).tint(ZapTheme.amber)
            }
        }
        .padding(.horizontal, 16)
        // Under a notch it sits in the band beside it, which DNK keeps clear above the panel.
        .frame(height: notch.notchHeight > 0 ? notch.notchHeight : 24)
        .padding(.top, -notch.notchHeight)
    }

    /// What used to be the overhead banner: a message to read, or what Zap is busy with
    /// (unless the section already says it is planning). A guide step shows in GuideSection.
    @ViewBuilder
    private var statusLine: some View {
        switch notch.status {
        case .message(let text):
            Notice(text: text).padding(.horizontal, 16).padding(.top, 12)
        case .progress(_, let text) where section != .planning:
            Working(text: text).padding(.horizontal, 16).padding(.top, 12)
        default:
            EmptyView()
        }
    }

    private enum Section: Hashable { case guide, done, answer, planning, home, history, saved(UUID) }

    private var section: Section {
        if engine.isRunning { return .guide }
        if engine.state == .complete { return .done }
        if session.busy || session.diagnosis != nil { return .answer }
        if notch.planning { return .planning }
        switch notch.page {
        case .home: return .home
        case .history: return .history
        case .saved(let id): return .saved(id)
        }
    }

    private var showsFooter: Bool {
        switch section {
        case .guide, .done, .answer: false
        case .planning, .home, .history, .saved: true
        }
    }

    @ViewBuilder
    private var content: some View {
        switch section {
        case .guide: GuideSection(engine: engine)
        case .done: DoneSection(engine: engine, onClose: { NotchController.shared.dismiss() }) { engine.state = .idle; notch.clear() }
        case .answer: AnswerSection(session: session, notch: notch)
        case .planning: Working(text: "Planning your steps…")
        case .home: HomeSection(notch: notch, session: session)
        case .history: HistorySection(notch: notch)
        case .saved(let id): SavedSection(notch: notch, entry: notch.entry(id))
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
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .overlay(Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1), alignment: .top)
    }
}

/// A height that animates frame by frame, so layout above it (DNK's notch shape) follows smoothly
/// instead of jumping to the end size.
private struct EasedHeight: ViewModifier, Animatable {
    var height: CGFloat?
    var animatableData: CGFloat {
        get { height ?? 0 }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        content.frame(height: height, alignment: .top).clipped()
    }
}

// MARK: - Compact: beside the notch while a guide runs or Zap is busy

/// Left of the notch.
struct GuideBolt: View {
    var body: some View {
        LightningBoltShape()
            .fill(ZapTheme.marsGradient)
            .frame(width: 10, height: 15)
            .shadow(color: ZapTheme.mars.opacity(0.6), radius: 4)
            .accessibilityHidden(true)
    }
}

/// Right of the notch: the guide's step (a spinner while Zap looks for it), or what Zap is busy with.
struct CompactStatus: View {
    @ObservedObject private var engine = GuidanceEngine.shared
    @ObservedObject private var notch = NotchModel.shared

    var body: some View {
        Group {
            if !engine.isRunning, case .progress(let label, _) = notch.status {
                HStack(spacing: 5) {
                    ProgressView().controlSize(.mini).tint(ZapTheme.amber)
                    Text(label).font(.system(size: 12, weight: .semibold)).foregroundStyle(ZapTheme.amber)
                }
            } else if engine.stepCount == 0 || engine.state == .locating {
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var accessibilityText: String {
        if !engine.isRunning, case .progress(let label, _) = notch.status { return "Zap, \(label.lowercased())" }
        return engine.stepCount > 0 ? "Zap guide, step \(engine.currentStepIndex + 1) of \(engine.stepCount)" : "Zap guide"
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
            if let window = note.object as? NSWindow, window === NotchController.shared.panel { focused = true }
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
