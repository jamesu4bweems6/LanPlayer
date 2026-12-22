import SwiftUI

/// 原生 iOS Inset Grouped 风格设置页
struct SettingsView: View {
    @EnvironmentObject private var app: AppState

    @State private var adminStatus: AdminStatusResponse?
    @State private var isRequestingScan: Bool = false
    @State private var showLogoutConfirm: Bool = false

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    accountSection
                    serverSection
                    playbackSection
                    if app.user.admin {
                        adminHostSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
            .refreshable {
                await app.syncLibraries(force: true)
                await loadAdminStatus()
            }
        }
        .navigationTitle("设置")
        .navigationBarTitleDisplayMode(.large)
        .task(id: "\(app.user.admin)-\(app.refreshToken)") {
            await loadAdminStatus()
        }
        .confirmationDialog("确定退出账户「\(app.user.name)」吗？", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                Task { await app.logout() }
            }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - Account Section

    private var accountSection: some View {
        settingsGroup(title: "账户") {
            HStack(spacing: 13) {
                Image(systemName: app.authenticated ? "person.crop.circle.fill" : "person.crop.circle")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(app.authenticated ? LPTheme.accent : LPTheme.textSecondary)

                VStack(alignment: .leading, spacing: 2) {
                    Text(app.authenticated ? app.user.name : "访客")
                        .font(.system(size: 16.5, weight: .semibold))
                        .foregroundStyle(LPTheme.textPrimary)
                    Text(app.user.admin ? "管理员" : (app.authenticated ? (app.user.transcode ? "普通用户 · 允许转码" : "普通用户 · 仅原画") : "未登录"))
                        .font(.system(size: 13))
                        .foregroundStyle(LPTheme.textSecondary)
                }

                Spacer()

                if app.authenticated {
                    Button {
                        showLogoutConfirm = true
                    } label: {
                        Text("退出")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(LPTheme.danger)
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        app.showAuthSheet = true
                    } label: {
                        Text("登录")
                            .font(.system(size: 13.5, weight: .semibold))
                            .padding(.horizontal, 16)
                            .frame(height: 32)
                    }
                    .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 16))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
    }

    // MARK: - Server Section

    private var serverSection: some View {
        settingsGroup(title: "主机") {
            infoRow("地址", value: app.activeBaseURL ?? "-")
            groupDivider
            infoRow("版本", value: app.serverVersion.isEmpty ? "-" : "v\(app.serverVersion)")
            groupDivider
            infoRow("可见媒体库", value: "\(app.libraries.count) 个")
            groupDivider
            infoRow("访问策略", value: app.loginRequired ? "需要登录" : "允许访客")
            groupDivider
            Button {
                Haptics.light()
                app.disconnectServer()
            } label: {
                HStack {
                    Text("切换主机")
                        .font(.system(size: 15))
                        .foregroundStyle(LPTheme.accent)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(LPTheme.textTertiary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Playback Section

    private var playbackSection: some View {
        settingsGroup(title: "播放") {
            Toggle(isOn: $app.autoPlayNext) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自动连播下一集")
                        .font(.system(size: 15))
                        .foregroundStyle(LPTheme.textPrimary)
                    Text("播完倒计时 5 秒自动播放下一条")
                        .font(.system(size: 12))
                        .foregroundStyle(LPTheme.textSecondary)
                }
            }
            .tint(LPTheme.accent)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            groupDivider

            HStack {
                Text("默认字幕字号")
                    .font(.system(size: 15))
                    .foregroundStyle(LPTheme.textPrimary)
                Spacer()
                Picker("字幕字号", selection: $app.defaultSubtitleSize) {
                    ForEach(SubtitleSize.allCases) { size in
                        Text(size.title).tag(size)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 152)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            groupDivider

            Toggle(isOn: $app.preferHapticFeedback) {
                Text("触感反馈")
                    .font(.system(size: 15))
                    .foregroundStyle(LPTheme.textPrimary)
            }
            .tint(LPTheme.accent)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            groupDivider

            Button {
                AuthenticatedImageCache.shared.clear()
                URLCache.shared.removeAllCachedResponses()
                app.notify("已清理本地封面缓存")
            } label: {
                HStack {
                    Text("清理封面缓存")
                        .font(.system(size: 15))
                        .foregroundStyle(LPTheme.textPrimary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Admin Host Section

    private var adminHostSection: some View {
        settingsGroup(title: "主机服务") {
            if let status = adminStatus {
                infoRow("FFmpeg", value: status.ffmpeg ? "可用" : "未找到")
                groupDivider
                infoRow("FFprobe", value: status.ffprobe ? "可用" : "未找到")
                groupDivider
                infoRow("HEVC 解码", value: status.playback.probing ? "正在检测…" : LPFormat.hevcDecoderDisplayName(status.playback.hevcDecoder))
                groupDivider
                infoRow("转码编码器", value: status.playback.probing ? "正在检测…" : LPFormat.encoderDisplayName(status.playback.encoder))
                groupDivider
                infoRow("数据目录", value: status.data)
                groupDivider
            } else {
                HStack(spacing: 10) {
                    ProgressView().tint(LPTheme.accent)
                    Text("正在读取主机状态…")
                        .font(.system(size: 14))
                        .foregroundStyle(LPTheme.textSecondary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                groupDivider
            }

            Button {
                triggerRescan()
            } label: {
                HStack {
                    Text(app.scan.running ? "主机正在扫描…" : "重新扫描媒体库")
                        .font(.system(size: 15))
                        .foregroundStyle(app.scan.running ? LPTheme.textSecondary : LPTheme.accent)
                    Spacer()
                    if isRequestingScan || app.scan.running {
                        ProgressView().tint(LPTheme.accent).scaleEffect(0.85)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isRequestingScan || app.scan.running)
        }
    }

    private func settingsGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(LPTheme.textSecondary)
                .padding(.horizontal, 14)

            VStack(spacing: 0) {
                content()
            }
            .liquidGlassCard(.regular, cornerRadius: 16)
        }
    }

    private var groupDivider: some View {
        Divider()
            .overlay(LPTheme.hairline)
            .padding(.leading, 16)
    }

    private func infoRow(_ label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 15))
                .foregroundStyle(LPTheme.textPrimary)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 14.5))
                .foregroundStyle(LPTheme.textSecondary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func loadAdminStatus() async {
        guard app.user.admin else {
            adminStatus = nil
            return
        }
        do {
            adminStatus = try await app.api.fetchAdminStatus()
        } catch {}
    }

    private func triggerRescan() {
        isRequestingScan = true
        Task {
            do {
                try await app.api.requestRescan()
                await app.syncLibraries(force: true)
                app.notify("已请求主机重新扫描")
            } catch {
                app.notify(error.localizedDescription, isError: true)
            }
            isRequestingScan = false
        }
    }
}
