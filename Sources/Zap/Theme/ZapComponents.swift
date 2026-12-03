import SwiftUI

// Shared pieces of Zap's look: the bolt wordmark, hotkey chips, and the notch panel's shape.

// Custom-drawn lightning bolt + "Zap" wordmark, plays on the brand name.
// The bolt uses a warm amber-to-Mars gradient with a soft Mars-colored glow.
// Re-used everywhere the brand should appear so the visual identity is
// consistent across HUD, Ask, Live, Settings, Permissions, and the
// Recording pill.

struct ZapWordmark: View {
    enum Size {
        case extraSmall, small, medium, large

        var fontSize: CGFloat {
            switch self {
            case .extraSmall: 12
            case .small: 14
            case .medium: 17
            case .large: 21
            }
        }

        var boltWidth: CGFloat {
            switch self {
            case .extraSmall: 7
            case .small: 9
            case .medium: 11
            case .large: 13
            }
        }

        var boltHeight: CGFloat {
            switch self {
            case .extraSmall: 11
            case .small: 14
            case .medium: 17
            case .large: 20
            }
        }

        var spacing: CGFloat {
            switch self {
            case .extraSmall: 3
            case .small: 4
            case .medium: 5
            case .large: 6
            }
        }

        var glowRadius: CGFloat {
            switch self {
            case .extraSmall: 3
            case .small: 4
            case .medium: 5
            case .large: 6
            }
        }
    }

    var size: Size = .large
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

/// A rectangle with only its bottom corners rounded: the shape of anything hanging from the notch.
struct BottomRoundedRectangle: Shape {
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        p.addArc(
            center: CGPoint(x: rect.maxX - radius, y: rect.maxY - radius),
            radius: radius, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false
        )
        p.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        p.addArc(
            center: CGPoint(x: rect.minX + radius, y: rect.maxY - radius),
            radius: radius, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false
        )
        p.closeSubpath()
        return p
    }
}
