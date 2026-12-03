import SwiftUI

/// An animated pulsing red dot drawn over the element the user must click.
struct DotView: View {
    @State private var isPulsing = false

    var body: some View {
        ZStack {
            // Outer pulse ring.
            Circle()
                .fill(ZapTheme.mars.opacity(0.3))
                .frame(width: 44, height: 44)
                .scaleEffect(isPulsing ? 1.4 : 1.0)
                .opacity(isPulsing ? 0.0 : 0.6)
                .animation(
                    .easeInOut(duration: 0.9).repeatForever(autoreverses: false),
                    value: isPulsing
                )

            // Inner solid dot.
            Circle()
                .fill(ZapTheme.mars)
                .frame(width: 22, height: 22)
                .shadow(color: ZapTheme.mars.opacity(0.5), radius: 6)
        }
        .frame(width: 44, height: 44)
        .onAppear { isPulsing = true }
    }
}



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

/// The red dot with an instruction caption shown just below it.
struct DotWithCaption: View {
    let caption: String

    var body: some View {
        VStack(spacing: 8) {
            DotView()
                .frame(width: 44, height: 44)

            if !caption.isEmpty {
                Text(caption)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(ZapTheme.ink)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        ZapCaptionBackground(radius: 10)
                    )
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 260)
            }
        }
        // Pin to the TOP of the host frame so the dot's center sits exactly
        // 22pt below the frame's top edge — OverlayWindowController.present()
        // relies on this fixed anchor. Without an explicit height + .top
        // alignment SwiftUI centers the VStack vertically, shifting the dot down.
        .frame(width: 280, height: 120, alignment: .top)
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

/// A dotted "click anywhere in here" region drawn around the target element's
/// actual bounds, with the instruction below. Marching-ants dashes make it
/// read as a live region, not a static decoration.
struct HighlightBoxView: View {
    let boxSize: CGSize
    let caption: String
    @State private var dashPhase: CGFloat = 0
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 9)
                .strokeBorder(ZapTheme.mars, lineWidth: 2.5)
                .background(
                    RoundedRectangle(cornerRadius: 9)
                        .fill(ZapTheme.mars.opacity(pulse ? 0.08 : 0.03))
                )
                .frame(width: boxSize.width, height: boxSize.height)
                .shadow(color: ZapTheme.mars.opacity(0.45), radius: 4)
                .onAppear {
                    withAnimation(.linear(duration: 0.6).repeatForever(autoreverses: false)) {
                        dashPhase = -12
                    }
                    withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                        pulse = true
                    }
                }

            if !caption.isEmpty {
                Text(caption)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(ZapTheme.ink)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(ZapCaptionBackground(radius: 10))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 300)
            }
        }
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
