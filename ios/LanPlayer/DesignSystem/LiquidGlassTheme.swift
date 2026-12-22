import SwiftUI
import UIKit

enum LPTheme {
    // 深邃翡翠夜空底色（避免纯黑导致玻璃采样死灰）
    static let bgDeep = Color(red: 0.043, green: 0.063, blue: 0.059)        // #0B100F
    static let bgMid = Color(red: 0.063, green: 0.098, blue: 0.090)         // #101917
    static let bgElevated = Color(red: 0.094, green: 0.137, blue: 0.125)    // #182320

    // 品牌翡翠绿与丰富语义色彩
    static let accent = Color(red: 0.396, green: 0.835, blue: 0.388)        // #65D563
    static let accentBright = Color(red: 0.580, green: 0.945, blue: 0.459)  // #94F175
    static let accentDeep = Color(red: 0.220, green: 0.690, blue: 0.333)    // #38B055
    static let accentInk = Color(red: 0.043, green: 0.145, blue: 0.067)     // #0B2511

    static let cyan = Color(red: 0.239, green: 0.788, blue: 0.820)          // #3DC9D1
    static let indigo = Color(red: 0.486, green: 0.514, blue: 0.969)        // #7C83F7
    static let amber = Color(red: 0.988, green: 0.769, blue: 0.282)         // #FCC448
    static let coral = Color(red: 1.000, green: 0.427, blue: 0.478)         // #FF6D7A
    static let danger = Color(red: 1.000, green: 0.435, blue: 0.412)        // #FF6F69

    static let textPrimary = Color(red: 0.961, green: 0.976, blue: 0.969)
    static let textSecondary = Color(red: 0.686, green: 0.745, blue: 0.722)

    static let brandGradient = LinearGradient(
        colors: [accentBright, accent, accentDeep],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let posterCornerRadius: CGFloat = 16
    static let cardCornerRadius: CGFloat = 20
    static let panelCornerRadius: CGFloat = 24

    static func libraryTint(kind: String, locked: Bool) -> Color {
        if locked { return amber }
        switch kind {
        case "movie": return indigo
        case "tv": return cyan
        default: return accent
        }
    }
}

enum Haptics {
    @MainActor
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @MainActor
    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    @MainActor
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    @MainActor
    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    @MainActor
    static func error() {
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}

/// 富有层次的翡翠极光流动背景：为上层玻璃面板和原生 Liquid Glass 提供真实色彩折射源
struct LiquidAmbientBackground: View {
    var tint: Color = LPTheme.accent
    var intensity: Double = 1.0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [LPTheme.bgMid, LPTheme.bgDeep, Color(red: 0.031, green: 0.047, blue: 0.055)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            GeometryReader { geo in
                let w = max(geo.size.width, 320)
                let h = max(geo.size.height, 480)

                ZStack {
                    // 左上翡翠主极光
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    tint.opacity(0.34 * intensity),
                                    tint.opacity(0.11 * intensity),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: w * 0.72
                            )
                        )
                        .frame(width: w * 1.15, height: w * 1.15)
                        .offset(
                            x: phase ? -w * 0.22 : -w * 0.34,
                            y: phase ? -h * 0.28 : -h * 0.22
                        )

                    // 右侧海蓝青色折射辉光
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    LPTheme.cyan.opacity(0.24 * intensity),
                                    LPTheme.indigo.opacity(0.08 * intensity),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 10,
                                endRadius: w * 0.68
                            )
                        )
                        .frame(width: w * 1.05, height: w * 1.05)
                        .offset(
                            x: phase ? w * 0.34 : w * 0.22,
                            y: phase ? h * 0.06 : h * 0.16
                        )

                    // 底部翡翠幽光托底（照亮底栏 Liquid Glass）
                    Ellipse()
                        .fill(
                            RadialGradient(
                                colors: [
                                    LPTheme.accentDeep.opacity(0.22 * intensity),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 12,
                                endRadius: w * 0.65
                            )
                        )
                        .frame(width: w * 1.25, height: h * 0.42)
                        .offset(
                            x: phase ? w * 0.05 : -w * 0.05,
                            y: h * 0.44
                        )
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .blur(radius: 36)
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
                .shadow(color: LPTheme.accent.opacity(0.45), radius: size * 0.24, y: size * 0.08)

            RoundedTriangleShape(cornerRadius: size * 0.06)
                .fill(Color(red: 0.059, green: 0.145, blue: 0.094))
                .frame(width: size * 0.38, height: size * 0.38)
                .offset(x: size * 0.02)
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedTriangleShape(cornerRadius: size * 0.16)
                .stroke(
                    LinearGradient(
                        colors: [.white.opacity(0.60), .white.opacity(0.08)],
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
