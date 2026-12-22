import SwiftUI

/// 影片详情页：安全边界模糊海报背景 + 着色液态玻璃行动按钮、元数据卡与同目录推荐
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

            if let errorMessage, currentVideo == nil {
                VStack(spacing: 14) {
                    TintedIconCircle(systemName: "exclamationmark.triangle", color: LPTheme.amber, size: 58, iconSize: 26)
                    Text(errorMessage)
                        .font(.system(size: 14))
                        .foregroundStyle(LPTheme.textSecondary)
                        .multilineTextAlignment(.center)
                    Button {
                        Task { await loadDetail() }
                    } label: {
                        Text("重试")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(LPTheme.accentBright)
                            .padding(.horizontal, 24)
                            .frame(height: 42)
                    }
                    .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.accent), cornerRadius: 14))
                }
                .padding(24)
            } else if let v = currentVideo {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        heroArtwork(v)
                        mainInfoCard(v)
                        technicalSpecsCard(v)

                        if !related.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                GlassSectionHeader(title: "同一文件夹")
                                    .padding(.horizontal, 16)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 12) {
                                        ForEach(related) { item in
                                            NavigationLink(value: item) {
                                                VideoGlassCard(video: item, isPoster: false)
                                                    .frame(width: 206)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                }
                            }
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
            } else if isLoading {
                ProgressView()
                    .tint(LPTheme.accentBright)
                    .scaleEffect(1.2)
            }
        }
        // 将动态虚化封面置于 .background 中，绝不撑大主内容宽度
        .background {
            if let v = currentVideo, v.cover > 0 {
                GeometryReader { geo in
                    AuthenticatedCoverView(videoID: v.id, coverVersion: v.cover, contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 40)
                        .opacity(0.32)
                        .overlay(
                            LinearGradient(
                                colors: [LPTheme.bgDeep.opacity(0.35), LPTheme.bgDeep.opacity(0.86), LPTheme.bgDeep],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .clipped()
                }
                .ignoresSafeArea()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(videoID)-\(app.refreshToken)") {
            await loadDetail()
        }
    }

    @ViewBuilder
    private func heroArtwork(_ v: VideoItem) -> some View {
        if v.hasPoster {
            HStack {
                Spacer()
                AuthenticatedCoverView(videoID: v.id, coverVersion: v.cover, contentMode: .fill)
                    .frame(width: 200, height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Color.white.opacity(0.32), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.55), radius: 22, y: 10)
                Spacer()
            }
        } else {
            Color.clear
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    AuthenticatedCoverView(videoID: v.id, coverVersion: v.cover, contentMode: .fill)
                }
                .overlay {
                    LinearGradient(
                        colors: [.clear, Color.black.opacity(0.55)],
                        startPoint: .center,
                        endPoint: .bottom
                    )
                }
                .overlay {
                    Button {
                        Haptics.medium()
                        app.play(videoID: v.id, startAtZero: false)
                    } label: {
                        Image(systemName: "play.fill")
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(LPTheme.accentInk)
                            .frame(width: 64, height: 64)
                            .background(Circle().fill(LPTheme.brandGradient))
                            .overlay(Circle().stroke(Color.white.opacity(0.55), lineWidth: 1.2))
                            .shadow(color: LPTheme.accent.opacity(0.55), radius: 16, y: 6)
                    }
                    .buttonStyle(.plain)
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(Color.white.opacity(0.28), lineWidth: 1.0)
                )
                .shadow(color: .black.opacity(0.45), radius: 16, y: 8)
                .padding(.horizontal, 16)
        }
    }

    private func mainInfoCard(_ v: VideoItem) -> some View {
        VStack(alignment: .leading, spacing: 14) {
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
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(LPTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    if !v.year.isEmpty {
                        GlassBadge(text: v.year, tint: LPTheme.textPrimary, variant: .regular)
                    }
                    if !v.rating.isEmpty {
                        GlassBadge(text: v.rating, icon: "star.fill", tint: LPTheme.amber, variant: .tinted(LPTheme.amber))
                    }
                    if let res = v.resolutionLabel {
                        GlassBadge(text: res, tint: LPTheme.accentBright, variant: .tinted(LPTheme.accent))
                    }
                    if !v.fileExtension.isEmpty {
                        GlassBadge(text: v.fileExtension.uppercased(), tint: LPTheme.cyan, variant: .tinted(LPTheme.cyan))
                    }
                    if v.duration > 0 {
                        GlassBadge(text: LPFormat.duration(v.duration), icon: "clock", tint: LPTheme.textPrimary, variant: .regular)
                    }
                    if v.size > 0 {
                        GlassBadge(text: LPFormat.fileSize(v.size), tint: LPTheme.textSecondary, variant: .regular)
                    }
                    if v.ended {
                        GlassBadge(text: "已看完", icon: "checkmark.circle.fill", tint: LPTheme.accentBright, variant: .tinted(LPTheme.accent))
                    }
                }
            }

            if !v.genre.isEmpty {
                Text(v.genre)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(LPTheme.cyan)
            }

            if !v.plot.isEmpty {
                Text(v.plot)
                    .font(.system(size: 14.5))
                    .lineSpacing(4)
                    .foregroundStyle(LPTheme.textPrimary.opacity(0.92))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if v.canResume && v.duration > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("上次观看到 \(LPFormat.duration(v.position))")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(LPTheme.accentBright)
                        Spacer()
                        Text("\(Int((v.progressRatio * 100).rounded()))%")
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle(LPTheme.textSecondary)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.18))
                            Capsule()
                                .fill(LPTheme.brandGradient)
                                .frame(width: geo.size.width * CGFloat(v.progressRatio))
                        }
                    }
                    .frame(height: 5)
                }
                .padding(.top, 2)
            }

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

                HStack(spacing: 10) {
                    if v.canResume {
                        Button {
                            Haptics.light()
                            app.play(videoID: v.id, startAtZero: true)
                        } label: {
                            Label("从头播放", systemImage: "arrow.counterclockwise")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(LPTheme.cyan)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.cyan), cornerRadius: 14))
                    }

                    Button {
                        toggleFavorite(v)
                    } label: {
                        Label(v.favorite ? "已收藏" : "收藏", systemImage: v.favorite ? "heart.fill" : "heart")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(v.favorite ? LPTheme.coral : LPTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                    }
                    .buttonStyle(LiquidGlassButtonStyle(
                        variant: v.favorite ? .tinted(LPTheme.coral) : .regular,
                        cornerRadius: 14
                    ))
                    .disabled(isTogglingFavorite)
                }
            }
            .padding(.top, 4)
        }
        .padding(18)
        .liquidGlassCard(.regular, cornerRadius: 24, shadowRadius: 16)
        .padding(.horizontal, 16)
    }

    private func technicalSpecsCard(_ v: VideoItem) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("视频信息", systemImage: "info.circle.fill")
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(LPTheme.accentBright)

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
        .padding(.horizontal, 16)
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
