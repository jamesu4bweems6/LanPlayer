import SwiftUI
import UIKit

enum LPTheme {
    // 克制沉静的深墨黑灰底色（与 LanPlayer Web 的 #101110 / #1B1D1C 一脉相承）
    static let bgCanvas = Color(red: 0.055, green: 0.059, blue: 0.059)      // #0E0F0F
    static let bgTopGlow = Color(red: 0.086, green: 0.114, blue: 0.098)    // 极克制的深苔微光
    static let surface = Color(red: 0.118, green: 0.125, blue: 0.122)      // #1E201F
    static let surfaceElevated = Color(red: 0.157, green: 0.165, blue: 0.161)

    // 唯一主品牌色：LanPlayer 翡翠绿
    static let accent = Color(red: 0.388, green: 0.808, blue: 0.408)       // #63CE68
    static let accentBright = Color(red: 0.506, green: 0.878, blue: 0.490) // #81E07D
    static let accentDeep = Color(red: 0.275, green: 0.694, blue: 0.322)   // #46B152
    static let accentInk = Color(red: 0.051, green: 0.133, blue: 0.063)    // #0D2210

    // 极少数真实语义色（仅用于评分、收藏红心、警告/删除）
    static let star = Color(red: 0.969, green: 0.773, blue: 0.314)
    static let favorite = Color(red: 0.980, green: 0.349, blue: 0.412)
    static let danger = Color(red: 0.969, green: 0.376, blue: 0.365)
    static let warning = Color(red: 0.961, green: 0.729, blue: 0.294)

    // 清晰的中性灰白文字层级
    static let textPrimary = Color(red: 0.953, green: 0.961, blue: 0.957)
    static let textSecondary = Color(red: 0.608, green: 0.635, blue: 0.620)
    static let textTertiary = Color(red: 0.424, green: 0.451, blue: 0.435)
    static let hairline = Color.white.opacity(0.09)

    static let brandGradient = LinearGradient(
        colors: [accentBright, accent],
        startPoint: .top,
        endPoint: .bottom
    )

    static let posterCornerRadius: CGFloat = 12
    static let cardCornerRadius: CGFloat = 16
    static let panelCornerRadius: CGFloat = 20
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

/// 沉静克制的原生深色背景：去除浮夸的漂浮彩球，仅在顶部保留极微妙的自然环境过渡，把视觉焦点还给影片海报
struct LiquidAmbientBackground: View {
    var subtleTint: Color = LPTheme.bgTopGlow

    var body: some View {
        ZStack(alignment: .top) {
            LPTheme.bgCanvas

            LinearGradient(
                colors: [subtleTint.opacity(0.75), subtleTint.opacity(0.18), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 360)
        }
        .ignoresSafeArea()
    }
}

/// LanPlayer 品牌标志（对应 web/public/logo.svg，干净利落无多余光环）
struct LanPlayerLogoMark: View {
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            RoundedTriangleShape(cornerRadius: size * 0.16)
                .fill(LPTheme.brandGradient)

            RoundedTriangleShape(cornerRadius: size * 0.06)
                .fill(Color(red: 0.067, green: 0.145, blue: 0.098))
                .frame(width: size * 0.38, height: size * 0.38)
                .offset(x: size * 0.02)
        }
        .frame(width: size, height: size)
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
