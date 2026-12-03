import SwiftUI

/// The stuck log, and "find it again": the saved screen is shown unmarked
/// and the student clicks the faulty part. Checked locally, no AI call.
struct RevisionView: View {
    @ObservedObject var store: DoubtStore
    /// Opens the panel to repeat a learned task on the real screen.
    var onPractice: (Doubt) -> Void = { _ in }
    @State private var selected: UUID?
    @State private var verdict: Bool?

    private var doubt: Doubt? { store.doubts.first { $0.id == selected } }

    var body: some View {
        NavigationSplitView {
            List(selection: $selected) {
                let weak = DoubtStore.weakTopics(store.doubts)
                if !weak.isEmpty {
                    Section("Weak topics") {
                        ForEach(weak, id: \.topic) { w in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(w.topic).font(.headline)
                                Text("Asked \(w.count)× · needed the answer \(w.solutions)×")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section("Doubts") {
                    ForEach(store.doubts) { d in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(d.topic).font(.headline)
                            Text("\(d.steps.map { "Task · \($0.count) steps" } ?? (d.solved ? "Done" : "Open")) · \(d.steps != nil ? "practise on screen" : d.rung >= StudyTutor.Rung.solution.rawValue ? "answer shown" : "hints only") · \(d.due <= Date() ? "due now" : "due \(d.due.formatted(.relative(presentation: .named)))")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .tag(d.id)
                        .contextMenu { Button("Delete", role: .destructive) { store.delete(d) } }
                    }
                }
            }
            .frame(minWidth: 240)
        } detail: {
            if let d = doubt { practice(d) } else {
                Text(store.doubts.isEmpty ? "Your doubts will collect here." : "Pick a doubt to revise it.")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 860, minHeight: 540)
        .onChange(of: selected) { verdict = nil }
    }

    @ViewBuilder
    private func practice(_ d: Doubt) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(d.question).font(.title3.bold())
            Text(d.steps != nil ? "Where does it start? Click the first thing you would click." :
                d.box == nil ? "Answer it in your head, then check against the hint." : "Click the part of this screen the question was about.")
                .foregroundStyle(.secondary)
            if d.steps != nil {
                Button("Practise it on screen") { onPractice(d) }.buttonStyle(.borderedProminent)
            }
            if d.box == nil, verdict == nil {
                HStack {
                    Button("I remembered") { grade(d, true) }
                    Button("Not yet") { grade(d, false) }
                }
            }
            if let image = store.image(for: d), let box = d.box {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit)
                    .overlay(GeometryReader { geo in
                        let target = CGRect(x: box.minX * geo.size.width, y: box.minY * geo.size.height,
                                            width: box.width * geo.size.width, height: box.height * geo.size.height)
                        ZStack(alignment: .topLeading) {
                            Color.clear.contentShape(Rectangle()).onTapGesture { point in
                                guard verdict == nil else { return }
                                grade(d, target.insetBy(dx: -14, dy: -10).contains(point))
                            }
                            if let verdict {
                                RoundedRectangle(cornerRadius: 5).stroke(verdict ? Color.green : Color.orange, lineWidth: 3)
                                    .frame(width: target.width + 10, height: target.height + 8)
                                    .offset(x: target.minX - 5, y: target.minY - 4)
                                    .allowsHitTesting(false)
                            }
                        }
                    })
            }
            if let verdict {
                Text(verdict ? "Got it. Next review is further away." : "It comes back tomorrow.").bold()
                if let steps = d.steps {
                    Text(steps.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
                } else {
                    Text(d.nudge)
                }
                Button("Try again") { self.verdict = nil }
            }
            Spacer()
        }
        .padding()
    }

    private func grade(_ d: Doubt, _ correct: Bool) {
        verdict = correct
        var updated = d
        updated.review(correct: correct)
        store.upsert(updated)
    }
}
