import Foundation

/// Persists every Live / Ask / Capture interaction as a JSON file in the
/// app's Application Support directory so the user can browse them later
/// from the History panel.
///
/// Design choices:
/// - **One file**, not one-file-per-conversation, because total volume is
///   tiny (each turn is a few hundred bytes) and a single atomic write is
///   simpler + crash-safe enough for our needs.
/// - **Always write through `Data.write(_:options: .atomic)`** so a power
///   loss during write can't corrupt the file — at worst the previous
///   snapshot is preserved.
/// - Capped at `Self.maxConversations` most-recent entries; older ones
///   are silently dropped on save. This keeps the file from growing
///   unbounded for users who use Live every day.
@MainActor
final class ConversationStore: ObservableObject {
    static let shared = ConversationStore()

    @Published private(set) var conversations: [Conversation] = []

    /// True while **Voice Live** holds the exclusive "active" slot — i.e. a
    /// Live session called `beginConversation(..., claimActiveSlot: true)`.
    /// Standalone Capture / Ask use explicit ids only (`claimActiveSlot: false`)
    /// so they never stomp Live's history or confuse `ContextPipeline.ask`'s
    /// duplicate-recording guard.
    var hasActiveConversation: Bool { activeID != nil }

    /// We keep the most recent N conversations and drop the rest on save.
    /// 500 is generous (months of regular use) but bounded.
    static let maxConversations = 500

    private let fileURL: URL
    private let queue = DispatchQueue(label: "zap.conversation-store.io", qos: .utility)
    /// Only **Live** claims this slot. Capture/Ask pass `claimActiveSlot: false`
    /// so concurrent Capture never clears or replaces Live's active session.
    private var activeID: UUID?

    private init() {
        let support = (try? FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )) ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = support.appendingPathComponent("Zap", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("conversations.json")
        load()
    }

    // MARK: - Public API used by sessions

    /// Begin a new conversation and return its id.
    /// - Parameter claimActiveSlot: Pass `true` only for Voice Live so
    ///   `hasActiveConversation` reflects an in-flight Live session. Capture
    ///   and Ask should pass `false` and use `finishConversation(id:)`.
    @discardableResult
    func beginConversation(
        kind: ConversationKind,
        provider: String?,
        title: String = "",
        claimActiveSlot: Bool = false
    ) -> UUID {
        let convo = Conversation(
            kind: kind,
            startedAt: Date(),
            endedAt: Date(),
            turns: [],
            provider: provider,
            title: title
        )
        conversations.insert(convo, at: 0)
        if claimActiveSlot {
            activeID = convo.id
        }
        scheduleSave()
        return convo.id
    }

    /// Append a turn to the in-flight conversation (or to a specific id if
    /// the session passes one explicitly). Title is derived from the first
    /// user turn if it hasn't been set yet.
    func appendTurn(
        to id: UUID? = nil,
        userText: String,
        assistantText: String,
        appName: String?,
        windowTitle: String?
    ) {
        let target = id ?? activeID
        guard let target, let idx = conversations.firstIndex(where: { $0.id == target }) else { return }

        let turn = ConversationTurn(
            userText: userText,
            assistantText: assistantText,
            appName: appName,
            windowTitle: windowTitle
        )
        conversations[idx].turns.append(turn)
        conversations[idx].endedAt = Date()
        if conversations[idx].title.isEmpty {
            conversations[idx].title = Self.deriveTitle(
                kind: conversations[idx].kind,
                firstUser: userText,
                appName: appName,
                windowTitle: windowTitle
            )
        }
        scheduleSave()
    }

    /// Finalize a conversation by id. Drops it only if it still has zero
    /// turns; clears `activeID` when it matches (Live teardown).
    func finishConversation(id: UUID) {
        if let idx = conversations.firstIndex(where: { $0.id == id }),
           conversations[idx].turns.isEmpty
        {
            conversations.remove(at: idx)
        }
        if activeID == id { activeID = nil }
        scheduleSave()
    }

    func delete(_ id: UUID) {
        conversations.removeAll { $0.id == id }
        if activeID == id { activeID = nil }
        scheduleSave()
    }

    func conversation(id: UUID) -> Conversation? {
        conversations.first { $0.id == id }
    }

    func clearAll() {
        conversations.removeAll()
        activeID = nil
        scheduleSave()
    }

    // MARK: - Title derivation

    private static func deriveTitle(kind: ConversationKind, firstUser: String, appName: String?, windowTitle: String?) -> String {
        let trimmedUser = firstUser.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .live, .ask, .liveGuide:
            if !trimmedUser.isEmpty {
                return String(trimmedUser.prefix(80))
            }
            if let app = appName, !app.isEmpty {
                return "Question about \(app)"
            }
            return kind.displayName
        case .context:
            if let w = windowTitle, !w.isEmpty {
                return "Captured \(w)"
            }
            if let a = appName, !a.isEmpty {
                return "Captured \(a)"
            }
            return "Capture"
        }
    }

    // MARK: - Disk IO

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([Conversation].self, from: data) {
            conversations = decoded
        }
    }

    /// Snapshot the current conversation list and write it on a background
    /// queue. Multiple rapid edits coalesce because we capture the array by
    /// value at scheduling time and overwrite on disk; if 5 saves are
    /// queued in 50ms, the last one wins.
    private func scheduleSave() {
        // We only mutate `conversations` (and therefore fan out a SwiftUI
        // invalidation through `@Published`) when we're actually over
        // the cap. The previous unconditional trim caused an extra
        // re-render on every save even when nothing was dropped.
        if conversations.count > Self.maxConversations {
            conversations = Array(conversations.prefix(Self.maxConversations))
        }
        let snapshot = conversations
        let url = fileURL
        queue.async {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            guard let data = try? encoder.encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
