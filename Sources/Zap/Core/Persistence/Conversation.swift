import Foundation

/// What kind of interaction a conversation represents. Lets the History UI
/// group/filter sessions and pick the right icon + accent color, without the
/// individual call sites having to invent their own taxonomy.
enum ConversationKind: String, Codable, CaseIterable, Identifiable {
    case live      // Voice Live: continuous turn-by-turn voice conversation
    case ask       // Ask popover: single-shot Q+A about the screen
    case context   // Capture Context: voice + screen → clipboard bundle
    case liveGuide // On-screen guide: Gemini highlights the next control to click

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .live: "Live"
        case .ask: "Ask"
        case .context: "Capture"
        case .liveGuide: "Live Guide"
        }
    }
}

/// A single back-and-forth inside a conversation. Each turn captures both
/// what the user said/typed AND what Zap answered, plus a timestamp and the
/// app/window the user was in when it happened — so reading history later
/// you don't just see "you said X" with zero anchor for what screen you
/// were looking at.
struct ConversationTurn: Codable, Identifiable {
    var id: UUID
    var timestamp: Date
    var userText: String
    var assistantText: String
    var appName: String?
    var windowTitle: String?

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        userText: String,
        assistantText: String,
        appName: String? = nil,
        windowTitle: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.userText = userText
        self.assistantText = assistantText
        self.appName = appName
        self.windowTitle = windowTitle
    }
}

/// One conversation = one Live session, one Ask, or one Capture. Stored
/// flat to disk as JSON; the `endedAt` field lets the UI show "5 minutes
/// ago" / duration / status indicators without re-deriving from turns.
struct Conversation: Codable, Identifiable {
    var id: UUID
    var kind: ConversationKind
    var startedAt: Date
    var endedAt: Date
    var turns: [ConversationTurn]
    /// Provider used for THIS conversation (e.g. "Google Gemini",
    /// "OpenAI"), captured at session start so renaming providers later
    /// doesn't rewrite history.
    var provider: String?
    /// Free-form title — generated from the first user turn for Live/Ask,
    /// or from the captured app/window for Context.
    var title: String

    init(
        id: UUID = UUID(),
        kind: ConversationKind,
        startedAt: Date = Date(),
        endedAt: Date = Date(),
        turns: [ConversationTurn] = [],
        provider: String? = nil,
        title: String = ""
    ) {
        self.id = id
        self.kind = kind
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.turns = turns
        self.provider = provider
        self.title = title
    }
}
