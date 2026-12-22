import SwiftUI
import UIKit

enum LPTheme {
    static let bgDeep = Color(red: 0.039, green: 0.047, blue: 0.043)       // #0A0C0B
    static let bgElevated = Color(red: 0.075, green: 0.094, blue: 0.086)   // #131816
    static let accent = Color(red: 0.412, green: 0.808, blue: 0.376)       // #69CE60
    static let accentBright = Color(red: 0.616, green: 0.929, blue: 0.451) // #9DED73
    static let accentDeep = Color(red: 0.263, green: 0.725, blue: 0.329)   // #43B954
    static let accentInk = Color(red: 0.063, green: 0.141, blue: 0.075)    // #102413
    static let textPrimary = Color(red: 0.953, green: 0.969, blue: 0.957)
    static let textSecondary = Color(red: 0.663, green: 0.702, blue: 0.678)
    static let danger = Color(red: 1.0, green: 0.486, blue: 0.451)
    static let amber = Color(red: 0.980, green: 0.788, blue: 0.349)

    static let brandGradient = LinearGradient(
        colors: [accentBright, accent, accentDeep],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let posterCornerRadius: CGFloat = 18
    static let cardCornerRadius: CGFloat = 22
    static let panelCornerRadius: CGFloat = 26
}

enum Haptics {
    @MainActor
    static func light() {
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.impactOccurred()
    }

    @MainActor
    static func medium() {
        let gen = UIImpactFeedbackGenerator(style: .medium)
        gen.impactOccurred()
    }

    @MainActor
    static func selection() {
        let gen = UISelectionFeedbackGenerator()
        gen.selectionChanged()
    }

    @MainActor
    static func success() {
        let gen = UINotificationFeedbackGenerator()
        gen.notificationOccurred(.success)
    }

    @MainActor
    static func error() {
        let gen = UINotificationFeedbackGenerator()
        gen.notificationOccurred(.error)
    }
}

/// 动态环境极光背景，为上层液态玻璃提供细腻的光学折射源
struct LiquidAmbientBackground: View {
    var tint: Color = LPTheme.accent
    var intensity: Double = 1.0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = false

    var body: some View {
        ZStack {
            LPTheme.bgDeep

            GeometryReader { geo in
                let w = max(geo.size.width, 320)
                let h = max(geo.size.height, 480)

                ZStack {
                    // 顶部左偏翡翠折射光斑
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    tint.opacity(0.26 * intensity),
                                    tint.opacity(0.08 * intensity),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: w * 0.72
                            )
                        )
                        .frame(width: w * 1.15, height: w * 1.15)
                        .offset(
                            x: phase ? -w * 0.24 : -w * 0.36,
                            y: phase ? -h * 0.30 : -h * 0.24
                        )

                    // 右侧冷翠青色环境散射光
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    Color(red: 0.17, green: 0.54, blue: 0.52).opacity(0.20 * intensity),
                                    Color(red: 0.12, green: 0.30, blue: 0.38).opacity(0.06 * intensity),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: w * 0.68
                            )
                        )
                        .frame(width: w * 1.1, height: w * 1.1)
                        .offset(
                            x: phase ? w * 0.32 : w * 0.22,
                            y: phase ? h * 0.08 : h * 0.18
                        )

                    // 底部幽光托底，让底栏玻璃具备层次感
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    LPTheme.accentDeep.opacity(0.14 * intensity),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 12,
                                endRadius: w * 0.65
                            )
                        )
                        .frame(width: w * 1.25, height: h * 0.45)
                        .offset(
                            x: phase ? w * 0.06 : -w * 0.06,
                            y: h * 0.46
                        )
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .blur(radius: 38)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 9.5).repeatForever(autoreverses: true)) {
                phase = true
            }
        }
    }
}

/// LanPlayer 品牌标志（对应 web/public/logo.svg）
struct LanPlayerLogoMark: View {
    var size: CGFloat = 44

    var body: some View {
        ZStack {
            RoundedTriangleShape(cornerRadius: size * 0.16)
                .fill(LPTheme.brandGradient)
                .shadow(color: LPTheme.accent.opacity(0.35), radius: size * 0.22, y: size * 0.08)

            RoundedTriangleShape(cornerRadius: size * 0.06)
                .fill(Color(red: 0.071, green: 0.145, blue: 0.106))
                .frame(width: size * 0.38, height: size * 0.38)
                .offset(x: size * 0.02)
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedTriangleShape(cornerRadius: size * 0.16)
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.55), .white.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: max(1, size * 0.025)
                )
        )
    }
}

struct RoundedTriangleShape: Shape {
    var cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        let p1 = CGPoint(x: rect.minX + rect.width * 0.12, y: rect.minY + rect.height * 0.08)
        let p2 = CGPoint(x: rect.maxX - rect.width * 0.06, y: rect.midY)
        let p3 = CGPoint(x: rect.minX + rect.width * 0.12, y: rect.maxY - rect.height * 0.08)
        let r = min(cornerRadius, rect.width * 0.24)

        var path = Path()
        let mid13 = CGPoint(x: (p1.x + p3.x) * 0.5, y: (p1.y + p3.y) * 0.5)
        path.move(to: mid13)
        path.addArc(tangent1End: p1, tangent2End: p2, radius: r)
        path.addArc(tangent1End: p2, tangent2End: p3, radius: r)
        path.addArc(tangent1End: p3, tangent2End: p1, radius: r)
        path.closeSubpath()
        return path
    }
}
