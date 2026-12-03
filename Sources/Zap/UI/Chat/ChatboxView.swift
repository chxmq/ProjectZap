import SwiftUI

struct ChatboxView: View {
    @ObservedObject var coordinator: AppCoordinator
    @StateObject private var viewModel = ChatboxViewModel()
    @FocusState private var inputFocused: Bool
    @Namespace private var bottomAnchor

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.12)
            messageArea
            Divider().opacity(0.12)
            inputBar
        }
        .frame(
            minWidth: 380,
            maxWidth: .infinity,
            minHeight: 320,
            maxHeight: .infinity
        )
        .background(ZapBackground())
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(ZapTheme.surfaceStroke, lineWidth: 1)
        )
        .overlay(alignment: .bottomTrailing) {
            ResizeGrip()
                .padding(4)
                .allowsHitTesting(false)
        }
        .shadow(color: .black.opacity(0.45), radius: 16, x: 0, y: 8)
        .padding(6)
        .preferredColorScheme(.dark)
        .onAppear {
            viewModel.coordinator = coordinator
            inputFocused = true
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            chatboxPlanetIcon
            VStack(alignment: .leading, spacing: 1) {
                Text("Zap")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(ZapTheme.ink)
                Text("command · chat · create")
                    .font(.system(size: 10.5))
                    .foregroundStyle(ZapTheme.inkSoft)
            }
            Spacer()
            Button {
                coordinator.openPermissionsWindow()
            } label: {
                Image(systemName: "lock.shield")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ZapTheme.inkSoft)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("Permissions")
            Button {
                coordinator.openSettingsWindow()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ZapTheme.inkSoft)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("Settings")
            Button {
                viewModel.clearMessages()
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(ZapTheme.inkSoft)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("Clear chat")
            Button {
                coordinator.dismissChatbox()
            } label: {
                CloseGlyph()
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var chatboxPlanetIcon: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 1.0, green: 0.96, blue: 0.91),
                            Color(red: 1.0, green: 0.72, blue: 0.51),
                            Color(red: 1.0, green: 0.357, blue: 0.239),
                            Color(red: 0.43, green: 0.11, blue: 0.11),
                        ],
                        center: .init(x: 0.32, y: 0.28),
                        startRadius: 0,
                        endRadius: 18
                    )
                )
                .frame(width: 34, height: 34)
                .overlay(
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color.black.opacity(0.7), Color.clear],
                                center: .init(x: 0.72, y: 0.72),
                                startRadius: 2,
                                endRadius: 18
                            )
                        )
                )
                .overlay(
                    Circle()
                        .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.8)
                )
                .shadow(color: Color(red: 1.0, green: 0.357, blue: 0.239).opacity(0.40), radius: 8, x: 0, y: 2)
                .shadow(color: Color(red: 0.788, green: 0.396, blue: 1.0).opacity(0.15), radius: 14, x: 0, y: 0)
        }
    }

    // MARK: - Message Area

    private var messageArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(viewModel.messages) { message in
                        ChatBubble(message: message)
                    }
                    if viewModel.isProcessing {
                        thinkingIndicator
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("bottom")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: viewModel.messages.count) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
            .onChange(of: viewModel.isProcessing) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) {
                    proxy.scrollTo("bottom", anchor: .bottom)
                }
            }
        }
    }

    private var thinkingIndicator: some View {
        HStack(spacing: 8) {
            ThinkingBars(
                color: ZapTheme.amber,
                barCount: 4,
                barWidth: 2.5,
                spacing: 2.5,
                minHeight: 3,
                maxHeight: 16
            )
            .frame(height: 16)
            Text("thinking…")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(ZapTheme.inkSoft)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(0.03))
        )
    }

    // MARK: - Input Bar

    private var inputBar: some View {
        VStack(spacing: 6) {
            if let err = viewModel.speechError {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundStyle(ZapTheme.amber)
                    Text(err)
                        .font(.system(size: 10))
                        .foregroundStyle(ZapTheme.ink)
                        .lineLimit(1)
                    Spacer()
                }
                .padding(.horizontal, 12)
            }

            HStack(spacing: 8) {
                TextField("Type a command or message…", text: $viewModel.inputText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .foregroundStyle(ZapTheme.ink)
                    .focused($inputFocused)
                    .onSubmit { viewModel.submit() }

                Button {
                    viewModel.toggleListening()
                } label: {
                    ZStack {
                        Circle()
                            .fill(viewModel.isListening
                                ? ZapTheme.mars.opacity(0.2)
                                : Color.white.opacity(0.07))
                            .frame(width: 30, height: 30)
                        if viewModel.isListening {
                            Circle()
                                .strokeBorder(ZapTheme.mars.opacity(0.5), lineWidth: 1)
                                .frame(width: 30, height: 30)
                        }
                        Image(systemName: viewModel.isListening ? "stop.fill" : "mic.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(viewModel.isListening ? ZapTheme.mars : ZapTheme.inkSoft)
                    }
                }
                .buttonStyle(.plain)
                .help(viewModel.isListening ? "Stop listening" : "Start voice input")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .padding(.bottom, 2)
    }

}

// MARK: - Chat Bubble

private struct ChatBubble: View {
    let message: ChatMessage

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if message.role == .user { Spacer(minLength: 60) }

            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 4) {
                if let tag = message.featureTag {
                    featureBadge(tag)
                }

                if message.role == .assistant || message.role == .system {
                    MarkdownText(message.text, font: .system(size: 12.5), color: ZapTheme.ink)
                        .textSelection(.enabled)
                } else {
                    Text(message.text)
                        .font(.system(size: 12.5))
                        .foregroundStyle(ZapTheme.ink)
                        .textSelection(.enabled)
                }

                Text(timeString)
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(ZapTheme.inkFaint)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(bubbleBackground)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            if message.role != .user { Spacer(minLength: 60) }
        }
    }

    @ViewBuilder
    private var bubbleBackground: some View {
        switch message.role {
        case .user:
            LinearGradient(
                colors: [ZapTheme.mars.opacity(0.18), ZapTheme.amber.opacity(0.10)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .assistant:
            Color.white.opacity(0.05)
        case .system:
            LinearGradient(
                colors: [ZapTheme.aurora.opacity(0.10), ZapTheme.plasma.opacity(0.06)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    private func featureBadge(_ tag: ChatFeatureTag) -> some View {
        HStack(spacing: 4) {
            Image(systemName: featureIcon(tag))
                .font(.system(size: 9, weight: .semibold))
            Text(tag.rawValue)
                .font(.system(size: 9, weight: .semibold))
                .tracking(0.5)
        }
        .foregroundStyle(featureColor(tag))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(
            Capsule(style: .continuous)
                .fill(featureColor(tag).opacity(0.12))
        )
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(featureColor(tag).opacity(0.3), lineWidth: 0.5)
        )
    }

    private func featureIcon(_ tag: ChatFeatureTag) -> String {
        switch tag {
        case .guide: return "scope"
        case .ask: return "questionmark.bubble"
        case .liveChat: return "waveform"
        case .capture: return "record.circle"
        case .summarize: return "doc.text.magnifyingglass"
        case .translate: return "globe"
        case .dictate: return "text.cursor"
        case .focus: return "moon.fill"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "gearshape"
        case .permissions: return "lock.shield"
        case .help: return "questionmark.circle"
        }
    }

    private func featureColor(_ tag: ChatFeatureTag) -> Color {
        switch tag {
        case .guide: return ZapTheme.aurora
        case .ask: return ZapTheme.amber
        case .liveChat: return ZapTheme.plasma
        case .capture: return ZapTheme.mars
        case .summarize: return ZapTheme.amber
        case .translate: return ZapTheme.aurora
        case .dictate: return ZapTheme.plasma
        case .focus: return ZapTheme.plasma
        case .history: return ZapTheme.inkSoft
        case .settings: return ZapTheme.inkSoft
        case .permissions: return ZapTheme.amber
        case .help: return ZapTheme.aurora
        }
    }

    private var timeString: String {
        let f = DateFormatter()
        f.dateFormat = "h:mm a"
        return f.string(from: message.timestamp)
    }
}
