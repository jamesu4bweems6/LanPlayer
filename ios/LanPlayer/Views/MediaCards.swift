import SwiftUI

/// 克制原生质感的媒体库卡片（无多余圆框与霓虹边框）
struct LibraryGlassTile: View {
    let library: LibraryItem

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                Image(systemName: library.locked ? "lock.fill" : library.kindIcon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(library.locked ? LPTheme.warning : LPTheme.accent)

                Spacer()

                if library.protected {
                    Image(systemName: library.locked ? "lock.fill" : "lock.open")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(library.locked ? LPTheme.warning : LPTheme.textSecondary)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(library.name)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(LPTheme.textPrimary)
                    .lineLimit(1)

                Text(library.locked ? "需要 PIN 解锁" : "\(library.kindDisplayName) · \(library.count)")
                    .font(.system(size: 12))
                    .foregroundStyle(library.locked ? LPTheme.warning : LPTheme.textSecondary)
                    .lineLimit(1)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .liquidGlassCard(.regular, cornerRadius: LPTheme.cardCornerRadius)
    }
}

/// 极简影院级视频卡片（把画面完全留给封面本身，告别四角贴满大药丸）
struct VideoGlassCard: View {
    let video: VideoItem
    var isPoster: Bool = false
    var showResumeInfo: Bool = false

    private var aspectRatio: CGFloat {
        isPoster ? (2.0 / 3.0) : (16.0 / 9.0)
    }

    private var secondaryLine: String {
        if showResumeInfo && video.canResume {
            let remaining = max(0, video.duration - video.position)
            return remaining > 0 ? "已看 \(LPFormat.duration(video.position)) · 剩 \(LPFormat.duration(remaining))" : "已看 \(LPFormat.duration(video.position))"
        }
        var parts: [String] = []
        if !video.year.isEmpty { parts.append(video.year) }
        if !video.rating.isEmpty { parts.append("★ \(video.rating)") }
        if let res = video.resolutionLabel, parts.count < 2 { parts.append(res) }
        if parts.isEmpty, let folder = video.lastFolderName { parts.append(folder) }
        if parts.isEmpty, !video.codec.isEmpty { parts.append(video.codec.uppercased()) }
        return parts.isEmpty ? " " : parts.joined(separator: " · ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Color.clear
                .aspectRatio(aspectRatio, contentMode: .fit)
                .overlay {
                    AuthenticatedCoverView(
                        videoID: video.id,
                        coverVersion: video.cover,
                        contentMode: .fill,
                        placeholderIcon: isPoster ? "film" : "play.rectangle"
                    )
                }
                .overlay {
                    // 仅在底部做轻微渐变承托时长文字与进度细线
                    LinearGradient(
                        colors: [.clear, .clear, Color.black.opacity(0.62)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .overlay(alignment: .topTrailing) {
                    if video.favorite {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(LPTheme.favorite)
                            .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
                            .padding(8)
                    }
                }
                .overlay(alignment: .bottom) {
                    VStack(spacing: 5) {
                        HStack {
                            if video.ended && !showResumeInfo {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(LPTheme.accent)
                                    .shadow(color: .black.opacity(0.6), radius: 2)
                            }
                            Spacer()
                            if video.duration > 0 {
                                Text(LPFormat.duration(video.duration))
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.white.opacity(0.95))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2.5)
                                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.black.opacity(0.62)))
                            }
                        }
                        .padding(.horizontal, 7)

                        if video.progressRatio > 0.01 {
                            GeometryReader { bar in
                                ZStack(alignment: .leading) {
                                    Rectangle().fill(Color.white.opacity(0.24))
                                    Rectangle()
                                        .fill(LPTheme.accent)
                                        .frame(width: bar.size.width * CGFloat(video.progressRatio))
                                }
                            }
                            .frame(height: 3)
                        }
                    }
                    .padding(.bottom, video.progressRatio > 0.01 ? 0 : 6)
                }
                .clipShape(RoundedRectangle(cornerRadius: LPTheme.posterCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: LPTheme.posterCornerRadius, style: .continuous)
                        .stroke(Color.white.opacity(0.10), lineWidth: 0.5)
                )

            VStack(alignment: .leading, spacing: 2) {
                Text(video.title)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(LPTheme.textPrimary)
                    .lineLimit(1)

                Text(secondaryLine)
                    .font(.system(size: 11.5))
                    .foregroundStyle(LPTheme.textSecondary)
                    .lineLimit(1)
            }
        }
    }
}

/// 后台扫描状态细条
struct ScanProgressBanner: View {
    let scan: ScanState

    var body: some View {
        if scan.running {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(LPTheme.accent)
                    .scaleEffect(0.85)
                Text(scan.library.isEmpty ? "正在扫描媒体库…" : "正在扫描「\(scan.library)」")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(LPTheme.textPrimary)
                    .lineLimit(1)
                Spacer()
                if scan.total > 0 {
                    Text("\(scan.done)/\(scan.total)")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(LPTheme.textSecondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .liquidGlassCard(.regular, cornerRadius: 12)
        }
    }
}

/// Apple TV 风格简洁区块标题（无多余胶囊框）
struct GlassSectionHeader: View {
    let title: String
    var actionTitle: String? = nil
    var onAction: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title)
                .font(.system(size: 20, weight: .bold))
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
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(LPTheme.textSecondary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
