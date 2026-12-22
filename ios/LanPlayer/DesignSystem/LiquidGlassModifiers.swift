import SwiftUI

enum LiquidGlassVariant: Equatable {
    case regular
    case clear
    case prominent
    case tinted(Color)
}

/// 独立悬浮控件的液态玻璃融合容器（仅用于无嵌套的顶层悬浮按钮组）
struct LiquidGlassContainer<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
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

/// 色彩保真液态玻璃表面修饰器：
/// - 面板容器使用高保真深玉半透霜玻璃（不触发 iOS 26 嵌套 .glassEffect 失色问题），确保内部彩色控件 100% 饱满显色
/// - 顶层独立悬浮控件（floatingChrome = true）在 iOS 26+ 启用原生 .glassEffect 并叠加明确着色底色，防止无色透底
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
                .background {
                    // 先铺设柔和语义底色，避免在深色/视频画面上原生玻璃变成无色灰白
                    shape.fill(underlayColor)
                }
                .glassEffect(nativeGlass, in: shape)
        } else {
            layeredGlass(content)
        }
        #else
        layeredGlass(content)
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var nativeGlass: Glass {
        var glass: Glass
        switch variant {
        case .regular:
            glass = .regular.tint(Color(red: 0.10, green: 0.16, blue: 0.14).opacity(0.45))
        case .clear:
            glass = .regular.tint(Color.black.opacity(0.38))
        case .prominent:
            glass = .regular.tint(LPTheme.accent.opacity(0.52))
        case .tinted(let color):
            glass = .regular.tint(color.opacity(0.48))
        }
        return interactive ? glass.interactive() : glass
    }
    #endif

    private var underlayColor: Color {
        switch variant {
        case .regular:
            return Color(red: 0.10, green: 0.16, blue: 0.14).opacity(0.52)
        case .clear:
            return Color(red: 0.08, green: 0.12, blue: 0.11).opacity(0.58)
        case .prominent:
            return LPTheme.accent.opacity(0.34)
        case .tinted(let color):
            return color.opacity(0.28)
        }
    }

    @ViewBuilder
    private func layeredGlass(_ content: Content) -> some View {
        content
            .background {
                ZStack {
                    switch variant {
                    case .clear:
                        shape.fill(.ultraThinMaterial)
                        shape.fill(Color(red: 0.09, green: 0.14, blue: 0.12).opacity(0.66))
                    case .regular:
                        shape.fill(.ultraThinMaterial)
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.13, green: 0.20, blue: 0.17).opacity(0.74),
                                    Color(red: 0.08, green: 0.12, blue: 0.11).opacity(0.80)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    case .prominent:
                        shape.fill(.thinMaterial)
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    LPTheme.accent.opacity(0.38),
                                    LPTheme.accentDeep.opacity(0.24)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    case .tinted(let color):
                        shape.fill(.ultraThinMaterial)
                        shape.fill(
                            LinearGradient(
                                colors: [
                                    color.opacity(0.30),
                                    color.opacity(0.16)
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    }

                    // 顶部镜面折射高光带
                    shape.fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.16),
                                Color.white.opacity(0.03),
                                Color.clear
                            ],
                            startPoint: .topLeading,
                            endPoint: .center
                        )
                    )
                }
            }
            .clipShape(shape)
            .overlay {
                shape.stroke(
                    LinearGradient(
                        colors: rimColors,
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
            }
            .shadow(color: Color.black.opacity(shadowRadius > 0 ? 0.34 : 0), radius: shadowRadius, x: 0, y: shadowRadius * 0.4)
    }

    private var rimColors: [Color] {
        switch variant {
        case .prominent:
            return [
                LPTheme.accentBright.opacity(0.75),
                LPTheme.accent.opacity(0.28),
                LPTheme.accentBright.opacity(0.40)
            ]
        case .tinted(let color):
            return [
                color.opacity(0.68),
                Color.white.opacity(0.18),
                color.opacity(0.38)
            ]
        case .clear:
            return [
                Color.white.opacity(0.34),
                Color.white.opacity(0.10),
                LPTheme.accent.opacity(0.22)
            ]
        case .regular:
            return [
                Color.white.opacity(0.34),
                Color.white.opacity(0.09),
                LPTheme.accent.opacity(0.24)
            ]
        }
    }
}

extension View {
    /// 通用液态玻璃修饰器；`floating` 为 true 时在 iOS 26+ 使用原生 `.glassEffect`（适合独立悬浮控件），
    /// 为 false 时使用多层着色霜玻璃（适合内容卡片、嵌套子控件，保证内部按钮/图标永不失色）。
    func liquidGlass<S: Shape>(
        _ variant: LiquidGlassVariant = .regular,
        in shape: S,
        interactive: Bool = false,
        shadowRadius: CGFloat = 12,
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
        shadowRadius: CGFloat = 8,
        floating: Bool = false
    ) -> some View {
        liquidGlass(variant, in: Capsule(), interactive: interactive, shadowRadius: shadowRadius, floating: floating)
    }

