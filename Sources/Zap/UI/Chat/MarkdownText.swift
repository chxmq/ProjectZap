import SwiftUI

/// Renders LLM answers that may sneak in light markdown (`**bold**`,
/// `*italic*`, `` `code` ``, `[link](url)`, ATX headings, `*`/`-` bullets)
/// without leaving the literal `*` / `#` glyphs visible.
///
/// SwiftUI's `Text` shows raw markdown source; the system prompts ask the
/// model to avoid markdown but cloud providers occasionally still emit it.
/// This view is the safety net so users never see stray asterisks.
///
/// Strategy:
/// 1. Pre-process line-level markdown that `AttributedString` can't lay
///    out structurally: ATX headings (`# Foo` → `**Foo**`), and `*`/`-`
///    bullets at line start (→ `•`).
/// 2. Parse the result with `AttributedString(markdown:options:)` in
///    `inlineOnlyPreservingWhitespace` mode so blank lines/paragraph
///    breaks survive while inline `**bold**` / `*italic*` / `` `code` ``
///    become real attributes (no asterisks rendered).
/// 3. If parsing fails for any reason, fall back to the cleaned plain
///    string so we never re-show the raw markdown to the user.
struct MarkdownText: View {
    let text: String
    var font: Font = .system(size: 13)
    var color: Color = ZapTheme.ink

    init(_ text: String, font: Font = .system(size: 13), color: Color = ZapTheme.ink) {
        self.text = text
        self.font = font
        self.color = color
    }

    var body: some View {
        Text(rendered)
            .font(font)
            .foregroundStyle(color)
    }

    private var rendered: AttributedString {
        let cleaned = Self.preprocess(text)
        if let attributed = try? AttributedString(
            markdown: cleaned,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            return attributed
        }
        return AttributedString(cleaned)
    }

    /// Flatten line-level markdown that `Text` can't structurally render
    /// so the inline-only parser doesn't leave the source glyphs behind.
    private static func preprocess(_ raw: String) -> String {
        raw
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(transformLine)
            .joined(separator: "\n")
    }

    private static func transformLine(_ line: Substring) -> String {
        let leading = line.prefix(while: { $0 == " " })
        let body = line.dropFirst(leading.count)

        // ATX heading → bold inline (drops 1-6 leading '#' and the space).
        if body.first == "#" {
            let hashes = body.prefix(while: { $0 == "#" })
            if (1 ... 6).contains(hashes.count) {
                let afterHashes = body.dropFirst(hashes.count)
                if afterHashes.first == " " || afterHashes.isEmpty {
                    let title = afterHashes.drop(while: { $0 == " " })
                    if title.isEmpty { return String(line) }
                    return "\(leading)**\(title)**"
                }
            }
        }

        // Unordered list bullet → typographic bullet so a stray "* " at
        // the start of a line never renders as a literal asterisk.
        if body.hasPrefix("* ") || body.hasPrefix("- ") || body.hasPrefix("+ ") {
            let item = body.dropFirst(2)
            return "\(leading)•  \(item)"
        }

        return String(line)
    }
}
