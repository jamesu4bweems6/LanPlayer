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
                        .padding(.horizontal, 16)

                    if app.scan.running {
                        ScanProgressBanner(scan: app.scan)
                            .padding(.horizontal, 16)
                    }

                    if let errorMessage, home == nil {
                        errorPanel(errorMessage)
                            .padding(.horizontal, 16)
                    } else if let home {
                        if home.libraries.isEmpty {
                            emptyLibraryState
                                .padding(.horizontal, 16)
                        } else {
                            // 1. 我的媒体
                            VStack(alignment: .leading, spacing: 12) {
                                GlassSectionHeader(title: "我的媒体", actionTitle: "全部") {
                                    onSelectTab(.libraries)
                                }
                                .padding(.horizontal, 16)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 12) {
                                        ForEach(home.libraries) { lib in
                                            NavigationLink(value: lib) {
                                                LibraryGlassTile(library: lib)
                                                    .frame(width: 168)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }

                            // 2. 继续观看
                            if !home.continueWatching.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    GlassSectionHeader(title: "继续观看", actionTitle: "记录") {
                                        onSelectTab(.collections)
                                    }
                                    .padding(.horizontal, 16)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        LazyHStack(spacing: 14) {
                                            ForEach(home.continueWatching) { video in
                                                Button {
                                                    Haptics.medium()
                                                    app.play(videoID: video.id, startAtZero: false)
                                                } label: {
                                                    VideoGlassCard(video: video, isPoster: false, showResumeBadge: true)
                                                        .frame(width: 244)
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
                                        .padding(.horizontal, 16)
                                    }
                                }
                            }

                            // 3. 我的收藏
                            if !home.favorites.isEmpty {
                                VStack(alignment: .leading, spacing: 12) {
                                    GlassSectionHeader(title: "我的收藏", actionTitle: "查看") {
                                        onSelectTab(.collections)
                                    }
                                    .padding(.horizontal, 16)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        LazyHStack(spacing: 14) {
                                            ForEach(home.favorites) { video in
                                                NavigationLink(value: video) {
                                                    VideoGlassCard(video: video, isPoster: false)
                                                        .frame(width: 220)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                        .padding(.horizontal, 16)
                                    }
                                }
                            }

                            // 4. 各媒体库最近添加
                            ForEach(home.libraries) { lib in
                                if let items = home.latest[String(lib.id)], !items.isEmpty {
                                    let usePoster = (lib.kind == "movie")
                                    VStack(alignment: .leading, spacing: 12) {
                                        NavigationLink(value: lib) {
                                            HStack(spacing: 10) {
                                                Text("最近添加 · \(lib.name)")
                                                    .font(.system(size: 19, weight: .bold))
                                                    .foregroundStyle(LPTheme.textPrimary)
                                                    .lineLimit(1)
                                                Spacer(minLength: 8)
                                                HStack(spacing: 3) {
                                                    Text("更多")
                                                    Image(systemName: "chevron.right")
                                                        .font(.system(size: 10.5, weight: .bold))
                                                }
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .foregroundStyle(LPTheme.accentBright)
                                                .padding(.horizontal, 11)
                                                .padding(.vertical, 5)
                                                .background(Capsule().fill(LPTheme.accent.opacity(0.16)))
                                                .overlay(Capsule().stroke(LPTheme.accent.opacity(0.45), lineWidth: 0.9))
                                            }
                                        }
                                        .buttonStyle(.plain)
                                        .padding(.horizontal, 16)

                                        ScrollView(.horizontal, showsIndicators: false) {
                                            LazyHStack(spacing: 12) {
                                                ForEach(items) { video in
                                                    NavigationLink(value: video) {
                                                        VideoGlassCard(video: video, isPoster: usePoster)
                                                            .frame(width: usePoster ? 136 : 216)
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                            }
                                            .padding(.horizontal, 16)
                                        }
                                    }
                                }
                            }
                        }
                    } else if isLoading {
                        homeSkeleton
                            .padding(.horizontal, 16)
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .refreshable {
                await app.syncLibraries(force: true)
                await loadHome()
            }
        }
        .toolbar(.hidden, for: .navigationBar)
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

            VStack(alignment: .leading, spacing: 2) {
                Text("LanPlayer")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(LPTheme.textPrimary)
                if let host = app.serverStore.activeServer?.hostDisplay {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(LPTheme.accentBright)
                            .frame(width: 6, height: 6)
                        Text(host)
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(LPTheme.textSecondary)
                            .lineLimit(1)
                    }
                }
            }

            Spacer(minLength: 8)

            if app.authenticated {
                Button {
                    Haptics.light()
                    onSelectTab(.settings)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: app.user.admin ? "crown.fill" : "person.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(app.user.admin ? LPTheme.amber : LPTheme.accentBright)
                        Text(app.user.name)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(LPTheme.textPrimary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 13)
                    .frame(height: 36)
                }
                .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.accent), floating: true))
            } else {
                Button {
                    Haptics.light()
                    app.showAuthSheet = true
                } label: {
                    Label("登录", systemImage: "person.badge.key.fill")
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                }
                .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 18))
            }
        }
    }

    private var emptyLibraryState: some View {
        VStack(spacing: 14) {
            TintedIconCircle(systemName: "film.stack", color: LPTheme.accentBright, size: 64, iconSize: 28)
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
                Button {
                    app.showAuthSheet = true
                } label: {
                    Text("登录账户")
                        .padding(.horizontal, 28)
                        .frame(height: 44)
                }
                .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 16))
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .liquidGlassCard(.regular, cornerRadius: 24)
    }

    private func errorPanel(_ message: String) -> some View {
        VStack(spacing: 14) {
            TintedIconCircle(systemName: "wifi.exclamationmark", color: LPTheme.danger, size: 58, iconSize: 26)
            Text(message)
                .font(.system(size: 14))
                .foregroundStyle(LPTheme.textPrimary)
                .multilineTextAlignment(.center)
            Button {
                Task { await loadHome() }
            } label: {
                Text("重新加载")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LPTheme.accentBright)
                    .padding(.horizontal, 24)
                    .frame(height: 42)
            }
            .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.accent), cornerRadius: 14))
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .liquidGlassCard(.regular, cornerRadius: 22)
    }

    private var homeSkeleton: some View {
        VStack(alignment: .leading, spacing: 18) {
            RoundedRectangle(cornerRadius: 8)
                .fill(LPTheme.accent.opacity(0.14))
                .frame(width: 110, height: 22)
            HStack(spacing: 12) {
                ForEach(0..<2, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 20)
                        .fill(Color.white.opacity(0.08))
                        .frame(height: 112)
                }
            }
            RoundedRectangle(cornerRadius: 8)
                .fill(LPTheme.accent.opacity(0.14))
                .frame(width: 140, height: 22)
            RoundedRectangle(cornerRadius: 18)
                .fill(Color.white.opacity(0.08))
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
