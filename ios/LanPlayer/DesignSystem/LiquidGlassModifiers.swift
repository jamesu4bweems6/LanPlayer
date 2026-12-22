import SwiftUI

enum LiquidGlassVariant: Equatable {
    case regular
    case clear
    case prominent
    case tinted(Color)
}

/// 液态玻璃容器：在 Xcode 26 / iOS 26+ 下启用系统原生 GlassEffectContainer 实现相邻玻璃融合折射
struct LiquidGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 14, @ViewBuilder content: @escaping () -> Content) {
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

/// 液态玻璃表面修饰器：iOS 26+ 使用原生 .glassEffect，低版本呈现多层折射与物理高光边缘
struct LiquidGlassSurfaceModifier<S: Shape>: ViewModifier {
    let variant: LiquidGlassVariant
    let shape: S
    let interactive: Bool
    let shadowRadius: CGFloat

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content
                .glassEffect(nativeGlass, in: shape)
        } else {
            fallbackGlass(content)
        }
        #else
        fallbackGlass(content)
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
            glass = .clear
        case .prominent:
            glass = .regular.tint(LPTheme.accent.opacity(0.32))
        case .tinted(let color):
            glass = .regular.tint(color)
        }
        return interactive ? glass.interactive() : glass
    }
    #endif

    @ViewBuilder
    private func fallbackGlass(_ content: Content) -> some View {
        content
            .background {
                ZStack {
                    switch variant {
                    case .clear:
                        shape.fill(.ultraThinMaterial)
                            .opacity(0.62)
                        shape.fill(Color.black.opacity(0.18))
                    case .regular:
                        shape.fill(.ultraThinMaterial)
                        shape.fill(Color.white.opacity(0.05))
                    case .prominent:
                        shape.fill(.thinMaterial)
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    LPTheme.accent.opacity(0.28),
                                    LPTheme.accentDeep.opacity(0.16)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    case .tinted(let color):
                        shape.fill(.ultraThinMaterial)
                        shape.fill(color.opacity(0.20))
                    }

                    // 内部顶部镜面折射光带
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(variant == .clear ? 0.16 : 0.20),
                                Color.white.opacity(0.03),
                                Color.clear,
                                Color.white.opacity(0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .blendMode(.plusLighter)
                }
            }
            .clipShape(shape)
            .overlay {
                // 物理折射高光描边（Rim Specular Highlight）
                shape.stroke(
                    LinearGradient(
                        colors: rimColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.9
                )
            }
            .shadow(color: Color.black.opacity(shadowRadius > 0 ? 0.32 : 0), radius: shadowRadius, x: 0, y: shadowRadius * 0.45)
    }

    private var rimColors: [Color] {
        switch variant {
        case .prominent:
            return [
                LPTheme.accentBright.opacity(0.62),
                Color.white.opacity(0.16),
                LPTheme.accent.opacity(0.28)
            ]
        case .tinted(let color):
            return [
                Color.white.opacity(0.45),
                color.opacity(0.18),
                color.opacity(0.32)
            ]
        case .clear:
            return [
                Color.white.opacity(0.34),
                Color.white.opacity(0.06),
                Color.white.opacity(0.16)
            ]
        case .regular:
            return [
                Color.white.opacity(0.38),
                Color.white.opacity(0.07),
                Color.white.opacity(0.18)
            ]
        }
    }
}

extension View {
    func liquidGlass<S: Shape>(
        _ variant: LiquidGlassVariant = .regular,
        in shape: S,
        interactive: Bool = false,
        shadowRadius: CGFloat = 14
    ) -> some View {
        modifier(LiquidGlassSurfaceModifier(
            variant: variant,
            shape: shape,
            interactive: interactive,
            shadowRadius: shadowRadius
        ))
    }

    func liquidGlassCapsule(
        _ variant: LiquidGlassVariant = .regular,
        interactive: Bool = false,
        shadowRadius: CGFloat = 10
    ) -> some View {
        liquidGlass(variant, in: Capsule(), interactive: interactive, shadowRadius: shadowRadius)
    }

    func liquidGlassCard(
        _ variant: LiquidGlassVariant = .regular,
        cornerRadius: CGFloat = LPTheme.cardCornerRadius,
        interactive: Bool = false,
        shadowRadius: CGFloat = 16
    ) -> some View {
        liquidGlass(
            variant,
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            interactive: interactive,
            shadowRadius: shadowRadius
        )
    }
}

/// 液态玻璃交互按钮样式（带弹性按压缩放与高光）
struct LiquidGlassButtonStyle: ButtonStyle {
    var variant: LiquidGlassVariant = .regular
    var cornerRadius: CGFloat? = nil

    func makeBody(configuration: Configuration) -> some View {
        Group {
            if let radius = cornerRadius {
                configuration.label
                    .liquidGlassCard(variant, cornerRadius: radius, interactive: true, shadowRadius: configuration.isPressed ? 4 : 12)
            } else {
                configuration.label
                    .liquidGlassCapsule(variant, interactive: true, shadowRadius: configuration.isPressed ? 4 : 12)
            }
        }
        .scaleEffect(configuration.isPressed ? 0.955 : 1.0)
        .brightness(configuration.isPressed ? 0.06 : 0)
        .animation(.spring(response: 0.24, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

/// 主操作翡翠液态按钮（如开始播放、登录、解锁）
struct LiquidAccentButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(LPTheme.accentInk)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(LPTheme.brandGradient)
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.white.opacity(0.36), .clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.45), lineWidth: 0.9)
            }
            .shadow(color: LPTheme.accent.opacity(configuration.isPressed ? 0.16 : 0.34), radius: configuration.isPressed ? 6 : 16, y: 6)
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

/// 悬浮液态玻璃图标按钮
struct GlassIconButton: View {
    let systemName: String
    var size: CGFloat = 40
    var iconSize: CGFloat = 17
    var variant: LiquidGlassVariant = .clear
    var tint: Color = LPTheme.textPrimary
    var isActive: Bool = false
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.light()
            action()
        } label: {
            Image(systemName: systemName)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(isActive ? LPTheme.accentBright : tint)
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(LiquidGlassButtonStyle(variant: isActive ? .tinted(LPTheme.accent) : variant))
    }
}

/// 液态玻璃输入框容器
struct LiquidGlassField<Content: View>: View {
    let icon: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(LPTheme.textSecondary)
                .frame(width: 22)

            content()
                .foregroundStyle(LPTheme.textPrimary)
                .tint(LPTheme.accent)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 50)
        .liquidGlassCard(.regular, cornerRadius: 16, shadowRadius: 8)
    }
}

/// 液态玻璃标签胶囊
struct GlassBadge: View {
    let text: String
    var icon: String? = nil
    var tint: Color = LPTheme.textPrimary
    var variant: LiquidGlassVariant = .clear

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
            }
            Text(text)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .liquidGlassCapsule(variant, shadowRadius: 4)
    }
}

/// 悬浮液态玻璃 Toast 提示条
struct LiquidToastBanner: View {
    let message: String
    var isError: Bool = false

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "sparkles")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(isError ? LPTheme.danger : LPTheme.accentBright)
            Text(message)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(LPTheme.textPrimary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .liquidGlassCapsule(isError ? .tinted(LPTheme.danger) : .regular, shadowRadius: 18)
    }
}
