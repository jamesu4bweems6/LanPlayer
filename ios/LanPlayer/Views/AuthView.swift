import SwiftUI

/// 登录与注册页面（采用系统原生分段切换与简洁暗色表单）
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
                            GlassIconButton(systemName: "xmark", size: 34, iconSize: 13, variant: .regular, floating: true) {
                                dismiss()
                            }
                        }
                        .padding(.top, 10)
                    }

                    VStack(spacing: 10) {
                        LanPlayerLogoMark(size: 52)
                            .padding(.top, isModalSheet ? 4 : 40)

                        Text(titleText)
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(LPTheme.textPrimary)

                        Text(subtitleText)
                            .font(.system(size: 13.5))
                            .foregroundStyle(LPTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                    }

                    if app.localSetup {
                        VStack(spacing: 14) {
                            Image(systemName: "desktopcomputer")
                                .font(.system(size: 30, weight: .light))
                                .foregroundStyle(LPTheme.warning)
                            Text("请先在主机浏览器打开 127.0.0.1 为原有账户设置管理员密码，然后再从手机登录。")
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
                            .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 13))
                        }
                        .padding(22)
                        .liquidGlassCard(.regular, cornerRadius: 20)
                    } else {
                        VStack(spacing: 14) {
                            if app.registered {
                                Picker("账户操作", selection: $isRegisterMode) {
                                    Text("登录").tag(false)
                                    Text("注册").tag(true)
                                }
                                .pickerStyle(.segmented)
                                .onChange(of: isRegisterMode) { _, _ in
                                    errorMessage = nil
                                }
                            }

                            LiquidGlassField(icon: "person") {
                                TextField("用户名", text: $username)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .textContentType(.username)
                            }

                            LiquidGlassField(icon: "lock") {
                                SecureField("密码（至少 8 位）", text: $password)
                                    .textContentType(isRegisterMode ? .newPassword : .password)
                                    .submitLabel(.done)
                                    .onSubmit { submit() }
                            }

                            if let errorMessage {
                                Text(errorMessage)
                                    .font(.system(size: 13))
                                    .foregroundStyle(LPTheme.danger)
                                    .frame(maxWidth: .infinity, alignment: .leading)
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
                                .frame(height: 48)
                            }
                            .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 13))
                            .disabled(isSubmitting || username.trimmingCharacters(in: .whitespaces).isEmpty || password.count < 8)
                            .opacity((isSubmitting || username.trimmingCharacters(in: .whitespaces).isEmpty || password.count < 8) ? 0.45 : 1)
                        }
                        .padding(18)
                        .liquidGlassCard(.regular, cornerRadius: 20)
                    }

                    if !isModalSheet {
                        Button {
                            Haptics.light()
                            app.disconnectServer()
                        } label: {
                            Text("切换主机（\(app.serverStore.activeServer?.hostDisplay ?? app.activeBaseURL ?? "")）")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(LPTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 18)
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
        return isRegisterMode ? "注册账户" : "登录 LanPlayer"
    }

    private var subtitleText: String {
        if !app.registered { return "首个注册账户将自动成为主机管理员。" }
        if isRegisterMode { return "普通账户注册后需由管理员分配媒体库权限。" }
        return "登录以同步收藏和续播进度。"
    }

    private var submitButtonTitle: String {
        if isSubmitting { return "正在验证…" }
        if !app.registered { return "创建并进入" }
        return isRegisterMode ? "注册并登录" : "登录"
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
