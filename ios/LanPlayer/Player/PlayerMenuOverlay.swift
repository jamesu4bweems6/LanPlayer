import SwiftUI

/// 播放器设置浮层（横屏右侧面板 / 竖屏底部抽屉，采用干净克制的原生暗色玻璃列表）
struct PlayerMenuOverlay: View {
    @ObservedObject var vm: PlayerViewModel
    let tab: PlayerMenuTab
    let isLandscape: Bool

    private let speeds: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]

    var body: some View {
        ZStack(alignment: isLandscape ? .trailing : .bottom) {
            Color.black.opacity(0.42)
                .ignoresSafeArea()
                .onTapGesture { vm.closeMenu() }

            panelContent
                .frame(
                    maxWidth: isLandscape ? 328 : .infinity,
                    maxHeight: isLandscape ? .infinity : 440
                )
                .liquidGlassCard(.regular, cornerRadius: 22, shadowRadius: 24)
                .padding(isLandscape ? .all : [.horizontal, .bottom], isLandscape ? 14 : 12)
                .transition(
                    isLandscape
                    ? .move(edge: .trailing).combined(with: .opacity)
                    : .move(edge: .bottom).combined(with: .opacity)
                )
        }
    }

    private var panelContent: some View {
        VStack(spacing: 0) {
            HStack {
                Text(menuTitle)
                    .font(.system(size: 16.5, weight: .semibold))
                    .foregroundStyle(LPTheme.textPrimary)
                Spacer()
                Button {
                    Haptics.light()
                    vm.closeMenu()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LPTheme.textSecondary)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 12)

            Divider().overlay(LPTheme.hairline)

            ScrollView {
                VStack(spacing: 8) {
                    switch tab {
                    case .quality:
                        qualitySection
                    case .audio:
                        audioSection
                    case .subtitles:
                        subtitleSection
                    case .speed:
                        speedSection
                    case .aspect:
                        aspectSection
                    case .playlist:
                        playlistSection
                    }
                }
                .padding(14)
            }
        }
    }

    private var menuTitle: String {
        switch tab {
        case .quality: return "画质"
        case .audio: return "音轨"
        case .subtitles: return "字幕"
        case .speed: return "倍速"
        case .aspect: return "画面比例"
        case .playlist: return "播放列表（\(vm.playlistOrder.count)）"
        }
    }

    @ViewBuilder
    private var qualitySection: some View {
        if !vm.activeModeBadge.isEmpty {
            HStack {
                Text("当前路径")
                    .font(.system(size: 12.5))
                    .foregroundStyle(LPTheme.textSecondary)
                Spacer()
                Text(vm.activeModeBadge)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(LPTheme.accent)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06)))
        }

        ForEach(PlaybackQuality.allCases) { option in
            let disabled = option.isTranscodePreset && !vm.canTranscodeCurrent
            menuRow(
                title: option.title,
                subtitle: disabled ? "主机暂不支持转码" : option.subtitle,
                isSelected: vm.activeQuality == option,
                disabled: disabled
            ) {
                vm.closeMenu()
                vm.selectQuality(option)
            }
        }
    }

    @ViewBuilder
    private var audioSection: some View {
        if vm.info.audio.isEmpty {
            emptyHint("没有可选音轨")
        } else {
            if vm.activeQuality == .original && vm.info.video == "hevc" {
                Text("HEVC 原画保留默认音轨，切换音轨请先选「自动」。")
                    .font(.system(size: 12))
                    .foregroundStyle(LPTheme.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 10).fill(LPTheme.warning.opacity(0.10)))
            }

            ForEach(vm.info.audio) { track in
                menuRow(
                    title: track.displayName,
                    subtitle: track.isDefault ? "默认音轨" : nil,
                    isSelected: vm.selectedAudioID == track.id,
                    disabled: false
                ) {
                    vm.closeMenu()
                    vm.selectAudio(trackID: track.id)
                }
            }
        }
    }

    @ViewBuilder
    private var subtitleSection: some View {
        VStack(spacing: 10) {
            HStack {
                Text("字号")
                    .font(.system(size: 13.5))
                    .foregroundStyle(LPTheme.textSecondary)
                Spacer()
                Picker("字幕字号", selection: Binding(
                    get: { vm.subtitleSize },
                    set: { vm.setSubtitleSize($0) }
                )) {
                    ForEach(SubtitleSize.allCases) { size in
                        Text(size.title).tag(size)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 156)
            }

            if vm.selectedSubtitleID != nil {
                Divider().overlay(LPTheme.hairline)
                HStack {
                    Text("时间偏移")
                        .font(.system(size: 13.5))
                        .foregroundStyle(LPTheme.textSecondary)
                    Spacer()
                    HStack(spacing: 8) {
                        offsetButton("-0.5s") { vm.adjustSubtitleOffset(by: -0.5) }
                        Button {
                            Haptics.light()
                            vm.adjustSubtitleOffset(by: -vm.subtitleOffset)
                        } label: {
                            let sign = vm.subtitleOffset > 0 ? "+" : ""
                            Text("\(sign)\(String(format: "%.1f", vm.subtitleOffset))s")
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(vm.subtitleOffset == 0 ? LPTheme.textSecondary : LPTheme.accent)
                                .frame(minWidth: 48)
                        }
                        .buttonStyle(.plain)
                        offsetButton("+0.5s") { vm.adjustSubtitleOffset(by: 0.5) }
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))

        menuRow(title: "关闭字幕", subtitle: nil, isSelected: vm.selectedSubtitleID == nil, disabled: false) {
            vm.closeMenu()
            vm.selectSubtitle(trackID: nil)
        }

        if vm.info.subtitles.isEmpty {
            emptyHint("未发现可用字幕")
        } else {
            ForEach(vm.info.subtitles) { track in
                menuRow(
                    title: track.displayName,
                    subtitle: !track.supported ? "图形字幕暂不支持" : (track.external ? "外挂字幕" : "内嵌字幕"),
                    isSelected: vm.selectedSubtitleID == track.id,
                    disabled: !track.supported
                ) {
                    vm.closeMenu()
                    vm.selectSubtitle(trackID: track.id)
                }
            }
        }
    }

    private func offsetButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.light()
            action()
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(LPTheme.textPrimary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.10)))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var speedSection: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            ForEach(speeds, id: \.self) { value in
                let isSelected = abs(vm.playbackSpeed - value) < 0.01
                let label = value == floor(value) ? "\(Int(value))×" : String(format: "%.2g×", value)
                Button {
                    Haptics.selection()
                    vm.setSpeed(value)
                    vm.closeMenu()
                } label: {
                    Text(label)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(isSelected ? LPTheme.accentInk : LPTheme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(isSelected ? LPTheme.accent : Color.white.opacity(0.08))
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var aspectSection: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            ForEach(AspectMode.allCases) { mode in
                let isSelected = vm.aspectMode == mode
                Button {
                    Haptics.selection()
                    vm.selectAspect(mode)
                } label: {
                    HStack {
                        Text(mode.title)
                            .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .bold))
                        }
                    }
                    .foregroundStyle(isSelected ? LPTheme.accent : LPTheme.textPrimary)
                    .padding(.horizontal, 13)
                    .frame(height: 42)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(isSelected ? LPTheme.accent.opacity(0.16) : Color.white.opacity(0.07))
                    )
                }
                .buttonStyle(.plain)
            }
        }

        VStack(spacing: 8) {
            HStack {
                Text("画面缩放")
                    .font(.system(size: 13.5))
                    .foregroundStyle(LPTheme.textSecondary)
                Spacer()
                Text("\(Int((vm.zoomScale * 100).rounded()))%")
                    .font(.system(size: 13, weight: .semibold, design: .monospaced))
                    .foregroundStyle(LPTheme.textPrimary)
                if abs(vm.zoomScale - 1.0) >= 0.01 {
                    Button("重置") {
                        Haptics.light()
                        vm.setZoom(1.0)
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(LPTheme.accent)
                    .buttonStyle(.plain)
                }
            }

            Slider(
                value: Binding(
                    get: { Double(vm.zoomScale) },
                    set: { vm.setZoom(CGFloat($0), announce: false) }
                ),
                in: 0.5...2.0,
                step: 0.05
            )
            .tint(LPTheme.accent)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
    }

    @ViewBuilder
    private var playlistSection: some View {
        HStack(spacing: 8) {
            Button {
                Haptics.selection()
                vm.toggleShuffle()
            } label: {
                Label(vm.isShuffled ? "随机播放" : "顺序播放", systemImage: vm.isShuffled ? "shuffle" : "repeat")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(vm.isShuffled ? LPTheme.accent : LPTheme.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 10).fill(vm.isShuffled ? LPTheme.accent.opacity(0.16) : Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)

            Button {
                Haptics.selection()
                vm.toggleAutoPlayNext()
            } label: {
                Label(vm.autoPlayNext ? "自动连播 开" : "自动连播 关", systemImage: "play.square.stack")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(vm.autoPlayNext ? LPTheme.accent : LPTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 36)
                    .background(RoundedRectangle(cornerRadius: 10).fill(vm.autoPlayNext ? LPTheme.accent.opacity(0.16) : Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
        }

        if vm.playlistOrder.isEmpty {
            emptyHint("当前列表仅有本视频")
        } else {
            ForEach(Array(vm.playlistOrder.enumerated()), id: \.element.id) { idx, entry in
                let isCurrent = idx == vm.currentIndex
                menuRow(
                    title: "\(idx + 1). \(entry.title)",
                    subtitle: isCurrent ? "正在播放" : nil,
                    isSelected: isCurrent,
                    disabled: false
                ) {
                    vm.closeMenu()
                    if !isCurrent { vm.jumpToIndex(idx) }
                }
            }
        }
    }

    private func menuRow(
        title: String,
        subtitle: String?,
        isSelected: Bool,
        disabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            guard !disabled else { return }
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(disabled ? LPTheme.textTertiary : (isSelected ? LPTheme.accent : LPTheme.textPrimary))
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(LPTheme.textSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 8)
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(LPTheme.accent)
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? LPTheme.accent.opacity(0.14) : Color.white.opacity(0.06))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13.5))
            .foregroundStyle(LPTheme.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
    }
}
