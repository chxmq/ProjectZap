import SwiftUI

/// An up/down arrow shown at the scroll bar when the target is off-screen,
/// prompting the user to scroll. Bounces in the scroll direction.
struct ScrollArrowView: View {
    let down: Bool
    let caption: String
    @State private var bounce = false

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(ZapTheme.mars.opacity(0.92))
                    .frame(width: 46, height: 46)
                    .shadow(color: ZapTheme.mars.opacity(0.5), radius: 8)
                Image(systemName: down ? "chevron.down" : "chevron.up")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundColor(ZapTheme.ink)
            }
            .offset(y: bounce ? (down ? 9 : -9) : 0)
            .animation(.easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: bounce)

            if !caption.isEmpty {
                Text(caption)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(ZapTheme.ink)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(ZapCaptionBackground(radius: 9))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 220)
            }
        }
        .frame(width: 240, height: 130, alignment: .top)
        .onAppear { bounce = true }
    }
}

/// A centered instruction banner for non-click steps (type / press a key).
struct BannerView: View {
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            ZapWordmark(size: .small, showsText: false)
            Text(text)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(ZapTheme.ink)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(
            ZapCaptionBackground(radius: 14)
        )
        .frame(maxWidth: 440)
    }
}

/// A numbered badge marking one of several candidate matches when detection
/// is ambiguous ("Empty" in three places). The user clicks the right one.
struct CandidateBadgeView: View {
    let number: Int
    let isPrimary: Bool
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(isPrimary ? ZapTheme.mars : ZapTheme.amber)
                .frame(width: 34, height: 34)
                .shadow(color: .black.opacity(0.45), radius: 5)
                .scaleEffect(pulse ? 1.12 : 1.0)
                .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: pulse)
            Text("\(number)")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(ZapTheme.onMars)
        }
        .frame(width: 56, height: 56)
        .onAppear { pulse = true }
    }
}

/// A spinner shown in place of the dot while a vision fallback is running.
struct LoadingDotView: View {
    @State private var rotation = 0.0

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.black.opacity(0.35))
                .frame(width: 44, height: 44)

            Circle()
                .trim(from: 0.0, to: 0.7)
                .stroke(
                    Color.white,
                    style: StrokeStyle(lineWidth: 3, lineCap: .round)
                )
                .frame(width: 24, height: 24)
                .rotationEffect(.degrees(rotation))
                .animation(
                    .linear(duration: 0.8).repeatForever(autoreverses: false),
                    value: rotation
                )
        }
        .frame(width: 44, height: 44)
        .onAppear { rotation = 360 }
    }
}



/// Caption and banner plate in Zap's surface: plum gradient, hairline gradient stroke.
struct ZapCaptionBackground: View {
    var radius: CGFloat
    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(LinearGradient(colors: [ZapTheme.surface1, ZapTheme.surface0], startPoint: .top, endPoint: .bottom))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(ZapTheme.surfaceStroke, lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 8, x: 0, y: 4)
    }
}
