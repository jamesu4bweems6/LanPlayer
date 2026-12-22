import SwiftUI
import UIKit

/// 液态玻璃流体时间进度条，支持拖动时悬浮显示服务端视频帧预览卡片
struct LiquidTimelineSlider: View {
    let currentTime: Double
    let duration: Double
    let scrubbingTime: Double?
    let previewImage: UIImage?
    let onScrubChange: (Double) -> Void
    let onScrubCommit: (Double) -> Void

    @State private var isDragging = false

    private var activeTime: Double {
        scrubbingTime ?? currentTime
    }

    private var progress: CGFloat {
        guard duration > 0 else { return 0 }
        return CGFloat(min(max(activeTime / duration, 0), 1))
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let thumbX = progress * width

            ZStack(alignment: .leading) {
                // 悬浮帧预览与时间气泡
                if isDragging, let scrub = scrubbingTime {
                    previewCard(targetTime: scrub)
                        .position(
                            x: clampedPreviewX(thumbX, containerWidth: width),
                            y: previewImage != nil ? -68 : -30
                        )
                        .transition(.scale(scale: 0.9).combined(with: .opacity))
                        .allowsHitTesting(false)
                }

                // 轨道背景
                Capsule()
                    .fill(Color.white.opacity(0.24))
                    .frame(height: isDragging ? 8 : 4)

                // 已播放轨道
                Capsule()
                    .fill(LPTheme.accent)
                    .frame(width: max(isDragging ? 8 : 4, thumbX), height: isDragging ? 8 : 4)

                // 滑块圆珠
                Circle()
                    .fill(Color.white)
                    .frame(width: isDragging ? 16 : 12, height: isDragging ? 16 : 12)
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                    .offset(x: min(max(thumbX - (isDragging ? 8 : 6), 0), max(0, width - (isDragging ? 16 : 12))))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard duration > 0 else { return }
                        if !isDragging {
                            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                                isDragging = true
                            }
                            Haptics.selection()
                        }
                        let ratio = min(max(value.location.x / width, 0), 1)
                        onScrubChange(Double(ratio) * duration)
                    }
                    .onEnded { value in
                        guard duration > 0 else {
                            isDragging = false
                            return
                        }
                        let ratio = min(max(value.location.x / width, 0), 1)
                        let target = Double(ratio) * duration
                        withAnimation(.spring(response: 0.22, dampingFraction: 0.8)) {
                            isDragging = false
                        }
                        onScrubCommit(target)
                    }
            )
            .animation(.spring(response: 0.22, dampingFraction: 0.8), value: isDragging)
        }
        .frame(height: 30)
    }

    @ViewBuilder
    private func previewCard(targetTime: Double) -> some View {
        let delta = targetTime - currentTime
        let deltaSign = delta >= 0 ? "+" : "-"
        let deltaLabel = "\(deltaSign)\(LPFormat.duration(abs(delta)))"

        VStack(spacing: 6) {
            if let previewImage {
                Image(uiImage: previewImage)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 156, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.25), lineWidth: 0.8)
                    )
            }

            HStack(spacing: 6) {
                Text(LPFormat.duration(targetTime))
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(LPTheme.textPrimary)
                Text(deltaLabel)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(LPTheme.accentBright)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
        }
        .padding(previewImage != nil ? 6 : 4)
        .liquidGlassCard(.regular, cornerRadius: 16, shadowRadius: 20)
    }

    private func clampedPreviewX(_ x: CGFloat, containerWidth: CGFloat) -> CGFloat {
        let halfCard: CGFloat = previewImage != nil ? 86 : 58
        return min(max(x, halfCard), max(halfCard, containerWidth - halfCard))
    }
}
