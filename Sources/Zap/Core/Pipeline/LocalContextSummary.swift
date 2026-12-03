import Foundation

/// Heuristic, fully offline summarizer used when the cloud LLM is unavailable
/// (no key, quota exhausted, network down, wrong model id, …). The point is
/// to MEAN something — the previous fallback was a giant raw OCR dump with
/// "App: unknown / Window: unknown" at the top, which is worse than nothing
/// when you paste it into another AI tool.
///
/// We mirror the SHAPE of the cloud summary so a downstream model parses
/// either flavor identically:
///
///     Task: <one line>
///     App: <appName> — <window title>
///     On screen:
///     - <up to 5 bullets of high-signal lines pulled from AX/OCR>
///     Voice ask: <verbatim, if present>
///
/// Lines are picked by clearly-defined heuristics so behavior is testable
/// and stable; we never invent words that didn't appear in the inputs.
enum LocalContextSummary {
    static func build(
        voiceTranscript: String,
        appName: String?,
        windowTitle: String?,
        onScreenText: String
    ) -> String {
        var lines: [String] = []

        let task = guessTask(voice: voiceTranscript, app: appName, window: windowTitle)
        if !task.isEmpty {
            lines.append("Task: \(task)")
        }

        let appLine = formatAppLine(app: appName, window: windowTitle)
        if !appLine.isEmpty {
            lines.append("App: \(appLine)")
        }

        let highlights = extractHighlights(from: onScreenText, max: 5)
        if !highlights.isEmpty {
            lines.append("On screen:")
            for h in highlights {
                lines.append("- \(h)")
            }
        }

        let trimmedVoice = voiceTranscript.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedVoice.isEmpty {
            lines.append("Voice ask: \(trimmedVoice)")
        }

        return lines.joined(separator: "\n")
    }

    // MARK: - Heuristics

    private static func guessTask(voice: String, app: String?, window: String?) -> String {
        let v = voice.trimmingCharacters(in: .whitespacesAndNewlines)
        if !v.isEmpty {
            // The voice note IS the task statement most of the time. Trim
            // filler tokens at the head ("uhh", "so", "alright"), cap at
            // 200 chars so a runaway transcript doesn't dominate.
            let cleaned = stripFillerPrefix(v)
            return String(cleaned.prefix(200))
        }
        if let w = window, !w.isEmpty, let a = app, !a.isEmpty {
            return "Working in \(a) — \(w)"
        }
        if let a = app, !a.isEmpty {
            return "Working in \(a)"
        }
        return ""
    }

    private static func formatAppLine(app: String?, window: String?) -> String {
        switch (app, window) {
        case let (a?, w?) where !a.isEmpty && !w.isEmpty:
            return "\(a) — \(w)"
        case let (a?, _) where !a.isEmpty:
            return a
        case let (_, w?) where !w.isEmpty:
            return w
        default:
            return ""
        }
    }

    /// Pulls the most signal-rich lines out of accessibility/OCR text:
    ///   - lines containing "error", "warning", "exception", "failed", "fatal"
    ///   - ALL-CAPS lines (likely titles / button labels)
    ///   - lines with a leading "key: value" structure
    ///   - lines that contain code-shaped identifiers (camelCase / snake_case)
    /// We dedupe, keep insertion order, and cap each at 140 chars.
    private static func extractHighlights(from rawText: String, max: Int) -> [String] {
        let trimmedSource = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSource.isEmpty else { return [] }

        let candidateLines = trimmedSource
            .split(whereSeparator: { $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in
                let n = line.count
                return n >= 4 && n <= 240
            }

        var seen = Set<String>()
        var ranked: [(score: Int, line: String)] = []

        for line in candidateLines {
            let normalized = line.lowercased()
            if seen.contains(normalized) { continue }
            seen.insert(normalized)

            var score = 0
            if hasErrorKeyword(normalized) { score += 8 }
            if hasFailureKeyword(normalized) { score += 4 }
            if isAllCaps(line) { score += 3 }
            if hasKeyValueShape(line) { score += 2 }
            if hasCodeIdentifier(line) { score += 2 }
            if hasNumericRun(line) { score += 1 }

            if score > 0 {
                ranked.append((score, String(line.prefix(140))))
            }
        }

        // Sort by score desc, but keep ties in original order — ranked is
        // already in document order so we use a stable sort.
        ranked.sort { lhs, rhs in lhs.score > rhs.score }
        return Array(ranked.prefix(max).map(\.line))
    }

    private static let fillerPrefixes: [String] = [
        "uhh", "uhm", "um", "uh", "alright", "so", "okay", "ok", "well",
        "hey", "yo", "hi", "hello", "zap", "hey zap", "yo zap",
    ]

    private static func stripFillerPrefix(_ s: String) -> String {
        var current = s
        var changed = true
        // Iteratively peel multiple stacked filler tokens ("uhh, so okay…").
        while changed {
            changed = false
            for filler in fillerPrefixes {
                let lower = current.lowercased()
                if lower.hasPrefix(filler + " ") || lower.hasPrefix(filler + ",") {
                    let cut = current.index(current.startIndex, offsetBy: filler.count)
                    let tail = current[cut...].drop(while: { $0 == "," || $0.isWhitespace })
                    current = String(tail)
                    changed = true
                    break
                }
            }
        }
        return current
    }

    private static func hasErrorKeyword(_ lower: String) -> Bool {
        for kw in ["error", "exception", "fatal", "panic", "traceback", "stacktrace"] {
            if lower.contains(kw) { return true }
        }
        return false
    }

    private static func hasFailureKeyword(_ lower: String) -> Bool {
        for kw in ["warning", "warn:", "failed", "cannot", "denied", "unauthor", "invalid", "missing", "deprecated"] {
            if lower.contains(kw) { return true }
        }
        return false
    }

    private static func isAllCaps(_ line: String) -> Bool {
        let letters = line.filter(\.isLetter)
        guard letters.count >= 4 else { return false }
        return letters.allSatisfy { $0.isUppercase }
    }

    private static func hasKeyValueShape(_ line: String) -> Bool {
        guard let colonIdx = line.firstIndex(of: ":") else { return false }
        let key = line[..<colonIdx].trimmingCharacters(in: .whitespaces)
        let value = line[line.index(after: colonIdx)...].trimmingCharacters(in: .whitespaces)
        return key.count >= 2 && key.count <= 40 && !value.isEmpty
    }

    private static func hasCodeIdentifier(_ line: String) -> Bool {
        // Looks for identifiers like camelCase, snake_case, FilePath/like.this,
        // function calls foo(, member access foo.bar.
        let patterns = [
            "[a-z]+[A-Z][A-Za-z0-9]+",
            "[A-Za-z][A-Za-z0-9]*_[A-Za-z0-9_]+",
            "[A-Za-z_][A-Za-z0-9_]*\\(",
            "[A-Za-z_][A-Za-z0-9_]*\\.[A-Za-z_][A-Za-z0-9_]*",
        ]
        for p in patterns {
            if line.range(of: p, options: .regularExpression) != nil { return true }
        }
        return false
    }

    private static func hasNumericRun(_ line: String) -> Bool {
        line.range(of: "[0-9]{2,}", options: .regularExpression) != nil
    }
}
