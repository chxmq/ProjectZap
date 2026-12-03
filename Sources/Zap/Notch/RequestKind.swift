import Foundation

/// What the learner typed or said: a question about the screen, or a task to be walked through.
enum RequestKind: Equatable {
    case ask, task

    private static let taskOpeners = [
        "how do i", "how to", "how can i", "how would i", "show me how", "help me", "teach me",
        "guide me", "walk me", "i want to", "i wanna", "i need to", "i'd like to", "let's", "lets",
    ]
    static let actionVerbs: Set<String> = [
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

/// The Done card's title: the plan's own when it has one, else the request tidied into a past-tense
/// line ("I wanna send a photo to Sai on WhatsApp" → "Sent a photo to Sai on WhatsApp").
/// Local and deterministic, so the ending costs no model call.
enum TaskTitle {
    static func make(planTitle: String?, request: String) -> String {
        let given = (planTitle ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return given.isEmpty ? tidy(request) : given
    }

    /// Lead-ins dropped from the front of a request, longest first.
    private static let leadIns: [[String]] = [
        "please", "pls", "hey", "hi", "ok", "okay", "zap", "can you", "could you", "would you", "will you",
        "i wanna", "wanna", "i want to", "i need to", "i'd like to", "i would like to", "help me to", "help me",
        "show me how to", "teach me how to", "teach me to", "guide me to", "how do i", "how can i",
        "how would i", "how to", "let's", "lets", "let me",
    ].map { $0.split(separator: " ").map(String.init) }.sorted { $0.count > $1.count }

    /// Addressed back to the learner: "my wallpaper" → "your wallpaper".
    private static let yours = ["my": "your", "me": "you", "mine": "yours", "myself": "yourself", "i": "you", "i'm": "you're"]

    private static let irregular = [
        "send": "sent", "make": "made", "take": "took", "set": "set", "find": "found", "go": "went",
        "write": "wrote", "shut": "shut", "split": "split", "hide": "hid", "put": "put", "get": "got",
        "buy": "bought", "pay": "paid", "read": "read", "run": "ran", "draw": "drew", "do": "did",
        "give": "gave", "keep": "kept", "cut": "cut", "leave": "left", "build": "built", "choose": "chose",
        "quit": "quit", "see": "saw", "let": "let", "begin": "began", "log": "logged", "pin": "pinned",
        "unpin": "unpinned", "zip": "zipped", "unzip": "unzipped", "crop": "cropped", "stop": "stopped",
        "drop": "dropped", "format": "formatted", "backup": "backed up",
    ]
    private static let regular = RequestKind.actionVerbs.union([
        "check", "edit", "paste", "select", "post", "call", "message", "email", "join", "watch", "fill",
        "pick", "view", "learn", "fix", "clear", "reset", "turn",
    ])

    static func tidy(_ request: String) -> String {
        func key(_ word: String) -> String { word.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        var words = request.split(whereSeparator: \.isWhitespace).map(String.init)
        while let lead = leadIns.first(where: { lead in
            words.count > lead.count && zip(words, lead).allSatisfy { key($0) == $1 }
        }) {
            words.removeFirst(lead.count)
        }
        words = words.map { yours[key($0)] ?? $0 }
        if let first = words.first, let past = pastTense(key(first)) { words[0] = past }
        let line = words.joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: "?!.,;: "))
        guard let head = line.first else { return request.trimmingCharacters(in: .whitespacesAndNewlines) }
        return head.uppercased() + line.dropFirst()
    }

    private static func pastTense(_ verb: String) -> String? {
        if let past = irregular[verb] { return past }
        guard regular.contains(verb) else { return nil }
        if verb.hasSuffix("e") { return verb + "d" }
        if verb.hasSuffix("y"), let before = verb.dropLast().last, !"aeiou".contains(before) { return verb.dropLast() + "ied" }
        return verb + "ed"
    }
}

/// A line Zap used to put in an overhead banner, sorted by how the notch shows it.
enum NotchStatus: Equatable {
    /// The guide's current step, which Zap can't point at: the panel opens so it can be read.
    case step
    /// Zap is busy: a spinner and one word in the compact notch, or the line in the open panel.
    case progress(label: String, text: String)
    /// Something to read: a notice at the top of the open panel.
    case message(String)

    init?(_ text: String, guideRunning: Bool, currentInstruction: String) {
        if guideRunning {
            // Mid-guide the wings carry the progress; only the step itself needs the panel.
            guard text == currentInstruction else { return nil }
            self = .step
            return
        }
        let busy = [("Planning", "Planning"), ("Listening", "Listening"), ("Got it, thinking", "Thinking")]
        if let (_, label) = busy.first(where: { text.hasPrefix($0.0) }) {
            self = .progress(label: label, text: text)
        } else {
            self = .message(text)
        }
    }

    /// Opens the panel until it is seen.
    var needsReading: Bool {
        if case .progress = self { return false }
        return true
    }
}
