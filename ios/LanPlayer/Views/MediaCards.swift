import SwiftUI

/// 液态玻璃媒体库磁贴
struct LibraryGlassTile: View {
    let library: LibraryItem

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: library.locked ? "lock.fill" : library.kindIcon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(library.locked ? LPTheme.amber : LPTheme.accentBright)
                    .frame(width: 38, height: 38)
                    .liquidGlass(library.locked ? .tinted(LPTheme.amber) : .tinted(LPTheme.accent), in: Circle(), shadowRadius: 6)

                Spacer()

                if library.protected {
                    Image(systemName: library.locked ? "lock.shield" : "lock.open.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(library.locked ? LPTheme.amber : LPTheme.accentBright.opacity(0.85))
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(library.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(LPTheme.textPrimary)
                    .lineLimit(1)

                Text(library.locked ? "需要 PIN 解锁" : "\(library.kindDisplayName) · \(library.count) 项")
                    .font(.system(size: 12))
                    .foregroundStyle(LPTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard(.regular, cornerRadius: 20, interactive: true, shadowRadius: 12)
    }
}

/// 液态玻璃视频卡片（支持横版宽卡与竖版电影海报两种比例）
struct VideoGlassCard: View {
    let video: VideoItem
    var isPoster: Bool = false
    var showResumeBadge: Bool = false
    var onRemoveHistory: (() -> Void)? = nil

    private var aspectRatio: CGFloat {
        isPoster ? (2.0 / 3.0) : (16.0 / 9.0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                AuthenticatedCoverView(
                    videoID: video.id,
                    coverVersion: video.cover,
                    contentMode: .fill,
                    placeholderIcon: isPoster ? "film.stack" : "play.rectangle"
                )
                .aspectRatio(aspectRatio, contentMode: .fill)
                .frame(maxWidth: .infinity)
                .clipped()

                // 底部暗渐变护眼读字层
                LinearGradient(
                    colors: [.clear, .clear, Color.black.opacity(0.72)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // 顶角状态微标
                VStack {
                    HStack(spacing: 6) {
                        if let res = video.resolutionLabel {
                            GlassBadge(text: res, tint: LPTheme.textPrimary, variant: .clear)
                        }
                        Spacer()
                        if video.favorite {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(Color(red: 1.0, green: 0.42, blue: 0.49))
                                .padding(6)
                                .liquidGlass(.clear, in: Circle(), shadowRadius: 4)
                        }
                        if let onRemoveHistory {
                            Button {
                                Haptics.light()
                                onRemoveHistory()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(6)
                                    .liquidGlass(.clear, in: Circle(), shadowRadius: 4)
                            }
                        }
                    }
                    .padding(8)
                    Spacer()
                }

                // 底部时长 / 评分 / 续播进度条
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        if showResumeBadge && video.canResume {
                            GlassBadge(
                                text: "续播 \(LPFormat.duration(video.position))",
                                icon: "play.fill",
                                tint: LPTheme.accentBright,
                                variant: .clear
                            )
                        } else if !video.rating.isEmpty {
                            GlassBadge(
                                text: video.rating,
                                icon: "star.fill",
                                tint: LPTheme.amber,
                                variant: .clear
                            )
                        } else if video.ended {
                            GlassBadge(text: "已看完", icon: "checkmark", tint: LPTheme.accentBright, variant: .clear)
                        }
                        Spacer()
                        if video.duration > 0 {
                            Text(LPFormat.duration(video.duration))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.black.opacity(0.55)))
                        }
                    }

                    if video.progressRatio > 0.01 {
                        GeometryReader { bar in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.white.opacity(0.24))
                                Capsule()
                                    .fill(LPTheme.brandGradient)
                                    .frame(width: bar.size.width * CGFloat(video.progressRatio))
                            }
                        }
                        .frame(height: 3.5)
                    }
                }
                .padding(8)
            }
            .aspectRatio(aspectRatio, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: LPTheme.posterCornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: LPTheme.posterCornerRadius, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [.white.opacity(0.28), .white.opacity(0.05), .white.opacity(0.14)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.85
                    )
            )
            .shadow(color: .black.opacity(0.35), radius: 10, y: 5)

            VStack(alignment: .leading, spacing: 2) {
                Text(video.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LPTheme.textPrimary)
                    .lineLimit(1)

                HStack(spacing: 5) {
                    if !video.year.isEmpty {
                        Text(video.year)
                    }
                    if let folder = video.lastFolderName, video.year.isEmpty {
                        Text(folder)
                    }
                    if !video.codec.isEmpty && video.year.isEmpty && video.lastFolderName == nil {
                        Text(video.codec.uppercased())
                    }
                }
                .font(.system(size: 11.5))
                .foregroundStyle(LPTheme.textSecondary)
                .lineLimit(1)
            }
            .padding(.horizontal, 2)
        }
    }
}

/// 扫描进行中的液态玻璃状态胶囊
struct ScanProgressBanner: View {
    let scan: ScanState

    var body: some View {
        if scan.running {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(LPTheme.accentBright)
                    .scaleEffect(0.85)
                VStack(alignment: .leading, spacing: 2) {
                    Text(scan.library.isEmpty ? "主机正在扫描媒体库…" : "正在扫描「\(scan.library)」")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LPTheme.textPrimary)
                    if scan.total > 0 {
                        Text("已处理 \(scan.done) / \(scan.total)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(LPTheme.accentBright)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .liquidGlassCard(.tinted(LPTheme.accent.opacity(0.45)), cornerRadius: 16, shadowRadius: 8)
        }
    }
}

/// 首页区块标题栏
struct GlassSectionHeader: View {
    let title: String
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .center) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(LPTheme.textPrimary)
            Spacer()
            if let actionTitle, let onAction {
                Button {
                    Haptics.light()
                    onAction()
                } label: {
                    HStack(spacing: 3) {
                        Text(actionTitle)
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
        }
    }
}
