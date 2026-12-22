import SwiftUI

/// 首页：克制清晰的 Apple TV 媒体流式布局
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
                VStack(alignment: .leading, spacing: 26) {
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
                            VStack(alignment: .leading, spacing: 11) {
                                GlassSectionHeader(title: "我的媒体", actionTitle: "全部") {
                                    onSelectTab(.libraries)
                                }
                                .padding(.horizontal, 16)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 12) {
                                        ForEach(home.libraries) { lib in
                                            NavigationLink(value: lib) {
                                                LibraryGlassTile(library: lib)
                                                    .frame(width: 162)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                                .scrollClipDisabled()
                            }

                            // 2. 继续观看
                            if !home.continueWatching.isEmpty {
                                VStack(alignment: .leading, spacing: 11) {
                                    GlassSectionHeader(title: "继续观看", actionTitle: "记录") {
                                        onSelectTab(.collections)
                                    }
                                    .padding(.horizontal, 16)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        LazyHStack(spacing: 12) {
                                            ForEach(home.continueWatching) { video in
                                                Button {
                                                    Haptics.medium()
                                                    app.play(videoID: video.id, startAtZero: false)
                                                } label: {
                                                    VideoGlassCard(video: video, isPoster: false, showResumeInfo: true)
                                                        .frame(width: 242)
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
                                    .scrollClipDisabled()
                                }
                            }

                            // 3. 我的收藏
                            if !home.favorites.isEmpty {
                                VStack(alignment: .leading, spacing: 11) {
                                    GlassSectionHeader(title: "我的收藏", actionTitle: "全部") {
                                        onSelectTab(.collections)
                                    }
                                    .padding(.horizontal, 16)

                                    ScrollView(.horizontal, showsIndicators: false) {
                                        LazyHStack(spacing: 12) {
                                            ForEach(home.favorites) { video in
                                                NavigationLink(value: video) {
                                                    VideoGlassCard(video: video, isPoster: false)
                                                        .frame(width: 214)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                        .padding(.horizontal, 16)
                                    }
                                    .scrollClipDisabled()
                                }
                            }

                            // 4. 各媒体库最近添加
                            ForEach(home.libraries) { lib in
                                if let items = home.latest[String(lib.id)], !items.isEmpty {
                                    let usePoster = (lib.kind == "movie")
                                    VStack(alignment: .leading, spacing: 11) {
                                        NavigationLink(value: lib) {
                                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                                Text(lib.name)
                                                    .font(.system(size: 20, weight: .bold))
                                                    .foregroundStyle(LPTheme.textPrimary)
                                                    .lineLimit(1)
                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 13, weight: .semibold))
                                                    .foregroundStyle(LPTheme.textSecondary)
                                                Spacer()
                                            }
                                        }
                                        .buttonStyle(.plain)
                                        .padding(.horizontal, 16)

                                        ScrollView(.horizontal, showsIndicators: false) {
                                            LazyHStack(spacing: 12) {
                                                ForEach(items) { video in
                                                    NavigationLink(value: video) {
                                                        VideoGlassCard(video: video, isPoster: usePoster)
                                                            .frame(width: usePoster ? 132 : 210)
                                                    }
                                                    .buttonStyle(.plain)
                                                }
                                            }
                                            .padding(.horizontal, 16)
                                        }
                                        .scrollClipDisabled()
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
        HStack(spacing: 11) {
            LanPlayerLogoMark(size: 32)

            VStack(alignment: .leading, spacing: 1) {
                Text("LanPlayer")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(LPTheme.textPrimary)
                if let host = app.serverStore.activeServer?.hostDisplay {
                    Text(host)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(LPTheme.textSecondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if app.authenticated {
                Button {
                    Haptics.light()
                    onSelectTab(.settings)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: app.user.admin ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(LPTheme.accent)
                        Text(app.user.name)
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(LPTheme.textPrimary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 34)
                }
                .buttonStyle(LiquidGlassButtonStyle(variant: .regular, floating: true))
            } else {
                Button {
                    Haptics.light()
                    app.showAuthSheet = true
                } label: {
                    Text("登录")
                        .font(.system(size: 13.5, weight: .semibold))
                        .padding(.horizontal, 15)
                        .frame(height: 34)
                }
                .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 17))
            }
        }
    }

    private var emptyLibraryState: some View {
        VStack(spacing: 12) {
            Image(systemName: "film.stack")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(LPTheme.textSecondary)
            Text("暂无可访问的媒体库")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(LPTheme.textPrimary)
            Text(app.authenticated
                 ? (app.user.admin ? "请在主机管理后台添加视频目录并扫描。" : "请联系管理员为「\(app.user.name)」分配媒体库。")
                 : "登录账户以查看授权媒体库与个人收藏。")
                .font(.system(size: 13.5))
                .foregroundStyle(LPTheme.textSecondary)
                .multilineTextAlignment(.center)
            if !app.authenticated {
                Button {
                    app.showAuthSheet = true
                } label: {
                    Text("登录账户")
                        .padding(.horizontal, 26)
                        .frame(height: 42)
                }
                .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 12))
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 36)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .liquidGlassCard(.regular, cornerRadius: 18)
    }

    private func errorPanel(_ message: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 30))
                .foregroundStyle(LPTheme.textSecondary)
            Text(message)
                .font(.system(size: 13.5))
                .foregroundStyle(LPTheme.textSecondary)
                .multilineTextAlignment(.center)
            Button {
                Task { await loadHome() }
            } label: {
                Text("重试")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(LPTheme.textPrimary)
                    .padding(.horizontal, 22)
                    .frame(height: 38)
            }
            .buttonStyle(LiquidGlassButtonStyle(variant: .regular, cornerRadius: 10))
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .liquidGlassCard(.regular, cornerRadius: 18)
    }

    private var homeSkeleton: some View {
        VStack(alignment: .leading, spacing: 18) {
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.white.opacity(0.08))
                .frame(width: 96, height: 20)
            HStack(spacing: 12) {
                ForEach(0..<2, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color.white.opacity(0.06))
                        .frame(height: 104)
                }
            }
            RoundedRectangle(cornerRadius: 6)
                .fill(Color.white.opacity(0.08))
                .frame(width: 120, height: 20)
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.white.opacity(0.06))
                .frame(height: 150)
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
