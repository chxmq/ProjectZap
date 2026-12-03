import SwiftUI

struct StudyPanelView: View {
    @ObservedObject var session: StudySession
    @ObservedObject var guide: TaskGuide
    @AppStorage("zap.mode.learnTask") private var learnTask = false
    var onRevision: () -> Void
    var onSettings: () -> Void
    var onClose: () -> Void
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            // Reset only on the learner's own switch; Revision also sets the mode when it starts a practice.
            Picker("Mode", selection: Binding(get: { learnTask }, set: { learnTask = $0; session.reset(); guide.reset(); typing = true })) {
                Text("Ask a doubt").tag(false)
                Text("Learn a task").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if learnTask {
                learnRow
                taskView
            } else {
                askRow
                if session.phase == .reading || session.phase == .thinking {
                    progress(session.phase == .reading ? "Reading your screen…" : "Working out a hint…")
                }
                if let d = session.diagnosis { ladder(d) }
            }
            if !learnTask, let status = session.status {
                Label(status, systemImage: session.solved ? "checkmark.seal.fill" : "info.circle")
                    .font(.system(size: 12.5))
                    .foregroundStyle(session.solved ? ZapTheme.aurora : ZapTheme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .frame(width: 420, height: 560, alignment: .top)
        .background(ZapBackground(compact: true))
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(ZapTheme.surfaceStroke, lineWidth: 1))
        .onExitCommand(perform: onClose)
        .onAppear { typing = true }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "bolt.fill").foregroundStyle(ZapTheme.marsGradient)
            Text("Zap").font(.system(size: 15, weight: .bold)).foregroundStyle(ZapTheme.ink)
            Spacer()
            icon(session.speak ? "speaker.wave.2.fill" : "speaker.slash", "Sounds and spoken guidance") { session.speak.toggle() }
            icon("rectangle.stack", "Revision log", action: onRevision)
            icon("gearshape", "Settings", action: onSettings)
            icon("xmark", "Close", action: onClose)
        }
    }

    private var askRow: some View {
        HStack(spacing: 8) {
            TextField("What do you want to learn? (or just press Return)", text: $session.doubt)
                .textFieldStyle(.plain)
                .focused($typing)
                .font(.system(size: 13))
                .foregroundStyle(ZapTheme.ink)
                .padding(10)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                .onSubmit { Task { await session.ask() } }
            icon(session.recording ? "stop.circle.fill" : "mic.fill", session.recording ? "Stop recording" : "Speak your doubt") {
                session.toggleRecording()
            }
            .foregroundStyle(session.recording ? ZapTheme.mars : ZapTheme.ink)
        }
        .disabled(session.busy)
    }

    private var learnRow: some View {
        HStack(spacing: 8) {
            TextField("What do you want to learn to do? e.g. make a folder", text: $guide.goal)
                .textFieldStyle(.plain)
                .focused($typing)
                .font(.system(size: 13))
                .foregroundStyle(ZapTheme.ink)
                .padding(10)
                .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                .onSubmit { Task { await guide.start() } }
            icon(session.recording ? "stop.circle.fill" : "mic.fill", session.recording ? "Stop recording" : "Say the task") {
                session.toggleRecording { [guide] audio in await guide.start(audio: audio) }
            }
            .foregroundStyle(session.recording ? ZapTheme.mars : ZapTheme.ink)
        }
        .disabled(guide.busy)
    }

    @ViewBuilder
    private var taskView: some View {
        if guide.busy { progress(guide.phase == .practice ? "Checking your screen…" : "Finding the next step…") }
        switch guide.phase {
        case .idle:
            Text("Zap boxes each step on your screen and moves on when you click it. Then you do it again on your own.")
                .font(.system(size: 12.5)).foregroundStyle(ZapTheme.inkSoft).fixedSize(horizontal: false, vertical: true)
        case .guiding:
            if let instruction = guide.instruction { card("Step \(guide.steps.count + 1)", instruction) }
            Text("Do it on screen. Zap notices your click or Return. Esc stops.")
                .font(.system(size: 12)).foregroundStyle(ZapTheme.inkFaint)
            HStack {
                Button("Next") { Task { await guide.advance() } }.disabled(guide.busy)
                Button("Stop") { guide.reset() }
            }
        case .finished:
            stepList
            Button("Now you try") { guide.practice() }.buttonStyle(.borderedProminent).tint(ZapTheme.mars)
        case .practice:
            card("Your turn", guide.goal)
            if let hint = guide.hint { card("Hint", hint) }
            HStack {
                Button(guide.hint == nil ? "Hint" : "Still stuck") { Task { await guide.showHint() } }
                Button("I did it") { Task { await guide.checkDone() } }.buttonStyle(.borderedProminent).tint(ZapTheme.mars)
                Button("Stop") { guide.reset() }
            }
            .disabled(guide.busy)
        case .practiceDone:
            Button("Learn another task") { guide.reset(); guide.goal = ""; typing = true }
        }
        if let status = guide.status {
            Label(status, systemImage: guide.passed ? "checkmark.seal.fill" : "info.circle")
                .font(.system(size: 12.5))
                .foregroundStyle(guide.passed ? ZapTheme.aurora : ZapTheme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var stepList: some View {
        ScrollView {
            card("Steps", guide.steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
        }
    }

    @ViewBuilder
    private func ladder(_ d: Diagnosis) -> some View {
        Text(d.topic.uppercased()).font(.system(size: 11, weight: .semibold)).kerning(1).foregroundStyle(ZapTheme.amber)
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    card(d.direct == true ? "Answer" : "Hint", d.nudge)
                    ForEach(session.thread) { turn in
                        VStack(spacing: 10) {
                            card("You", turn.student)
                            card("Tutor", turn.tutor)
                        }
                        .id(turn.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .onChange(of: session.thread.count) {
                if let last = session.thread.last { withAnimation { scroll.scrollTo(last.id, anchor: .top) } }
            }
        }
        if session.busy { progress("Working…") }
        TextField("Chat: ask for the idea or answer, or say “check it”", text: $session.replyText)
            .textFieldStyle(.plain)
            .font(.system(size: 13))
            .foregroundStyle(ZapTheme.ink)
            .padding(10)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            .onSubmit { Task { await session.sendReply() } }
            .disabled(session.busy)
        if session.solved {
            Button("Next doubt") { session.reset(); typing = true }
                .buttonStyle(.borderedProminent).tint(ZapTheme.mars)
        }
    }

    private func card(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(ZapTheme.inkFaint)
            Text(text).font(.system(size: 13)).foregroundStyle(ZapTheme.ink)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 11))
    }

    private func progress(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text).font(.system(size: 12)).foregroundStyle(ZapTheme.inkSoft)
        }
    }

    private func icon(_ name: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: name).font(.system(size: 13)).frame(width: 24, height: 24) }
            .buttonStyle(.plain).foregroundStyle(ZapTheme.inkSoft).help(label).accessibilityLabel(label)
    }
}
