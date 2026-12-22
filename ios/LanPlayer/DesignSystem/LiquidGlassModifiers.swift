import SwiftUI

enum LiquidGlassVariant: Equatable {
    case regular
    case clear
    case prominent
    case tinted(Color)
}

/// 独立悬浮控件组的原生 Liquid Glass 融合容器（仅在播放器浮层或顶层悬浮按钮组使用，绝不嵌套）
struct LiquidGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 10, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: spacing) {
                content()
            }
        } else {
            content()
        }
        #else
        content()
        #endif
    }
}

/// 分层液态玻璃表面修饰器：
/// - 内容表面（floating = false）：克制的 Apple 风格半透磨砂深灰面板 + 0.5pt 自然顶部高光边，无霓虹发光
/// - 独立悬浮控制层（floating = true）：在 iOS 26+ 调用原生 `.glassEffect`，呈现真实光学折射与按压形变
struct LiquidGlassSurfaceModifier<S: Shape>: ViewModifier {
    let variant: LiquidGlassVariant
    let shape: S
    let interactive: Bool
    let shadowRadius: CGFloat
    let useNativeFloatingGlass: Bool

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if useNativeFloatingGlass, #available(iOS 26.0, *) {
            content
                .glassEffect(nativeGlass, in: shape)
        } else {
            refinedSurface(content)
        }
        #else
        refinedSurface(content)
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var nativeGlass: Glass {
        var glass: Glass
        switch variant {
        case .regular:
            glass = .regular
        case .clear:
            glass = .regular.tint(Color.black.opacity(0.26))
        case .prominent:
            glass = .regular.tint(LPTheme.accent.opacity(0.45))
        case .tinted(let color):
            glass = .regular.tint(color.opacity(0.32))
        }
        return interactive ? glass.interactive() : glass
    }
    #endif

    @ViewBuilder
    private func refinedSurface(_ content: Content) -> some View {
        content
            .background {
                ZStack {
                    switch variant {
                    case .clear:
                        shape.fill(.ultraThinMaterial)
                        shape.fill(Color.black.opacity(0.36))
                    case .regular:
                        shape.fill(.ultraThinMaterial)
                        shape.fill(LPTheme.surface.opacity(0.78))
                    case .prominent:
                        shape.fill(LPTheme.accent.opacity(0.22))
                    case .tinted(let color):
                        shape.fill(.ultraThinMaterial)
                        shape.fill(LPTheme.surface.opacity(0.68))
                        shape.fill(color.opacity(0.14))
                    }
                }
            }
            .clipShape(shape)
            .overlay {
                // 极细 0.5pt 自然玻璃反光边缘（顶部微亮、底部隐没）
                shape.stroke(
                    LinearGradient(
                        colors: rimColors,
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.65
                )
            }
            .shadow(color: Color.black.opacity(shadowRadius > 0 ? 0.24 : 0), radius: shadowRadius, x: 0, y: shadowRadius * 0.35)
    }

    private var rimColors: [Color] {
        switch variant {
        case .prominent:
            return [LPTheme.accent.opacity(0.55), LPTheme.accent.opacity(0.18)]
        case .tinted(let color):
            return [color.opacity(0.42), Color.white.opacity(0.06)]
        default:
            return [Color.white.opacity(0.19), Color.white.opacity(0.05)]
        }
    }
}

extension View {
    func liquidGlass<S: Shape>(
        _ variant: LiquidGlassVariant = .regular,
        in shape: S,
        interactive: Bool = false,
        shadowRadius: CGFloat = 0,
        floating: Bool = false
    ) -> some View {
        modifier(LiquidGlassSurfaceModifier(
            variant: variant,
            shape: shape,
            interactive: interactive,
            shadowRadius: shadowRadius,
            useNativeFloatingGlass: floating
        ))
    }

    func liquidGlassCapsule(
        _ variant: LiquidGlassVariant = .regular,
        interactive: Bool = false,
        shadowRadius: CGFloat = 0,
        floating: Bool = false
    ) -> some View {
        liquidGlass(variant, in: Capsule(), interactive: interactive, shadowRadius: shadowRadius, floating: floating)
    }

    func liquidGlassCard(
        _ variant: LiquidGlassVariant = .regular,
        cornerRadius: CGFloat = LPTheme.cardCornerRadius,
        interactive: Bool = false,
        shadowRadius: CGFloat = 0,
        floating: Bool = false
    ) -> some View {
        liquidGlass(
            variant,
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            interactive: interactive,
            shadowRadius: shadowRadius,
            floating: floating
        )
    }
}

/// 次级液态玻璃按钮（中性磨砂白灰，清晰边界、无廉价彩色边框）
struct LiquidGlassButtonStyle: ButtonStyle {
    var variant: LiquidGlassVariant = .regular
    var cornerRadius: CGFloat? = nil
    var floating: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        Group {
            if let radius = cornerRadius {
                configuration.label
                    .liquidGlassCard(
                        variant,
                        cornerRadius: radius,
                        interactive: true,
                        shadowRadius: 0,
                        floating: floating
                    )
            } else {
                configuration.label
                    .liquidGlassCapsule(
                        variant,
                        interactive: true,
                        shadowRadius: 0,
                        floating: floating
                    )
            }
        }
        .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
        .opacity(configuration.isPressed ? 0.86 : 1.0)
        .animation(.easeOut(duration: 0.16), value: configuration.isPressed)
    }
}

/// 主操作按钮：干净利落的 LanPlayer 翡翠实色按钮（无塑料高光条与刺眼发光）
struct LiquidAccentButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 14

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15.5, weight: .semibold))
            .foregroundStyle(LPTheme.accentInk)
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(LPTheme.accent)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.20), lineWidth: 0.5)
            )
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .brightness(configuration.isPressed ? -0.05 : 0)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// 悬浮液态玻璃圆形图标按钮（播放器与弹窗关闭等独立悬浮位置，纯白简洁图标）
struct GlassIconButton: View {
    let systemName: String
    var size: CGFloat = 40
    var iconSize: CGFloat = 17
    var variant: LiquidGlassVariant = .regular
    var tint: Color = LPTheme.textPrimary
    var isActive: Bool = false
    var floating: Bool = true
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.light()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(isActive ? LPTheme.accent : tint)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(LiquidGlassButtonStyle(
            variant: isActive ? .tinted(LPTheme.accent) : variant,
            floating: floating
        ))
    }
}

/// 原生风格暗色磨砂输入框
struct LiquidGlassField<Content: View>: View {
    let icon: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(LPTheme.textSecondary)
                .frame(width: 20)

            content()
                .foregroundStyle(LPTheme.textPrimary)
                .tint(LPTheme.accent)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color.white.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .stroke(Color.white.opacity(0.11), lineWidth: 0.65)
        )
    }
}

/// 轻盈克制的悬浮 Toast 胶囊
struct LiquidToastBanner: View {
    let message: String
    var isError: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            if isError {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LPTheme.danger)
            }
            Text(message)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(LPTheme.textPrimary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .liquidGlassCapsule(.regular, shadowRadius: 14, floating: true)
    }
}
