import SwiftUI

/// 播放器悬浮液态玻璃菜单（横屏为右侧悬浮面板，竖屏为底部玻璃抽屉）
struct PlayerMenuOverlay: View {
    @ObservedObject var vm: PlayerViewModel
    let tab: PlayerMenuTab
    let isLandscape: Bool

    private let speeds: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]

    var body: some View {
        ZStack(alignment: isLandscape ? .trailing : .bottom) {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture { vm.closeMenu() }

            panelContent
                .frame(
                    maxWidth: isLandscape ? 340 : .infinity,
                    maxHeight: isLandscape ? .infinity : 460
                )
                .liquidGlassCard(.regular, cornerRadius: 26, shadowRadius: 28)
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
            // 标题栏
            HStack {
                Text(menuTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(LPTheme.textPrimary)
                Spacer()
                GlassIconButton(systemName: "xmark", size: 32, iconSize: 13, variant: .regular, floating: false) {
                    vm.closeMenu()
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 12)

            Divider().overlay(Color.white.opacity(0.10))

            ScrollView {
                VStack(spacing: 10) {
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
                .padding(16)
            }
        }
    }

    private var menuTitle: String {
        switch tab {
        case .quality: return "画质"
        case .audio: return "音轨"
        case .subtitles: return "字幕"
        case .speed: return "倍速"
        case .aspect: return "画面比例与缩放"
        case .playlist: return "播放列表 (\(vm.playlistOrder.count))"
        }
    }

    // MARK: - Quality Menu

    @ViewBuilder
    private var qualitySection: some View {
        if !vm.activeModeBadge.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "waveform.path.ecg")
                    .foregroundStyle(LPTheme.accentBright)
                Text("当前路径：\(vm.activeModeBadge)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(LPTheme.textPrimary)
                Spacer()
            }
            .padding(12)
            .liquidGlassCard(.tinted(LPTheme.accent.opacity(0.5)), cornerRadius: 14, shadowRadius: 0)
        }

        ForEach(PlaybackQuality.allCases) { option in
            let disabled = option.isTranscodePreset && !vm.canTranscodeCurrent
            menuRow(
                title: option.title,
                subtitle: disabled ? "主机暂不支持实时转码或无转码权限" : option.subtitle,
                isSelected: vm.activeQuality == option,
                disabled: disabled
            ) {
                vm.closeMenu()
                vm.selectQuality(option)
            }
        }
    }

    // MARK: - Audio Menu

    @ViewBuilder
    private var audioSection: some View {
        if vm.info.audio.isEmpty {
            emptyHint("当前视频未检测到可选音轨")
        } else {
            if vm.activeQuality == .original && vm.info.video == "hevc" {
                Text("HEVC 原画模式固定使用默认音轨；如需切换音轨，请先将画质切为「自动」。")
                    .font(.system(size: 12))
                    .foregroundStyle(LPTheme.amber)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .liquidGlassCard(.clear, cornerRadius: 12, shadowRadius: 0)
            }

            ForEach(vm.info.audio) { track in
                menuRow(
                    title: track.displayName,
                    subtitle: track.isDefault ? "默认音轨" : "内嵌音轨",
                    isSelected: vm.selectedAudioID == track.id,
                    disabled: false
                ) {
                    vm.closeMenu()
                    vm.selectAudio(trackID: track.id)
                }
            }
        }
    }

    // MARK: - Subtitle Menu

    @ViewBuilder
    private var subtitleSection: some View {
        // 字号与时间偏移工具卡
        VStack(spacing: 12) {
            HStack {
                Text("字幕字号")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(LPTheme.textSecondary)
                Spacer()
                HStack(spacing: 6) {
                    ForEach(SubtitleSize.allCases) { size in
                        Button {
                            Haptics.selection()
                            vm.setSubtitleSize(size)
                        } label: {
                            Text(size.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(vm.subtitleSize == size ? LPTheme.accentInk : LPTheme.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule()
                                        .fill(vm.subtitleSize == size ? LPTheme.accent : Color.white.opacity(0.14))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if vm.selectedSubtitleID != nil {
                Divider().overlay(Color.white.opacity(0.08))
                HStack {
                    Text("时间偏移")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(LPTheme.textSecondary)
                    Spacer()
                    HStack(spacing: 8) {
                        Button {
                            Haptics.light()
                            vm.adjustSubtitleOffset(by: -0.5)
                        } label: {
                            Text("-0.5s")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(variant: .clear))

                        Button {
                            Haptics.light()
                            vm.adjustSubtitleOffset(by: -vm.subtitleOffset)
                        } label: {
                            let sign = vm.subtitleOffset > 0 ? "+" : ""
                            Text("\(sign)\(String(format: "%.1f", vm.subtitleOffset))s")
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(vm.subtitleOffset == 0 ? LPTheme.textSecondary : LPTheme.accentBright)
                                .frame(minWidth: 52)
                        }

                        Button {
                            Haptics.light()
                            vm.adjustSubtitleOffset(by: 0.5)
                        } label: {
                            Text("+0.5s")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(variant: .clear))
                    }
                }
            }
        }
        .padding(12)
        .liquidGlassCard(.clear, cornerRadius: 16, shadowRadius: 0)

        menuRow(
            title: "关闭字幕",
            subtitle: nil,
            isSelected: vm.selectedSubtitleID == nil,
            disabled: false
        ) {
            vm.closeMenu()
            vm.selectSubtitle(trackID: nil)
        }

        if vm.info.subtitles.isEmpty {
            emptyHint("未发现内嵌文字或同目录外挂字幕")
        } else {
            ForEach(vm.info.subtitles) { track in
                menuRow(
                    title: track.displayName,
                    subtitle: !track.supported ? "图形字幕暂不支持" : (track.external ? "外挂字幕文件" : "内嵌文字轨"),
                    isSelected: vm.selectedSubtitleID == track.id,
                    disabled: !track.supported
                ) {
                    vm.closeMenu()
                    vm.selectSubtitle(trackID: track.id)
                }
            }
        }
    }

    // MARK: - Speed Menu

    @ViewBuilder
    private var speedSection: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            ForEach(speeds, id: \.self) { value in
                let isSelected = abs(vm.playbackSpeed - value) < 0.01
                let label = value == floor(value) ? "\(Int(value))×" : String(format: "%.2g×", value)
                Button {
                    Haptics.selection()
                    vm.setSpeed(value)
                    vm.closeMenu()
                } label: {
                    Text(label)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(isSelected ? LPTheme.accentInk : LPTheme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(LPTheme.brandGradient)
                            }
                        }
                }
                .buttonStyle(LiquidGlassButtonStyle(variant: isSelected ? .prominent : .clear, cornerRadius: 14))
            }
        }
    }

    // MARK: - Aspect & Zoom Menu

    @ViewBuilder
    private var aspectSection: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            ForEach(AspectMode.allCases) { mode in
                let isSelected = vm.aspectMode == mode
                Button {
                    Haptics.selection()
                    vm.selectAspect(mode)
                } label: {
                    HStack {
                        Text(mode.title)
                            .font(.system(size: 14, weight: .semibold))
                        Spacer()
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 15))
                        }
                    }
                    .foregroundStyle(isSelected ? LPTheme.accentBright : LPTheme.textPrimary)
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                }
                .buttonStyle(LiquidGlassButtonStyle(variant: isSelected ? .tinted(LPTheme.accent) : .clear, cornerRadius: 14))
            }
        }

        VStack(spacing: 10) {
            HStack {
                Text("画面缩放")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(LPTheme.textSecondary)
                Spacer()
                Text("\(Int((vm.zoomScale * 100).rounded()))%")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(LPTheme.accentBright)
                if abs(vm.zoomScale - 1.0) >= 0.01 {
                    Button("重置") {
                        Haptics.light()
                        vm.setZoom(1.0)
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(LPTheme.textPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .liquidGlassCapsule(.clear, shadowRadius: 0)
                }
            }

            HStack(spacing: 12) {
                Image(systemName: "minus.magnifyingglass")
                    .foregroundStyle(LPTheme.textSecondary)
                Slider(
                    value: Binding(
                        get: { Double(vm.zoomScale) },
                        set: { vm.setZoom(CGFloat($0), announce: false) }
                    ),
                    in: 0.5...2.0,
                    step: 0.05
                )
                .tint(LPTheme.accent)
                Image(systemName: "plus.magnifyingglass")
                    .foregroundStyle(LPTheme.textSecondary)
            }
            Text("也可在播放画面上双指捏合自由缩放")
                .font(.system(size: 11))
                .foregroundStyle(LPTheme.textSecondary)
        }
        .padding(14)
        .liquidGlassCard(.clear, cornerRadius: 16, shadowRadius: 0)
    }

    // MARK: - Playlist Menu

    @ViewBuilder
    private var playlistSection: some View {
        HStack(spacing: 10) {
            Button {
                Haptics.selection()
                vm.toggleShuffle()
            } label: {
                Label(vm.isShuffled ? "随机播放" : "顺序播放", systemImage: vm.isShuffled ? "shuffle" : "repeat")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(vm.isShuffled ? LPTheme.accentBright : LPTheme.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
            }
            .buttonStyle(LiquidGlassButtonStyle(variant: vm.isShuffled ? .tinted(LPTheme.accent) : .clear, cornerRadius: 12))

            Button {
                Haptics.selection()
                vm.toggleAutoPlayNext()
            } label: {
                Label(vm.autoPlayNext ? "自动连播 开" : "自动连播 关", systemImage: "play.square.stack")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(vm.autoPlayNext ? LPTheme.accentBright : LPTheme.textSecondary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
            }
            .buttonStyle(LiquidGlassButtonStyle(variant: vm.autoPlayNext ? .tinted(LPTheme.accent) : .clear, cornerRadius: 12))
        }

        if vm.playlistOrder.isEmpty {
            emptyHint("当前播放列表只有本视频")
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

    // MARK: - Shared Row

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
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(disabled ? LPTheme.textSecondary.opacity(0.5) : (isSelected ? LPTheme.accentBright : LPTheme.textPrimary))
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
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(LPTheme.accentBright)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .liquidGlassCard(isSelected ? .tinted(LPTheme.accent) : .clear, cornerRadius: 14, shadowRadius: 0)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1)
    }

    private func emptyHint(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13))
            .foregroundStyle(LPTheme.textSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
    }
}
