import SwiftUI

/// 登录与注册页面（支持首次注册管理员、普通用户注册、登录以及访客弹窗登录）
struct AuthView: View {
    @EnvironmentObject private var app: AppState
    var isModalSheet: Bool = false
    @Environment(\.dismiss) private var dismiss

    @State private var isRegisterMode: Bool = false
    @State private var username: String = ""
    @State private var password: String = ""
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            ScrollView {
                VStack(spacing: 22) {
                    if isModalSheet {
                        HStack {
                            Spacer()
                            GlassIconButton(systemName: "xmark", size: 36, iconSize: 14, variant: .regular) {
                                dismiss()
                            }
                        }
                        .padding(.top, 10)
                    }

                    VStack(spacing: 12) {
                        LanPlayerLogoMark(size: 56)
                            .padding(.top, isModalSheet ? 4 : 36)

                        Text(titleText)
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(LPTheme.textPrimary)

                        Text(subtitleText)
                            .font(.system(size: 13.5))
                            .foregroundStyle(LPTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 12)
                    }

                    if app.localSetup {
                        VStack(spacing: 12) {
                            Image(systemName: "desktopcomputer.trianglebadge.exclamationmark")
                                .font(.system(size: 32))
                                .foregroundStyle(LPTheme.amber)
                            Text("请先在 Windows 主机浏览器上打开 http://127.0.0.1，为原有账户设置管理员密码后再从手机登录。")
                                .font(.system(size: 14))
                                .foregroundStyle(LPTheme.textPrimary)
                                .multilineTextAlignment(.center)
                            Button {
                                Task { await app.refreshSession() }
                            } label: {
                                Text("重新检测")
                                    .padding(.horizontal, 26)
                                    .frame(height: 44)
                            }
                            .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 14))
                        }
                        .padding(22)
                        .liquidGlassCard(.regular, cornerRadius: LPTheme.panelCornerRadius)
                    } else {
                        VStack(spacing: 14) {
                            if app.registered {
                                // 登录 / 注册液态分段选择器
                                HStack(spacing: 6) {
                                    modeSegmentButton(title: "登录", selected: !isRegisterMode) {
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                            isRegisterMode = false
                                            errorMessage = nil
                                        }
                                    }
                                    modeSegmentButton(title: "注册新账户", selected: isRegisterMode) {
                                        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                            isRegisterMode = true
                                            errorMessage = nil
                                        }
                                    }
                                }
                                .padding(4)
                                .background(Capsule().fill(Color.black.opacity(0.32)))
                                .overlay(Capsule().stroke(Color.white.opacity(0.16), lineWidth: 0.9))
                            }

                            LiquidGlassField(icon: "person.fill") {
                                TextField("用户名（1 至 32 个字符）", text: $username)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .textContentType(.username)
                            }

                            LiquidGlassField(icon: "key.fill") {
                                SecureField("密码（8 至 128 个字符）", text: $password)
                                    .textContentType(isRegisterMode ? .newPassword : .password)
                                    .submitLabel(.done)
                                    .onSubmit { submit() }
                            }

                            if let errorMessage {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(LPTheme.danger)
                                    Text(errorMessage)
                                        .font(.system(size: 13))
                                        .foregroundStyle(LPTheme.danger)
                                    Spacer()
                                }
                            }

                            Button {
                                submit()
                            } label: {
                                HStack(spacing: 8) {
                                    if isSubmitting {
                                        ProgressView().tint(LPTheme.accentInk)
                                    }
                                    Text(submitButtonTitle)
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 50)
                            }
                            .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 16))
                            .disabled(isSubmitting || username.trimmingCharacters(in: .whitespaces).isEmpty || password.count < 8)
                            .opacity((isSubmitting || username.trimmingCharacters(in: .whitespaces).isEmpty || password.count < 8) ? 0.55 : 1)
                        }
                        .padding(20)
                        .liquidGlassCard(.regular, cornerRadius: LPTheme.panelCornerRadius, shadowRadius: 22)
                    }

                    if !isModalSheet {
                        Button {
                            Haptics.light()
                            app.disconnectServer()
                        } label: {
                            Label("切换其他主机 (\(app.activeBaseURL ?? ""))", systemImage: "arrow.triangle.2.circlepath")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(LPTheme.cyan)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.cyan), floating: true))
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            if !app.registered && !app.localSetup {
                isRegisterMode = true
            }
        }
    }

    private var titleText: String {
        if !app.registered { return "创建管理员账户" }
        return isRegisterMode ? "注册新账户" : "登录 LanPlayer"
    }

    private var subtitleText: String {
        if !app.registered {
            return "首个注册的账户将自动成为主机管理员。"
        }
        if isRegisterMode {
            return "普通账户注册后，需由管理员在主机后台分配媒体库权限。"
        }
        return "使用同一账户登录多台设备可实时同步收藏与续播进度。"
    }

    private var submitButtonTitle: String {
        if isSubmitting { return "正在验证…" }
        if !app.registered { return "创建管理员并进入" }
        return isRegisterMode ? "注册并登录" : "登录"
    }

    private func modeSegmentButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(selected ? LPTheme.accentInk : LPTheme.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background {
                    if selected {
                        Capsule().fill(LPTheme.brandGradient)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private func submit() {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !user.isEmpty else {
            errorMessage = "请输入用户名"
            return
        }
        guard password.count >= 8 else {
            errorMessage = "密码需要 8 到 128 个字符"
            return
        }
        errorMessage = nil
        isSubmitting = true
        Task {
            do {
                if isRegisterMode || !app.registered {
                    try await app.register(username: user, password: password)
                } else {
                    try await app.login(username: user, password: password)
                }
                Haptics.success()
                if isModalSheet { dismiss() }
            } catch {
                errorMessage = error.localizedDescription
                Haptics.error()
            }
            isSubmitting = false
        }
    }
}
