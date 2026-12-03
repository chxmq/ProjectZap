import AppKit
import SwiftUI

/// History tab in the Settings window. Two-pane layout: master list of past
/// Live / Ask / Capture conversations on the left, full transcript of the
/// selected one on the right. Lets the user copy individual turns or the
/// whole conversation, and delete entries.
struct HistorySection: View {
    @ObservedObject private var store = ConversationStore.shared
    @State private var query = ""
    @State private var selectedID: UUID?
    @State private var kindFilter: KindFilter = .all

    enum KindFilter: String, CaseIterable, Identifiable {
        case all, live, ask, context, liveGuide
        var id: String { rawValue }

        var label: String {
            switch self {
            case .all: "All"
            case .live: "Live"
            case .ask: "Ask"
            case .context: "Capture"
            case .liveGuide: "Live Guide"
            }
        }

        func matches(_ kind: ConversationKind) -> Bool {
            switch self {
            case .all: return true
            case .live: return kind == .live
            case .ask: return kind == .ask
            case .context: return kind == .context
            case .liveGuide: return kind == .liveGuide
            }
        }
    }

    private var filtered: [Conversation] {
        store.conversations.filter { convo in
            guard kindFilter.matches(convo.kind) else { return false }
            let q = query.trimmingCharacters(in: .whitespaces).lowercased()
            if q.isEmpty { return true }
            if convo.title.lowercased().contains(q) { return true }
            if convo.appName?.lowercased().contains(q) == true { return true }
            for turn in convo.turns {
                if turn.userText.lowercased().contains(q) { return true }
                if turn.assistantText.lowercased().contains(q) { return true }
            }
            return false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HistoryHeader(
                count: store.conversations.count,
                onClearAll: { store.clearAll() }
            )

            HStack(spacing: 8) {
                ForEach(KindFilter.allCases) { f in
                    FilterPill(
                        label: f.label,
                        isSelected: kindFilter == f,
                        onTap: { kindFilter = f }
                    )
                }
                Spacer()
                searchField
            }

            if filtered.isEmpty {
                emptyState
            } else {
                HStack(alignment: .top, spacing: 14) {
                    list
                        .frame(maxWidth: 280, maxHeight: .infinity, alignment: .top)
                    detail
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .onAppear {
            if selectedID == nil { selectedID = filtered.first?.id }
        }
    }

    // MARK: - Search

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(ZapTheme.inkFaint)
            TextField("Search transcript", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(ZapTheme.ink)
                .frame(width: 220)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 28))
                .foregroundStyle(ZapTheme.amber)
            Text(store.conversations.isEmpty ? "No history yet" : "No matches")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ZapTheme.ink)
            Text(store.conversations.isEmpty
                ? "Capture Context, Ask, or Live sessions are saved here automatically."
                : "Try a different search or filter.")
                .font(.system(size: 12))
                .foregroundStyle(ZapTheme.inkSoft)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.03))
        )
    }

    // MARK: - List pane

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(filtered) { convo in
                    HistoryRow(
                        conversation: convo,
                        isSelected: selectedID == convo.id,
                        onTap: { selectedID = convo.id },
                        onDelete: {
                            store.delete(convo.id)
                            if selectedID == convo.id { selectedID = nil }
                        }
                    )
                }
            }
            .padding(4)
        }
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(ZapTheme.surfaceStroke, lineWidth: 1)
        )
    }

    // MARK: - Detail pane

    @ViewBuilder
    private var detail: some View {
        if let id = selectedID, let convo = filtered.first(where: { $0.id == id }) {
            HistoryDetail(conversation: convo)
        } else if let first = filtered.first {
            HistoryDetail(conversation: first)
                .onAppear { selectedID = first.id }
        } else {
            EmptyView()
        }
    }
}

// MARK: - Header

private struct HistoryHeader: View {
    let count: Int
    let onClearAll: () -> Void
    @State private var confirming = false

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 6) {
                Text("HISTORY")
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(2)
                    .foregroundStyle(ZapTheme.inkFaint)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("Everything Zap")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(ZapTheme.ink)
                    Text("remembered.")
                        .font(.system(size: 22, weight: .regular, design: .serif))
                        .italic()
                        .foregroundStyle(ZapTheme.amber)
                }
                Text("\(count) past session\(count == 1 ? "" : "s") stored locally on this Mac. Nothing leaves the device.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(ZapTheme.inkSoft)
            }
            Spacer()
            if count > 0 {
                Button(role: .destructive) {
                    confirming = true
                } label: {
                    Text("Clear all")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(ZapTheme.mars.opacity(0.18))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(ZapTheme.mars.opacity(0.45), lineWidth: 1)
                        )
                        .foregroundStyle(ZapTheme.mars)
                }
                .buttonStyle(.plain)
                .alert("Clear all history?", isPresented: $confirming) {
                    Button("Cancel", role: .cancel) {}
                    Button("Clear", role: .destructive) { onClearAll() }
                } message: {
                    Text("This permanently deletes every saved Live, Ask, and Capture session. Cannot be undone.")
                }
            }
        }
    }
}

// MARK: - List row

private struct HistoryRow: View {
    let conversation: Conversation
    let isSelected: Bool
    let onTap: () -> Void
    let onDelete: () -> Void
    @State private var isHovering = false

    private var preview: String {
        if let first = conversation.turns.first {
            return first.userText.replacingOccurrences(of: "\n", with: " ")
        }
        return ""
    }