    func liquidGlassCard(
        _ variant: LiquidGlassVariant = .regular,
        cornerRadius: CGFloat = LPTheme.cardCornerRadius,
        interactive: Bool = false,
        shadowRadius: CGFloat = 14,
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

/// 液态玻璃交互按钮样式（自带明确着色底色与玻璃高光边，不丢失颜色）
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
                        shadowRadius: configuration.isPressed ? 3 : 10,
                        floating: floating
                    )
            } else {
                configuration.label
                    .liquidGlassCapsule(
                        variant,
                        interactive: true,
                        shadowRadius: configuration.isPressed ? 3 : 10,
                        floating: floating
                    )
            }
        }
        .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
        .brightness(configuration.isPressed ? 0.06 : 0)
        .animation(.spring(response: 0.22, dampingFraction: 0.74), value: configuration.isPressed)
    }
}

/// 主操作翡翠流光实色按钮
struct LiquidAccentButtonStyle: ButtonStyle {
    var cornerRadius: CGFloat = 16

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15.5, weight: .bold))
            .foregroundStyle(LPTheme.accentInk)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(LPTheme.brandGradient)
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [.white.opacity(0.38), .clear],
                                startPoint: .top,
                                endPoint: .center
                            )
                        )
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.50), lineWidth: 1.0)
            }
            .shadow(color: LPTheme.accent.opacity(configuration.isPressed ? 0.18 : 0.42), radius: configuration.isPressed ? 6 : 14, y: 5)
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.74), value: configuration.isPressed)
    }
}

/// 悬浮液态玻璃圆形图标按钮（用于播放器顶栏/底栏、扫码关闭/闪光灯等独立悬浮位置）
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
                .foregroundStyle(isActive ? LPTheme.accentInk : tint)
                .frame(width: size, height: size)
                .background {
                    if isActive {
                        Circle().fill(LPTheme.brandGradient)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(LiquidGlassButtonStyle(
            variant: isActive ? .prominent : variant,
            floating: floating && !isActive
        ))
    }
}

/// 着色图标圆徽章（用于媒体库图标、账户头像、主机图标，色彩鲜明不被玻璃冲淡）
struct TintedIconCircle: View {
    let systemName: String
    let color: Color
    var size: CGFloat = 40
    var iconSize: CGFloat = 18

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: iconSize, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.28), color.opacity(0.14)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                Circle()
                    .stroke(color.opacity(0.55), lineWidth: 1.0)
            )
    }
}

/// 液态玻璃输入框容器（高可读性深玉槽 + 翡翠高亮图标）
struct LiquidGlassField<Content: View>: View {
    let icon: String
    var iconColor: Color = LPTheme.accentBright
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(iconColor)
                .frame(width: 22)

            content()
                .foregroundStyle(LPTheme.textPrimary)
                .tint(LPTheme.accent)
        }
        .padding(.horizontal, 15)
        .frame(minHeight: 50)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Color.black.opacity(0.32))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .stroke(
                    LinearGradient(
                        colors: [Color.white.opacity(0.26), LPTheme.accent.opacity(0.28)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.0
                )
        )
    }
}

/// 高对比度语义着色徽章胶囊（确保在亮/暗封面上均带鲜明色彩与可读性）
struct GlassBadge: View {
    let text: String
    var icon: String? = nil
    var tint: Color = LPTheme.textPrimary
    var backgroundColor: Color? = nil
    var variant: LiquidGlassVariant = .regular

    private var fillColor: Color {
        if let backgroundColor { return backgroundColor }
        switch variant {
        case .tinted(let c): return c.opacity(0.32)
        case .prominent: return LPTheme.accent.opacity(0.36)
        case .clear: return Color.black.opacity(0.62)
        case .regular: return Color(red: 0.08, green: 0.13, blue: 0.11).opacity(0.76)
        }
    }

    private var borderColor: Color {
        switch variant {
        case .tinted(let c): return c.opacity(0.65)
        case .prominent: return LPTheme.accentBright.opacity(0.75)
        default: return tint == LPTheme.textPrimary ? Color.white.opacity(0.26) : tint.opacity(0.55)
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .bold))
            }
            Text(text)
                .font(.system(size: 11, weight: .bold))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(fillColor))
        .overlay(Capsule().stroke(borderColor, lineWidth: 0.9))
    }
}

/// 悬浮液态玻璃 Toast 提示条（顶层独立悬浮，iOS 26+ 启用原生 Liquid Glass）
struct LiquidToastBanner: View {
    let message: String
    var isError: Bool = false

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(isError ? LPTheme.danger : LPTheme.accentBright)
            Text(message)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(LPTheme.textPrimary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .liquidGlassCapsule(isError ? .tinted(LPTheme.danger) : .tinted(LPTheme.accent), shadowRadius: 18, floating: true)
    }
}
