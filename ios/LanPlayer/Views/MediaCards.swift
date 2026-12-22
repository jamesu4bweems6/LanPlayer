import SwiftUI

/// 液态玻璃媒体库磁贴（按库类型区分色彩主题：电影=靛紫、剧集=科技青、个人视频=翡翠、锁定=琥珀）
struct LibraryGlassTile: View {
    let library: LibraryItem

    private var themeColor: Color {
        LPTheme.libraryTint(kind: library.kind, locked: library.locked)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                TintedIconCircle(
                    systemName: library.locked ? "lock.fill" : library.kindIcon,
                    color: themeColor,
                    size: 40,
                    iconSize: 18
                )

                Spacer()

                if library.protected {
                    Image(systemName: library.locked ? "lock.shield.fill" : "lock.open.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(library.locked ? LPTheme.amber : LPTheme.accentBright)
                        .padding(6)
                        .background(Circle().fill((library.locked ? LPTheme.amber : LPTheme.accent).opacity(0.18)))
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(library.name)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(LPTheme.textPrimary)
                    .lineLimit(1)

                Text(library.locked ? "需要 PIN 解锁" : "\(library.kindDisplayName) · \(library.count) 项")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(library.locked ? LPTheme.amber : LPTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard(.tinted(themeColor.opacity(0.45)), cornerRadius: 20, shadowRadius: 12)
    }
}

/// 液态玻璃视频卡片：严格锁死宽高比防止网格溢出，高对比彩色语义微标，等高底部标题区
struct VideoGlassCard: View {
    let video: VideoItem
    var isPoster: Bool = false
    var showResumeBadge: Bool = false

    private var aspectRatio: CGFloat {
        isPoster ? (2.0 / 3.0) : (16.0 / 9.0)
    }

    private var subtitleText: String {
        if !video.year.isEmpty { return video.year }
        if let folder = video.lastFolderName { return folder }
        if !video.codec.isEmpty { return video.codec.uppercased() }
        return " "
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Color.clear
                .aspectRatio(aspectRatio, contentMode: .fit)
                .overlay {
                    AuthenticatedCoverView(
                        videoID: video.id,
                        coverVersion: video.cover,
                        contentMode: .fill,
                        placeholderIcon: isPoster ? "film.stack" : "play.rectangle"
                    )
                }
                .overlay {
                    LinearGradient(
                        colors: [Color.black.opacity(0.18), .clear, Color.black.opacity(0.78)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .overlay(alignment: .top) {
                    HStack(spacing: 6) {
                        if let res = video.resolutionLabel {
                            GlassBadge(
                                text: res,
                                tint: LPTheme.accentBright,
                                backgroundColor: Color(red: 0.05, green: 0.16, blue: 0.09).opacity(0.82),
                                variant: .tinted(LPTheme.accent)
                            )
                        }
                        Spacer(minLength: 4)
                        if video.favorite {
                            Image(systemName: "heart.fill")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(LPTheme.coral)
                                .padding(6)
                                .background(Circle().fill(Color.black.opacity(0.58)))
                                .overlay(Circle().stroke(LPTheme.coral.opacity(0.55), lineWidth: 0.8))
                        }
                    }
                    .padding(8)
                }
                .overlay(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            if showResumeBadge && video.canResume {
                                GlassBadge(
                                    text: "续播 \(LPFormat.duration(video.position))",
                                    icon: "play.fill",
                                    tint: LPTheme.accentInk,
                                    backgroundColor: LPTheme.accentBright,
                                    variant: .prominent
                                )
                            } else if !video.rating.isEmpty {
                                GlassBadge(
                                    text: video.rating,
                                    icon: "star.fill",
                                    tint: LPTheme.amber,
                                    backgroundColor: Color(red: 0.18, green: 0.13, blue: 0.03).opacity(0.82),
                                    variant: .tinted(LPTheme.amber)
                                )
                            } else if video.ended {
                                GlassBadge(
                                    text: "已看完",
                                    icon: "checkmark",
                                    tint: LPTheme.accentBright,
                                    backgroundColor: Color(red: 0.05, green: 0.16, blue: 0.09).opacity(0.82),
                                    variant: .tinted(LPTheme.accent)
                                )
                            }
                            Spacer(minLength: 4)
                            if video.duration > 0 {
                                Text(LPFormat.duration(video.duration))
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(Color.black.opacity(0.72)))
                                    .overlay(Capsule().stroke(Color.white.opacity(0.18), lineWidth: 0.6))
                            }
                        }

                        if video.progressRatio > 0.01 {
                            GeometryReader { bar in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.28))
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
                .clipShape(RoundedRectangle(cornerRadius: LPTheme.posterCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: LPTheme.posterCornerRadius, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [.white.opacity(0.32), .white.opacity(0.06), LPTheme.accent.opacity(0.24)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: 0.9
                        )
                )
                .shadow(color: .black.opacity(0.38), radius: 10, y: 5)

            VStack(alignment: .leading, spacing: 2) {
                Text(video.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(LPTheme.textPrimary)
                    .lineLimit(1)

                Text(subtitleText)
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
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(LPTheme.accentBright)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .liquidGlassCard(.tinted(LPTheme.accent), cornerRadius: 16, shadowRadius: 8)
        }
    }
}

/// 首页区块标题栏
struct GlassSectionHeader: View {
    let title: String
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(title)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(LPTheme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 8)
            if let actionTitle, let onAction {
                Button {
                    Haptics.light()
                    onAction()
                } label: {
                    HStack(spacing: 3) {
                        Text(actionTitle)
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
                .buttonStyle(.plain)
            }
        }
    }
}
