import SwiftUI

/// Apple TV 风格影片详情页：开放通透的视觉呼吸感、干净元数据行与原生态分组信息卡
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
            LiquidAmbientBackground()

            if let errorMessage, currentVideo == nil {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 32, weight: .light))
                        .foregroundStyle(LPTheme.textSecondary)
                    Text(errorMessage)
                        .font(.system(size: 14))
                        .foregroundStyle(LPTheme.textSecondary)
                        .multilineTextAlignment(.center)
                    Button {
                        Task { await loadDetail() }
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
            } else if let v = currentVideo {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        heroArtwork(v)
                        mainDetailSection(v)
                        technicalSpecsSection(v)

                        if !related.isEmpty {
                            VStack(alignment: .leading, spacing: 11) {
                                GlassSectionHeader(title: "同一文件夹")
                                    .padding(.horizontal, 16)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    LazyHStack(spacing: 12) {
                                        ForEach(related) { item in
                                            NavigationLink(value: item) {
                                                VideoGlassCard(video: item, isPoster: false)
                                                    .frame(width: 204)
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
                    .padding(.top, 8)
                    .padding(.bottom, 36)
                }
            } else if isLoading {
                ProgressView()
                    .tint(LPTheme.accent)
            }
        }
        .background {
            if let v = currentVideo, v.cover > 0 {
                GeometryReader { geo in
                    AuthenticatedCoverView(videoID: v.id, coverVersion: v.cover, contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: 48)
                        .opacity(0.28)
                        .overlay(
                            LinearGradient(
                                colors: [LPTheme.bgCanvas.opacity(0.35), LPTheme.bgCanvas.opacity(0.88), LPTheme.bgCanvas],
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
                    .frame(width: 196, height: 294)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: 0.6)
                    )
                    .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
                Spacer()
            }
            .padding(.top, 4)
        } else {
            Button {
                Haptics.medium()
                app.play(videoID: v.id, startAtZero: false)
            } label: {
                Color.clear
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay {
                        AuthenticatedCoverView(videoID: v.id, coverVersion: v.cover, contentMode: .fill)
                    }
                    .overlay {
                        Color.black.opacity(0.18)
                    }
                    .overlay {
                        Image(systemName: "play.fill")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 60, height: 60)
                            .liquidGlass(.regular, in: Circle(), interactive: true, shadowRadius: 12, floating: true)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 0.6)
                    )
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
        }
    }

    private func mainDetailSection(_ v: VideoItem) -> some View {
        VStack(alignment: v.hasPoster ? .center : .leading, spacing: 12) {
            if let library {
                Text(v.folder.isEmpty ? library.name : "\(library.name) / \(v.folder)")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(LPTheme.textSecondary)
                    .lineLimit(1)
            }

            Text(v.title)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(LPTheme.textPrimary)
                .multilineTextAlignment(v.hasPoster ? .center : .leading)
                .fixedSize(horizontal: false, vertical: true)

            // 简洁干净的单行元数据（告别满屏彩色药丸）
            HStack(spacing: 6) {
                if !v.rating.isEmpty {
                    HStack(spacing: 3) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(LPTheme.star)
                        Text(v.rating)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(LPTheme.textPrimary)
                    }
                }
                let metaText = metadataParts(for: v).joined(separator: " · ")
                if !metaText.isEmpty {
                    if !v.rating.isEmpty {
                        Text("·").foregroundStyle(LPTheme.textTertiary)
                    }
                    Text(metaText)
                        .font(.system(size: 13))
                        .foregroundStyle(LPTheme.textSecondary)
                }
            }
            .multilineTextAlignment(v.hasPoster ? .center : .leading)

            if !v.genre.isEmpty {
                Text(v.genre)
                    .font(.system(size: 13))
                    .foregroundStyle(LPTheme.textSecondary)
                    .multilineTextAlignment(v.hasPoster ? .center : .leading)
            }

            if v.canResume && v.duration > 0 {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text("上次看到 \(LPFormat.duration(v.position))")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(LPTheme.accent)
                        Spacer()
                        Text("\(Int((v.progressRatio * 100).rounded()))%")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(LPTheme.textSecondary)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.14))
                            Capsule()
                                .fill(LPTheme.accent)
                                .frame(width: geo.size.width * CGFloat(v.progressRatio))
                        }
                    }
                    .frame(height: 4)
                }
                .padding(.top, 2)
            }

            // 行动按钮组
            VStack(spacing: 10) {
                Button {
                    Haptics.medium()
                    app.play(videoID: v.id, startAtZero: false)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "play.fill")
                        Text(v.canResume ? "继续播放 · \(LPFormat.duration(v.position))" : "播放")
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                }
                .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 14))

                HStack(spacing: 10) {
                    if v.canResume {
                        Button {
                            Haptics.light()
                            app.play(videoID: v.id, startAtZero: true)
                        } label: {
                            Label("从头播放", systemImage: "arrow.counterclockwise")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(LPTheme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(variant: .regular, cornerRadius: 12))
                    }

                    Button {
                        toggleFavorite(v)
                    } label: {
                        Label(v.favorite ? "已收藏" : "收藏", systemImage: v.favorite ? "heart.fill" : "heart")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(v.favorite ? LPTheme.favorite : LPTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                    }
                    .buttonStyle(LiquidGlassButtonStyle(variant: .regular, cornerRadius: 12))
                    .disabled(isTogglingFavorite)
                }
            }
            .padding(.top, 6)

            if !v.plot.isEmpty {
                Text(v.plot)
                    .font(.system(size: 14.5))
                    .lineSpacing(4.5)
                    .foregroundStyle(LPTheme.textPrimary.opacity(0.88))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 6)
            }
        }
        .padding(.horizontal, 16)
    }

    private func technicalSpecsSection(_ v: VideoItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("文件信息")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(LPTheme.textSecondary)
                .padding(.horizontal, 20)

            VStack(spacing: 0) {
                specRow(label: "文件名", value: v.fileName)
                if !v.codec.isEmpty {
                    Divider().overlay(LPTheme.hairline).padding(.leading, 16)
                    let dims = (v.width > 0 && v.height > 0) ? " · \(v.width)×\(v.height)" : ""
                    specRow(label: "视频", value: "\(v.codec.uppercased())\(dims)")
                }
                if !v.audio.isEmpty {
                    Divider().overlay(LPTheme.hairline).padding(.leading, 16)
                    specRow(label: "音频", value: v.audio.uppercased())
                }
                Divider().overlay(LPTheme.hairline).padding(.leading, 16)
                specRow(label: "大小", value: LPFormat.fileSize(v.size))
                Divider().overlay(LPTheme.hairline).padding(.leading, 16)
                specRow(label: "添加时间", value: LPFormat.date(v.added))
            }
            .liquidGlassCard(.regular, cornerRadius: 16)
            .padding(.horizontal, 16)
        }
    }

    private func specRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(LPTheme.textSecondary)
            Spacer(minLength: 12)
            Text(value)
                .font(.system(size: 14))
                .foregroundStyle(LPTheme.textPrimary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func metadataParts(for v: VideoItem) -> [String] {
        var list: [String] = []
        if !v.year.isEmpty { list.append(v.year) }
        if let res = v.resolutionLabel { list.append(res) }
        if !v.fileExtension.isEmpty { list.append(v.fileExtension.uppercased()) }
        if v.duration > 0 { list.append(LPFormat.duration(v.duration)) }
        if v.ended { list.append("已看完") }
        return list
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
                app.notify(nextValue ? "已加入收藏" : "已取消收藏")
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