    private var kindAccent: Color {
        switch conversation.kind {
        case .live: ZapTheme.plasma
        case .ask: ZapTheme.amber
        case .context: ZapTheme.mars
        case .liveGuide: ZapTheme.aurora
        }
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Capsule()
                        .fill(kindAccent.opacity(0.30))
                        .overlay(Capsule().strokeBorder(kindAccent.opacity(0.6), lineWidth: 1))
                        .frame(width: 36, height: 14)
                        .overlay(
                            Text(conversation.kind.displayName.uppercased())
                                .font(.system(size: 8, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(kindAccent)
                        )
                    Spacer()
                    Text(relativeDate(conversation.startedAt))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(ZapTheme.inkFaint)
                }
                Text(conversation.title.isEmpty ? "(untitled)" : conversation.title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(ZapTheme.ink)
                    .lineLimit(2)
                if !preview.isEmpty, preview != conversation.title {
                    Text(preview)
                        .font(.system(size: 11))
                        .foregroundStyle(ZapTheme.inkSoft)
                        .lineLimit(2)
                }
                HStack(spacing: 6) {
                    Text("\(conversation.turns.count) turn\(conversation.turns.count == 1 ? "" : "s")")
                        .font(.system(size: 10))
                        .foregroundStyle(ZapTheme.inkFaint)
                    if let provider = conversation.provider {
                        Text("·")
                            .font(.system(size: 10))
                            .foregroundStyle(ZapTheme.inkFaint)
                        Text(provider)
                            .font(.system(size: 10))
                            .foregroundStyle(ZapTheme.inkFaint)
                    }
                    Spacer()
                    if isHovering {
                        Button(action: onDelete) {
                            Image(systemName: "trash")
                                .font(.system(size: 10))
                                .foregroundStyle(ZapTheme.inkFaint)
                        }
                        .buttonStyle(.plain)
                        .help("Delete this conversation")
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(0.10) : (isHovering ? Color.white.opacity(0.05) : .clear))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? kindAccent.opacity(0.5) : .clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

// MARK: - Detail

private struct HistoryDetail: View {
    let conversation: Conversation

    private var dateFormatter: DateFormatter {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text(conversation.title.isEmpty ? "(untitled)" : conversation.title)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(ZapTheme.ink)
                    .textSelection(.enabled)
                HStack(spacing: 8) {
                    Text(conversation.kind.displayName)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            Capsule().fill(Color.white.opacity(0.08))
                        )
                        .foregroundStyle(ZapTheme.inkSoft)
                    Text(dateFormatter.string(from: conversation.startedAt))
                        .font(.system(size: 11))
                        .foregroundStyle(ZapTheme.inkSoft)
                    if let provider = conversation.provider {
                        Text("·")
                            .font(.system(size: 11))
                            .foregroundStyle(ZapTheme.inkFaint)
                        Text(provider)
                            .font(.system(size: 11))
                            .foregroundStyle(ZapTheme.inkSoft)
                    }
                    Spacer()
                    Button(action: copyAll) {
                        Label("Copy all", systemImage: "doc.on.doc")
                            .font(.system(size: 11))
                            .foregroundStyle(ZapTheme.inkSoft)
                    }
                    .buttonStyle(.plain)
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(conversation.turns) { turn in
                        TurnRow(turn: turn)
                    }
                }
                .padding(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(ZapTheme.surfaceStroke, lineWidth: 1)
        )
    }

    private func copyAll() {
        var text = "# \(conversation.title)\n"
        text += "\(conversation.kind.displayName) — \(dateFormatter.string(from: conversation.startedAt))\n\n"
        for (i, turn) in conversation.turns.enumerated() {
            text += "## Turn \(i + 1)\n"
            text += "**You:** \(turn.userText)\n\n"
            text += "**Zap:** \(turn.assistantText)\n\n"
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

private struct TurnRow: View {
    let turn: ConversationTurn

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            sideBlock(label: "YOU", text: turn.userText, color: ZapTheme.inkSoft)
            sideBlock(label: "ZAP", text: turn.assistantText, color: ZapTheme.amber)
            if let app = turn.appName, !app.isEmpty {
                Text("In \(app)\(turn.windowTitle.map { " — \($0)" } ?? "")")
                    .font(.system(size: 10))
                    .foregroundStyle(ZapTheme.inkFaint)
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.04))
        )
    }

    private func sideBlock(label: String, text: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 9, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(color)
            Text(text)
                .font(.system(size: 12.5))
                .foregroundStyle(ZapTheme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Helpers

private struct FilterPill: View {
    let label: String
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isSelected ? Color(red: 0.1, green: 0.05, blue: 0.06) : ZapTheme.inkSoft)
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(isSelected ? ZapTheme.marsGradient : Color.white.opacity(0.04).asGradient)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(isSelected ? .clear : Color.white.opacity(0.12), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

private extension Color {
    var asGradient: LinearGradient {
        LinearGradient(colors: [self, self], startPoint: .leading, endPoint: .trailing)
    }
}

private extension Conversation {
    var appName: String? { turns.first?.appName }
}

private func relativeDate(_ date: Date) -> String {
    let formatter = RelativeDateTimeFormatter()
    formatter.unitsStyle = .abbreviated
    return formatter.localizedString(for: date, relativeTo: Date())
}
