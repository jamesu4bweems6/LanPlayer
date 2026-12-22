import SwiftUI

/// 影片详情页：模糊海报背景 + 液态玻璃行动按钮、元数据卡与同目录推荐
struct VideoDetailView: View {
    @EnvironmentObject private var app: AppState

    let videoID: Int64
    var initialVideo: VideoItem? = nil

    @State private var video: VideoItem?
    @State private var related: [VideoItem] = []
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?
    @State private var isTogglingFavorite: Bool = false

    private var currentVideo: VideoItem? {
        video ?? initialVideo
    }

    private var library: LibraryItem? {
        guard let libID = currentVideo?.library else { return nil }
        return app.libraries.first { $0.id == libID }
    }

    var body: some View {
        ZStack {
            LiquidAmbientBackground(intensity: 0.85)

            // 封面动态虚化氛围背景
            if let v = currentVideo, v.cover > 0 {
                AuthenticatedCoverView(videoID: v.id, coverVersion: v.cover, contentMode: .fill)
                    .ignoresSafeArea()
                    .blur(radius: 42)
                    .opacity(0.28)
                    .overlay(
                        LinearGradient(
                            colors: [LPTheme.bgDeep.opacity(0.35), LPTheme.bgDeep.opacity(0.88), LPTheme.bgDeep],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .ignoresSafeArea()
                    )
            }

            if let errorMessage, currentVideo == nil {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 36))
                        .foregroundStyle(LPTheme.textSecondary)
                    Text(errorMessage)
                        .font(.system(size: 14))
                        .foregroundStyle(LPTheme.textSecondary)
                        .multilineTextAlignment(.center)
                    Button("重试") {
                        Task { await loadDetail() }
                    }
                    .padding(.horizontal, 22)
                    .frame(height: 40)
                    .buttonStyle(LiquidGlassButtonStyle(variant: .regular))
                }
                .padding(24)
            } else if let v = currentVideo {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        heroArtwork(v)
                        mainInfoCard(v)
                        technicalSpecsCard(v)

                        if !related.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                GlassSectionHeader(title: "同一文件夹")
                                    .padding(.horizontal, 18)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 14) {
                                        ForEach(related) { item in
                                            NavigationLink(value: item) {
                                                VideoGlassCard(video: item, isPoster: false)
                                                    .frame(width: 210)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 18)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 100)
                }
            } else if isLoading {
                ProgressView()
                    .tint(LPTheme.accentBright)
                    .scaleEffect(1.2)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(videoID)-\(app.refreshToken)") {
            await loadDetail()
        }
    }

    @ViewBuilder
    private func heroArtwork(_ v: VideoItem) -> some View {
        ZStack(alignment: .bottomLeading) {
            if v.hasPoster {
                HStack {
                    Spacer()
                    AuthenticatedCoverView(videoID: v.id, coverVersion: v.cover, contentMode: .fill)
                        .frame(width: 210, height: 315)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(Color.white.opacity(0.28), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.55), radius: 24, y: 12)
                    Spacer()
                }
                .padding(.top, 8)
            } else {
                ZStack {
                    AuthenticatedCoverView(videoID: v.id, coverVersion: v.cover, contentMode: .fill)
                        .aspectRatio(16 / 9, contentMode: .fill)
                        .frame(maxWidth: .infinity)
                        .clipped()

                    LinearGradient(
                        colors: [.clear, Color.black.opacity(0.55)],
                        startPoint: .center,
                        endPoint: .bottom
                    )

                    Button {
                        Haptics.medium()
                        app.play(videoID: v.id, startAtZero: false)
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(LPTheme.accentInk)
                            .frame(width: 66, height: 66)
                            .background(Circle().fill(LPTheme.brandGradient))
                            .overlay(Circle().stroke(Color.white.opacity(0.5), lineWidth: 1.2))
                            .shadow(color: LPTheme.accent.opacity(0.55), radius: 18, y: 6)
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .stroke(Color.white.opacity(0.24), lineWidth: 0.9)
                )
                .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
                .padding(.horizontal, 18)
                .padding(.top, 6)
            }
        }
    }

    private func mainInfoCard(_ v: VideoItem) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // 所属库和文件夹路径
            if let library {
                HStack(spacing: 6) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(LPTheme.accentBright)
                    Text(v.folder.isEmpty ? library.name : "\(library.name) / \(v.folder)")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(LPTheme.textSecondary)
                        .lineLimit(1)
                }
            }

            Text(v.title)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(LPTheme.textPrimary)

            // 元数据液态胶囊群
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    if !v.year.isEmpty {
                        GlassBadge(text: v.year, variant: .clear)
                    }
                    if !v.rating.isEmpty {
                        GlassBadge(text: v.rating, icon: "star.fill", tint: LPTheme.amber, variant: .clear)
                    }
                    if let res = v.resolutionLabel {
                        GlassBadge(text: res, tint: LPTheme.accentBright, variant: .tinted(LPTheme.accent))
                    }
                    if !v.fileExtension.isEmpty {
                        GlassBadge(text: v.fileExtension.uppercased(), variant: .clear)
                    }
                    if v.duration > 0 {
                        GlassBadge(text: LPFormat.duration(v.duration), icon: "clock", variant: .clear)
                    }
                    if v.size > 0 {
                        GlassBadge(text: LPFormat.fileSize(v.size), variant: .clear)
                    }
                    if v.ended {
                        GlassBadge(text: "已看完", icon: "checkmark.circle.fill", tint: LPTheme.accentBright, variant: .clear)
                    }
                }
            }

            if !v.genre.isEmpty {
                Text(v.genre)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(LPTheme.accentBright.opacity(0.9))
            }

            if !v.plot.isEmpty {
                Text(v.plot)
                    .font(.system(size: 14.5))
                    .lineSpacing(4)
                    .foregroundStyle(LPTheme.textPrimary.opacity(0.9))
            }

            // 进度条（若正在观看）
            if v.canResume && v.duration > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("上次观看到 \(LPFormat.duration(v.position))")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(LPTheme.accentBright)
                        Spacer()
                        Text("\(Int((v.progressRatio * 100).rounded()))%")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(LPTheme.textSecondary)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.16))
                            Capsule()
                                .fill(LPTheme.brandGradient)
                                .frame(width: geo.size.width * CGFloat(v.progressRatio))
                        }
                    }
                    .frame(height: 5)
                }
                .padding(.top, 2)
            }

            // 主行动按钮区
            VStack(spacing: 10) {
                Button {
                    Haptics.medium()
                    app.play(videoID: v.id, startAtZero: false)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                        Text(v.canResume ? "继续播放 · \(LPFormat.duration(v.position))" : "立即播放")
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                }
                .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 16))

                LiquidGlassContainer(spacing: 10) {
                    HStack(spacing: 10) {
                        if v.canResume {
                            Button {
                                Haptics.light()
                                app.play(videoID: v.id, startAtZero: true)
                            } label: {
                                Label("从头播放", systemImage: "arrow.counterclockwise")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(LPTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                            }
                            .buttonStyle(LiquidGlassButtonStyle(variant: .clear, cornerRadius: 14))
                        }

                        Button {
                            toggleFavorite(v)
                        } label: {
                            Label(v.favorite ? "已收藏" : "收藏", systemImage: v.favorite ? "heart.fill" : "heart")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(v.favorite ? Color(red: 1.0, green: 0.45, blue: 0.52) : LPTheme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(variant: v.favorite ? .tinted(Color(red: 1.0, green: 0.35, blue: 0.45)) : .clear, cornerRadius: 14))
                        .disabled(isTogglingFavorite)
                    }
                }
            }
            .padding(.top, 4)
        }
        .padding(18)
        .liquidGlassCard(.regular, cornerRadius: 24, shadowRadius: 18)
        .padding(.horizontal, 18)
    }

    private func technicalSpecsCard(_ v: VideoItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("视频信息")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(LPTheme.textPrimary)

            specRow(label: "文件名", value: v.fileName)
            if !v.codec.isEmpty {
                let dims = (v.width > 0 && v.height > 0) ? " · \(v.width) × \(v.height)" : ""
                specRow(label: "视频流", value: "\(v.codec.uppercased())\(dims)")
            }
            if !v.audio.isEmpty {
                specRow(label: "音频流", value: v.audio.uppercased())
            }
            specRow(label: "文件大小", value: LPFormat.fileSize(v.size))
            specRow(label: "添加时间", value: LPFormat.date(v.added))
        }
        .padding(18)
        .liquidGlassCard(.regular, cornerRadius: 22, shadowRadius: 14)
        .padding(.horizontal, 18)
    }

    private func specRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(LPTheme.textSecondary)
                .frame(width: 68, alignment: .leading)
            Text(value)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(LPTheme.textPrimary)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func loadDetail() async {
        isLoading = true
        errorMessage = nil
        do {
            let res = try await app.api.fetchVideoDetail(id: videoID)
            video = res.item
            related = res.related
        } catch let err as APIError where err.isUnauthorized {
            app.handleSessionExpired()
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func toggleFavorite(_ v: VideoItem) {
        guard app.authenticated else {
            app.showAuthSheet = true
            return
        }
        isTogglingFavorite = true
        let nextValue = !v.favorite
        Task {
            do {
                try await app.api.setFavorite(videoID: v.id, isFavorite: nextValue)
                video?.favorite = nextValue
                app.notify(nextValue ? "已加入我的收藏" : "已取消收藏")
                app.triggerRefresh()
            } catch let err as APIError where err.isUnauthorized {
                app.handleSessionExpired()
            } catch {
                app.notify(error.localizedDescription, isError: true)
            }
            isTogglingFavorite = false
        }
    }
}
