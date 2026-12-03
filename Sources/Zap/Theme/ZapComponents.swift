import SwiftUI

// Shared pieces of Zap's look: the bolt wordmark, button feedback and hotkey chips.

// Custom-drawn lightning bolt + "Zap" wordmark, plays on the brand name.
// The bolt uses a warm amber-to-Mars gradient with a soft Mars-colored glow.
// Used by the notch pill, Settings and the guide overlay.

struct ZapWordmark: View {
    enum Size {
        case small, medium

        var fontSize: CGFloat {
            switch self {
            case .small: 14
            case .medium: 17
            }
        }

        var boltWidth: CGFloat {
            switch self {
            case .small: 9
            case .medium: 11
            }
        }

        var boltHeight: CGFloat {
            switch self {
            case .small: 14
            case .medium: 17
            }
        }

        var spacing: CGFloat {
            switch self {
            case .small: 4
            case .medium: 5
            }
        }

        var glowRadius: CGFloat {
            switch self {
            case .small: 4
            case .medium: 5
            }
        }
    }

    let size: Size
    var showsText: Bool = true

    var body: some View {
        HStack(spacing: size.spacing) {
            LightningBoltShape()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 1.00, green: 0.82, blue: 0.54),
                            ZapTheme.mars,
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: size.boltWidth, height: size.boltHeight)
                .shadow(color: ZapTheme.mars.opacity(0.5), radius: size.glowRadius, x: 0, y: 1)
            if showsText {
                Text("Zap")
                    .font(.system(size: size.fontSize, weight: .bold))
                    .tracking(-0.3)
                    .foregroundStyle(ZapTheme.ink)
            }
        }
    }
}

struct LightningBoltShape: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            let w = rect.width
            let h = rect.height
            p.move(to: CGPoint(x: w * 0.62, y: 0))
            p.addLine(to: CGPoint(x: 0, y: h * 0.58))
            p.addLine(to: CGPoint(x: w * 0.38, y: h * 0.58))
            p.addLine(to: CGPoint(x: w * 0.20, y: h))
            p.addLine(to: CGPoint(x: w, y: h * 0.42))
            p.addLine(to: CGPoint(x: w * 0.62, y: h * 0.42))
            p.addLine(to: CGPoint(x: w * 0.78, y: 0))
            p.closeSubpath()
        }
    }
}

// MARK: - Button feedback

extension Animation {
    /// Hover in and out.
    static let zapHover = Animation.easeOut(duration: 0.13)
    /// Status text, state swaps and tab changes.
    static let zapFade = Animation.easeOut(duration: 0.2)
}

/// Every Zap button's feel: hover brightens, press dips to 0.97 and springs back, disabled fades.
/// With Reduce Motion on, a press dims instead of shrinking.
struct ZapButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ZapButtonFeedback(pressed: configuration.isPressed) { configuration.label }
    }
}

/// The feedback itself, apart from the style so tests can render a forced hover or press.
struct ZapButtonFeedback<Label: View>: View {
    @State var hovering = false
    let pressed: Bool
    @ViewBuilder let label: () -> Label
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let lit = hovering && enabled
        let down = pressed && enabled
        label()
            // The label's own light added back onto it, so fills, strokes, text and glow brighten together
            // whatever the button's shape.
            .overlay {
                label()
                    .compositingGroup()
                    .opacity(lit ? 0.25 : 0)
                    .blendMode(.plusLighter)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .scaleEffect(down && !reduceMotion ? 0.97 : 1)
            // Disabled at half, as `.plain` drew it, now eased in and out.
            .opacity(enabled ? (down && reduceMotion ? 0.75 : 1) : 0.5)
            .animation(.zapHover, value: lit)
            .animation(reduceMotion ? .zapHover : down ? .snappy(duration: 0.16) : .smooth(duration: 0.26), value: down)
            .animation(.zapFade, value: enabled)
            .onHover { hovering = $0 }
    }
}

// MARK: - Hotkey chip used in headers / footers

struct HotkeyChip: View {
    let text: String
    var help: String? = nil

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(ZapTheme.inkSoft)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color.white.opacity(0.06))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
            )
            .help(help ?? text)
    }
}
