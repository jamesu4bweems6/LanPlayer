import SwiftUI

/// 设置页：账户、服务器切换、原生播放器偏好与管理员主机服务状态
struct SettingsView: View {
    @EnvironmentObject private var app: AppState

    @State private var adminStatus: AdminStatusResponse?
    @State private var isRequestingScan: Bool = false
    @State private var showLogoutConfirm: Bool = false

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            ScrollView {
                VStack(spacing: 18) {
                    accountCard
                    serverCard
                    playbackPreferencesCard
                    if app.user.admin {
                        adminHostCard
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
        .confirmationDialog("确定退出当前账户「\(app.user.name)」吗？", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                Task { await app.logout() }
            }
            Button("取消", role: .cancel) {}
        }
    }

    // MARK: - Account Card

    private var accountCard: some View {
        HStack(spacing: 14) {
            TintedIconCircle(
                systemName: app.user.admin ? "crown.fill" : (app.authenticated ? "person.fill" : "person.crop.circle.badge.questionmark"),
                color: app.user.admin ? LPTheme.amber : (app.authenticated ? LPTheme.accentBright : LPTheme.cyan),
                size: 48,
                iconSize: 22
            )

            VStack(alignment: .leading, spacing: 3) {
                Text(app.authenticated ? app.user.name : "访客")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(LPTheme.textPrimary)
                Text(app.user.admin ? "管理员账户" : (app.authenticated ? "普通用户 · \(app.user.transcode ? "允许转码" : "仅原画")" : "登录后可同步收藏与续播进度"))
                    .font(.system(size: 12.5))
                    .foregroundStyle(LPTheme.textSecondary)
            }

            Spacer()

            if app.authenticated {
                Button {
                    showLogoutConfirm = true
                } label: {
                    Text("退出")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(LPTheme.danger)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                }
                .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.danger)))
            } else {
                Button {
                    app.showAuthSheet = true
                } label: {
                    Text("登录")
                        .font(.system(size: 13.5, weight: .semibold))
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                }
                .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 18))
            }
        }
        .padding(18)
        .liquidGlassCard(.regular, cornerRadius: 24, shadowRadius: 16)
    }

    // MARK: - Server Card

    private var serverCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("已连接主机", systemImage: "server.rack")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(LPTheme.cyan)
                Spacer()
                if !app.serverVersion.isEmpty {
                    GlassBadge(text: "v\(app.serverVersion)", tint: LPTheme.accentBright, variant: .tinted(LPTheme.accent))
                }
            }

            infoRow("地址", value: app.activeBaseURL ?? "-")
            infoRow("可见媒体库", value: "\(app.libraries.count) 个")
            infoRow("访问策略", value: app.loginRequired ? "需要账户登录" : "允许局域网访客")

            Button {
                Haptics.light()
                app.disconnectServer()
            } label: {
                Label("切换 / 管理主机", systemImage: "arrow.triangle.2.circlepath")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LPTheme.cyan)
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
            }
            .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.cyan), cornerRadius: 14))
        }
        .padding(18)
        .liquidGlassCard(.regular, cornerRadius: 24, shadowRadius: 16)
    }

    // MARK: - Playback Preferences Card

    private var playbackPreferencesCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("播放体验", systemImage: "slider.horizontal.3")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(LPTheme.accentBright)

            Toggle(isOn: $app.autoPlayNext) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("自动连播下一集")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundStyle(LPTheme.textPrimary)
                    Text("视频播放结束时倒计时 5 秒自动续播同目录或队列下一条")
                        .font(.system(size: 12))
                        .foregroundStyle(LPTheme.textSecondary)
                }
            }
            .tint(LPTheme.accent)

            Divider().overlay(Color.white.opacity(0.08))

            HStack {
                Text("默认字幕字号")
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(LPTheme.textPrimary)
                Spacer()
                HStack(spacing: 6) {
                    ForEach(SubtitleSize.allCases) { size in
                        Button {
                            Haptics.selection()
                            app.defaultSubtitleSize = size
                        } label: {
                            Text(size.title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(app.defaultSubtitleSize == size ? LPTheme.accentInk : LPTheme.textPrimary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule().fill(app.defaultSubtitleSize == size ? LPTheme.accent : Color.white.opacity(0.14))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            Toggle(isOn: $app.preferHapticFeedback) {
                Text("触感反馈")
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(LPTheme.textPrimary)
            }
            .tint(LPTheme.accent)

            Divider().overlay(Color.white.opacity(0.08))

            Button {
                AuthenticatedImageCache.shared.clear()
                URLCache.shared.removeAllCachedResponses()
                app.notify("已清理本地封面与缓存")
            } label: {
                Label("清理本地封面缓存", systemImage: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LPTheme.amber)
                    .frame(maxWidth: .infinity)
                    .frame(height: 40)
            }
            .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.amber), cornerRadius: 14))
        }
        .padding(18)
        .liquidGlassCard(.regular, cornerRadius: 24, shadowRadius: 16)
    }

    // MARK: - Admin Host Card

    private var adminHostCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("主机服务状态", systemImage: "cpu")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(LPTheme.indigo)
                Spacer()
                Button {
                    triggerRescan()
                } label: {
                    HStack(spacing: 5) {
                        if isRequestingScan || app.scan.running {
                            ProgressView().tint(LPTheme.accentBright).scaleEffect(0.75)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text(app.scan.running ? "扫描中" : "重新扫描")
                    }
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(LPTheme.accentBright)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                }
                .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.accent)))
                .disabled(isRequestingScan || app.scan.running)
            }

            if let status = adminStatus {
                infoRow("FFmpeg", value: status.ffmpeg ? "可用" : "未找到")
                infoRow("FFprobe", value: status.ffprobe ? "可用" : "未找到")
                infoRow("HEVC 解码器", value: status.playback.probing ? "正在试解码…" : LPFormat.hevcDecoderDisplayName(status.playback.hevcDecoder))
                infoRow("转码编码器", value: status.playback.probing ? "正在试编码…" : LPFormat.encoderDisplayName(status.playback.encoder))
                infoRow("数据目录", value: status.data)
            } else {
                HStack {
                    ProgressView().tint(LPTheme.accentBright)
                    Text("正在读取主机状态…")
                        .font(.system(size: 13))
                        .foregroundStyle(LPTheme.textSecondary)
                }
            }
        }
        .padding(18)
        .liquidGlassCard(.regular, cornerRadius: 24, shadowRadius: 16)
    }

    private func infoRow(_ label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 13.5))
                .foregroundStyle(LPTheme.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 13.5, weight: .medium))
                .foregroundStyle(LPTheme.textPrimary)
                .multilineTextAlignment(.trailing)
        }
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
                app.notify("已通知主机重新扫描媒体库")
            } catch {
                app.notify(error.localizedDescription, isError: true)
            }
            isRequestingScan = false
        }
    }
}
