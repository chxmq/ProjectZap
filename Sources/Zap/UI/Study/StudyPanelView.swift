import SwiftUI

struct StudyPanelView: View {
    @ObservedObject var session: StudySession
    @State private var task = ""
    @AppStorage("zap.mode.learnTask") private var learnTask = false
    var onRevision: () -> Void
    var onSettings: () -> Void
    var onClose: () -> Void
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            // Reset only on the learner's own switch; Revision also sets the mode when it starts a practice.
            Picker("Mode", selection: Binding(get: { learnTask }, set: { learnTask = $0; session.reset(); typing = true })) {
                Text("Ask a doubt").tag(false)
                Text("Learn a task").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if learnTask {
                learnRow
                learnHelp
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
        TextField("What do you want to learn to do? e.g. make a new folder", text: $task)
            .textFieldStyle(.plain)
            .focused($typing)
            .font(.system(size: 13))
            .foregroundStyle(ZapTheme.ink)
            .padding(10)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
            .onSubmit {
                let goal = task
                task = ""
                onClose()
                Task { await WayloModule.guide(task: goal) }
            }
    }

    private var learnHelp: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Zap plans the task, then boxes each control on your real screen and moves on when you click it. Each time you repeat a task it helps less: a short cue, then you try first.")
            Text("Or hold the right ⌘ key and say it. Esc stops a guide. Finished tasks come back in Revision.")
                .foregroundStyle(ZapTheme.inkFaint)
        }
        .font(.system(size: 12.5))
        .foregroundStyle(ZapTheme.inkSoft)
        .fixedSize(horizontal: false, vertical: true)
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
