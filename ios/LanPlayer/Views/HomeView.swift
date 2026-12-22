import SwiftUI

/// 首页：媒体库快捷入口、继续观看、我的收藏以及各媒体库最近添加
struct HomeView: View {
    @EnvironmentObject private var app: AppState
    let onSelectTab: (AppTab) -> Void

    @State private var home: HomeResponse?
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?
    @State private var contextDetailVideo: VideoItem?

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    topBrandHeader
                        .padding(.horizontal, 18)

                    if app.scan.running {
                        ScanProgressBanner(scan: app.scan)
                            .padding(.horizontal, 18)
                    }

                    if let errorMessage, home == nil {
                        errorPanel(errorMessage)
                            .padding(.horizontal, 18)
                    } else if let home {
                        if home.libraries.isEmpty {
                            emptyLibraryState
                                .padding(.horizontal, 18)
                        } else {
                            // 1. 我的媒体
                            VStack(alignment: .leading, spacing: 12) {
                                GlassSectionHeader(title: "我的媒体", actionTitle: "全部") {
                                    onSelectTab(.libraries)
                                }
                                .padding(.horizontal, 18)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 12) {
                                        ForEach(home.libraries) { lib in
                                            NavigationLink(value: lib) {
                                                LibraryGlassTile(library: lib)
                                                    .frame(width: 172)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 18)
                                }
                            }

                            // 2. 继续观看
                            if !home.continueWatching.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    GlassSectionHeader(title: "继续观看", actionTitle: "记录") {
                                        onSelectTab(.collections)
                                    }
                                    .padding(.horizontal, 18)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 14) {
                                            ForEach(home.continueWatching) { video in
                                                Button {
                                                    Haptics.medium()
                                                    app.play(videoID: video.id, startAtZero: false)
                                                } label: {
                                                    VideoGlassCard(video: video, isPoster: false, showResumeBadge: true)
                                                        .frame(width: 248)
                                                }
                                                .buttonStyle(.plain)
                                                .contextMenu {
                                                    Button {
                                                        app.play(videoID: video.id, startAtZero: false)
                                                    } label: {
                                                        Label("继续播放", systemImage: "play.fill")
                                                    }
                                                    Button {
                                                        app.play(videoID: video.id, startAtZero: true)
                                                    } label: {
                                                        Label("从头播放", systemImage: "arrow.counterclockwise")
                                                    }
                                                    Button {
                                                        contextDetailVideo = video
                                                    } label: {
                                                        Label("查看详情", systemImage: "info.circle")
                                                    }
                                                }
                                            }
                                        }
                                        .padding(.horizontal, 18)
                                    }
                                }
                            }

                            // 3. 我的收藏
                            if !home.favorites.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    GlassSectionHeader(title: "我的收藏", actionTitle: "查看") {
                                        onSelectTab(.collections)
                                    }
                                    .padding(.horizontal, 18)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 14) {
                                            ForEach(home.favorites) { video in
                                                NavigationLink(value: video) {
                                                    VideoGlassCard(video: video, isPoster: false)
                                                        .frame(width: 224)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                        .padding(.horizontal, 18)
                                    }
                                }
                            }

                            // 4. 各媒体库最近添加
                            ForEach(home.libraries) { lib in
                                if let items = home.latest[String(lib.id)], !items.isEmpty {
                                    let usePoster = (lib.kind == "movie")
                                    VStack(alignment: .leading, spacing: 12) {
                                        NavigationLink(value: lib) {
                                            HStack {
                                                Text("最近添加 · \(lib.name)")
                                                    .font(.system(size: 20, weight: .bold))
                                                    .foregroundStyle(LPTheme.textPrimary)
                                                Spacer()
                                                HStack(spacing: 3) {
                                                    Text("更多")
                                                    Image(systemName: "chevron.right")
                                                        .font(.system(size: 11, weight: .bold))
                                                }
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(LPTheme.accentBright)
                                                .padding(.horizontal, 11)
                                                .padding(.vertical, 5)
                                                .liquidGlassCapsule(.clear, shadowRadius: 4)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                        .padding(.horizontal, 18)

                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 14) {
                                                ForEach(items) { video in
                                                    NavigationLink(value: video) {
                                                        VideoGlassCard(video: video, isPoster: usePoster)
                                                            .frame(width: usePoster ? 142 : 220)
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                            }
                                            .padding(.horizontal, 18)
                                        }
                                    }
                                }
                            }
                        }
                    } else if isLoading {
                        homeSkeleton
                            .padding(.horizontal, 18)
                    }
                }
                .padding(.top, 10)
                .padding(.bottom, 110)
            }
            .refreshable {
                await app.syncLibraries(force: true)
                await loadHome()
            }
        }
        .navigationBarHidden(true)
        .navigationDestination(item: $contextDetailVideo) { video in
            VideoDetailView(videoID: video.id, initialVideo: video)
        }
        .task(id: app.refreshToken) {
            await loadHome()
        }
    }

    private var topBrandHeader: some View {
        HStack(spacing: 12) {
            LanPlayerLogoMark(size: 36)

            VStack(alignment: .leading, spacing: 1) {
                Text("LanPlayer")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(LPTheme.textPrimary)
                if let host = app.serverStore.activeServer?.hostDisplay {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(LPTheme.accent)
                            .frame(width: 6, height: 6)
                        Text(host)
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(LPTheme.textSecondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            if app.authenticated {
                Button {
                    onSelectTab(.settings)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: app.user.admin ? "crown.fill" : "person.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(LPTheme.accentBright)
                        Text(app.user.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(LPTheme.textPrimary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 13)
                    .frame(height: 36)
                }
                .buttonStyle(LiquidGlassButtonStyle(variant: .regular))
            } else {
                Button {
                    app.showAuthSheet = true
                } label: {
                    Label("登录", systemImage: "person.badge.key.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LPTheme.accentBright)
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                }
                .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.accent)))
            }
        }
    }

    private var emptyLibraryState: some View {
        VStack(spacing: 14) {
            Image(systemName: "film.stack")
                .font(.system(size: 40))
                .foregroundStyle(LPTheme.accentBright)
            Text("暂无可访问的媒体库")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(LPTheme.textPrimary)
            Text(app.authenticated
                 ? (app.user.admin ? "请在主机管理后台添加视频文件夹并开始扫描。" : "请联系主机管理员为「\(app.user.name)」分配媒体库权限。")
                 : "当前处于访客模式，登录账户可查看授权媒体库与个人收藏。")
                .font(.system(size: 13.5))
                .foregroundStyle(LPTheme.textSecondary)
                .multilineTextAlignment(.center)
            if !app.authenticated {
                Button("登录账户") { app.showAuthSheet = true }
                    .padding(.horizontal, 24)
                    .frame(height: 44)
                    .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 16))
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .liquidGlassCard(.regular, cornerRadius: 24)
    }

    private func errorPanel(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 34))
                .foregroundStyle(LPTheme.danger)
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(LPTheme.textPrimary)
                .multilineTextAlignment(.center)
            Button("重新加载") {
                Task { await loadHome() }
            }
            .padding(.horizontal, 22)
            .frame(height: 42)
            .buttonStyle(LiquidGlassButtonStyle(variant: .regular))
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .liquidGlassCard(.regular, cornerRadius: 22)
    }

    private var homeSkeleton: some View {
        VStack(alignment: .leading, spacing: 18) {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(0.08))
                .frame(width: 110, height: 22)
            HStack(spacing: 12) {
                ForEach(0..<2, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 20)
                        .fill(Color.white.opacity(0.07))
                        .frame(height: 116)
                }
            }
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.white.opacity(0.08))
                .frame(width: 140, height: 22)
            RoundedRectangle(cornerRadius: 18)
                .fill(Color.white.opacity(0.07))
                .frame(height: 160)
        }
    }

    private func loadHome() async {
        isLoading = true
        errorMessage = nil
        do {
            home = try await app.api.fetchHome()
        } catch let err as APIError where err.isUnauthorized {
            app.handleSessionExpired()
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
