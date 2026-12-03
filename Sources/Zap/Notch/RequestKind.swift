import Foundation

/// What the learner typed or said: a question about the screen, or a task to be walked through.
enum RequestKind: Equatable {
    case ask, task

    private static let taskOpeners = [
        "how do i", "how to", "how can i", "how would i", "show me how", "help me", "teach me",
        "guide me", "walk me", "i want to", "i need to", "i'd like to", "let's", "lets",
    ]
    private static let actionVerbs: Set<String> = [
        "open", "make", "create", "add", "change", "set", "turn", "send", "delete", "remove", "rename",
        "move", "copy", "save", "install", "uninstall", "take", "start", "share", "attach", "connect",
        "enable", "disable", "switch", "empty", "sort", "insert", "format", "bold", "print", "export",
        "upload", "download", "close", "quit", "type", "write", "record", "mute", "unmute", "play",
        "pause", "resize", "zoom", "go", "navigate", "sign", "log", "reply", "forward", "schedule",
        "book", "pin", "unpin", "duplicate", "merge", "split", "crop", "rotate", "compress", "unzip",
        "zip", "backup", "update", "restart", "shut", "lock", "find", "search", "show", "hide",
    ]
    private static let askOpeners: Set<String> = [
        "what", "what's", "whats", "why", "who", "whom", "whose", "when", "which", "where", "is", "are",
        "was", "were", "does", "do", "did", "explain", "define", "meaning", "summarise", "summarize",
        "translate", "tell", "should", "could", "would", "will", "am",
    ]

    /// Cheap and local, so routing costs nothing; an ambiguous line goes to ask, whose answer offers a walkthrough.
    static func classify(_ text: String) -> RequestKind {
        let lower = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let words = lower.split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init)
        guard let first = words.first else { return .ask }
        // "Can you open…", "please add…": skip the politeness before deciding.
        let polite: Set<String> = ["please", "pls", "can", "could", "would", "will", "you", "zap", "hey", "ok", "okay"]
        let content = words.drop(while: { polite.contains($0) })
        if taskOpeners.contains(where: { lower.hasPrefix($0) }) { return .task }
        if let verb = content.first, actionVerbs.contains(verb), !(askOpeners.contains(first) && !polite.contains(first)) {
            return .task
        }
        return .ask
    }
}
