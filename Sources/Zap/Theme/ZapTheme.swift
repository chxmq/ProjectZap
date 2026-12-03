import SwiftUI

/// Zap's look: warm off-white ink on deep cosmic plum, Mars and amber for action,
/// plasma for questions, aurora for done.
enum ZapTheme {
    // Ink (text) - warm off-white from the landing page
    static let ink = Color(red: 0.953, green: 0.933, blue: 0.898)
    static let inkSoft = Color(red: 0.953, green: 0.933, blue: 0.898).opacity(0.72)
    static let inkFaint = Color(red: 0.953, green: 0.933, blue: 0.898).opacity(0.45)

    // Surface
    static let surface0 = Color(red: 0.024, green: 0.012, blue: 0.035) // #060309
    static let surface1 = Color(red: 0.039, green: 0.024, blue: 0.071) // #0a0612

    // Accents
    static let mars = Color(red: 1.0, green: 0.357, blue: 0.239)       // #ff5b3d
    static let amber = Color(red: 1.0, green: 0.643, blue: 0.369)      // #ffa45e
    static let plasma = Color(red: 0.788, green: 0.396, blue: 1.0)     // #c965ff
    static let aurora = Color(red: 0.431, green: 0.906, blue: 0.718)   // #6ee7b7
    /// Label colour on Mars and amber fills (white is too faint there).
    static let onMars = Color(red: 0.102, green: 0.051, blue: 0.059)   // #1a0d0f

    // Convenience gradients
    static let marsGradient = LinearGradient(
        colors: [amber, mars],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let surfaceStroke = LinearGradient(
        colors: [Color.white.opacity(0.16), Color.white.opacity(0.04)],
        startPoint: .top,
        endPoint: .bottom
    )
}

/// Cinematic dark background with a warm orange/plasma glow ring at the top
/// and deep cosmic base — distilled version of the landing page's planet glow.
struct ZapBackground: View {
    var compact: Bool = false

    var body: some View {
        ZStack {
            // Deep base
            LinearGradient(
                colors: [ZapTheme.surface1, ZapTheme.surface0],
                startPoint: .top,
                endPoint: .bottom
            )

            // Mars halo (top-right)
            RadialGradient(
                colors: [
                    ZapTheme.mars.opacity(compact ? 0.28 : 0.34),
                    ZapTheme.mars.opacity(0.0),
                ],
                center: .init(x: 0.85, y: -0.05),
                startRadius: 4,
                endRadius: compact ? 220 : 380
            )

            // Plasma glow (bottom-left)
            RadialGradient(
                colors: [
                    ZapTheme.plasma.opacity(compact ? 0.20 : 0.22),
                    ZapTheme.plasma.opacity(0.0),
                ],
                center: .init(x: 0.05, y: 1.05),
                startRadius: 4,
                endRadius: compact ? 200 : 360
            )

            // Subtle top-edge highlight to make borders read
            LinearGradient(
                colors: [Color.white.opacity(0.05), .clear],
                startPoint: .top,
                endPoint: .center
            )
        }
    }
}
