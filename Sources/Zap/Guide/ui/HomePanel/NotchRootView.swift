import SwiftUI

/// Dynamic-Island style notch content. Collapsed it hugs the notch (an activity
/// indicator while a guide runs); hover or click expands the full panel.
struct NotchRootView: View {
    @ObservedObject var expansion: NotchExpansion

    var body: some View {
        ZapNotchView(expansion: expansion)
    }
}

struct EqualizerView: View {
    var active: Bool
    @State private var phase = false
    private let bars = 4

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<bars, id: \.self) { i in
                Capsule()
                    .fill(Color.red)
                    .frame(width: 3, height: barHeight(i))
                    .animation(
                        active
                        ? .easeInOut(duration: 0.4 + Double(i) * 0.08).repeatForever(autoreverses: true)
                        : .default,
                        value: phase
                    )
            }
        }
        .frame(height: 18)
        .onAppear { phase = true }
    }

    private func barHeight(_ i: Int) -> CGFloat {
        guard active else { return 5 }
        let highs: [CGFloat] = [14, 18, 10, 16]
        return phase ? highs[i % highs.count] : 5
    }
}

/// Rectangle with only its bottom corners rounded — flush at the top so it
/// blends into the notch.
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
