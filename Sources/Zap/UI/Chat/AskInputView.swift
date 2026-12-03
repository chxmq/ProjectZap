import SwiftUI

struct AskInputView: View {
    @ObservedObject var coordinator: AppCoordinator
    @State private var question = ""
    @State private var answer = ""
    @State private var isLoading = false
    @State private var errorText: String?
    @State private var runGeneration = 0
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            inputBar
            if isLoading {
                Divider().opacity(0.12)
                loadingArea
            } else if !answer.isEmpty || errorText != nil {
                Divider().opacity(0.12)
                resultArea
            }
        }
        // The whole Ask panel is now user-resizable from any edge — see
        // FloatingPanel.resizeStorageKey wiring in AppCoordinator. We
        // expand to whatever size the user has dragged to instead of
        // hard-pinning at 540pt wide.
        .frame(
            minWidth: 360,
            maxWidth: .infinity,
            minHeight: 100,
            maxHeight: .infinity
        )
        .background(ZapBackground())
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(ZapTheme.surfaceStroke, lineWidth: 1)
        )
        .overlay(alignment: .bottomTrailing) {
            // Visual hint that the panel has a drag-to-resize edge.
            ResizeGrip()
                .padding(4)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.40), radius: 14, x: 0, y: 6)
        .padding(6)
        .preferredColorScheme(.dark)
        .onAppear { fieldFocused = true }
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZapWordmark(size: .medium)
            Text("· ask anything")
                .font(.system(size: 12, weight: .regular, design: .serif))
                .italic()
                .foregroundStyle(ZapTheme.inkSoft)
            Spacer()
            Button {
                coordinator.dismissAsk()
            } label: {
                CloseGlyph()
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    private var inputBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 13))
                .foregroundStyle(ZapTheme.amber)
            TextField("What do you need help with on this screen?", text: $question)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5))
                .foregroundStyle(ZapTheme.ink)
                .focused($fieldFocused)
                .onSubmit { run() }
            if isLoading {
                ProgressView().controlSize(.small)
            } else {
                Button(action: run) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? ZapTheme.inkFaint
                            : ZapTheme.mars)
                }
                .buttonStyle(.plain)
                .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.white.opacity(0.04))
    }

    private var resultArea: some View {
        VStack(spacing: 0) {
            if let errorText {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(ZapTheme.mars)
                        Text("Ask failed")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ZapTheme.mars)
                        Spacer()
                    }
                    ScrollView {
                        Text(errorText)
                            .font(.system(size: 12))
                            .foregroundStyle(ZapTheme.ink)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 160)

                    HStack(spacing: 8) {
                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(errorText, forType: .string)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "doc.on.doc")
                                Text("Copy error")
                            }
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(ZapTheme.inkSoft)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(Color.white.opacity(0.06))
                            )
                        }
                        .buttonStyle(.plain)

                        if errorText.localizedCaseInsensitiveContains("api key") {
                            Button {
                                coordinator.openSettingsWindow()
                            } label: {
                                Text("Open Settings")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(Color(red: 0.1, green: 0.05, blue: 0.06))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(ZapTheme.marsGradient)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                }
                .padding(14)
                .background(ZapTheme.mars.opacity(0.07))
                .overlay(Rectangle().fill(ZapTheme.mars.opacity(0.25)).frame(height: 1), alignment: .top)
            } else {
                // Fills whatever vertical space the panel has been
                // resized to — drag any edge of the panel to make the
                // answer area bigger / smaller.
                ScrollView {
                    MarkdownText(answer, font: .system(size: 13), color: ZapTheme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                HStack {
                    Spacer()
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(answer, forType: .string)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.on.doc")
                            Text("Copy")
                        }
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ZapTheme.inkSoft)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.white.opacity(0.06))
                        )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    private var loadingArea: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(spacing: 12) {
                ThinkingBars(
                    color: ZapTheme.amber,
                    barCount: 5,
                    barWidth: 3,
                    spacing: 3,
                    minHeight: 4,
                    maxHeight: 22
                )
                .frame(height: 22)
                Text("Analyzing screen…")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(ZapTheme.inkSoft)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 20)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ZapTheme.amber.opacity(0.04))
    }

    private func run() {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        runGeneration &+= 1
        let generation = runGeneration
        isLoading = true
        errorText = nil
        Task {
            do {
                let result = try await coordinator.runStandaloneAsk(question: trimmed)
                await MainActor.run {
                    guard generation == runGeneration else { return }
                    answer = result
                    isLoading = false
                }
            } catch {
                await MainActor.run {
                    guard generation == runGeneration else { return }
                    errorText = "Failed: \(error.localizedDescription)"
                    answer = ""
                    isLoading = false
                }
            }
        }
    }
}
