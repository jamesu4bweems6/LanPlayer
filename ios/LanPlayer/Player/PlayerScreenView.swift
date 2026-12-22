import SwiftUI

/// 全屏原生液态玻璃播放器页面
struct PlayerScreenView: View {
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    let request: PlaybackRequest

    @StateObject private var vm = PlayerViewModel()
    @ObservedObject private var orientation = OrientationManager.shared

    var body: some View {
        GeometryReader { geo in
            let isLandscape = geo.size.width > geo.size.height
            let showChrome = vm.activeMenu == nil && (vm.controlsVisible || !vm.isPlaying || vm.scrubbingTime != nil || vm.errorMessage != nil)

            ZStack {
                Color.black.ignoresSafeArea()

                // 1. 原生 AVPlayer 视频渲染层（含比例、缩放与 PiP）
                VideoSurfaceRepresentable(
                    player: vm.player,
                    aspectMode: vm.aspectMode,
                    zoomScale: vm.zoomScale,
                    naturalVideoSize: vm.naturalVideoSize
                ) { surface in
                    vm.bindSurface(surface)
                }
                .ignoresSafeArea()

                // 2. 多手势交互层
                PlayerGestureRepresentable(viewModel: vm)
                    .ignoresSafeArea()

                // 3. 悬浮液态玻璃字幕层（自动避让底部控制栏）
                if !vm.activeCaptionText.isEmpty {
                    VStack {
                        Spacer()
                        Text(vm.activeCaptionText)
                            .font(.system(size: vm.subtitleSize.fontSize, weight: .semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .shadow(color: .black.opacity(0.85), radius: 3, y: 1)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .liquidGlassCard(.clear, cornerRadius: 14, shadowRadius: 10)
                            .padding(.horizontal, 28)
                            .padding(.bottom, showChrome ? (isLandscape ? 128 : 168) : (isLandscape ? 26 : 56))
                            .animation(.easeInOut(duration: 0.22), value: showChrome)
                    }
                    .allowsHitTesting(false)
                }

                // 4. 控制栏上下柔光渐变遮罩（提升玻璃文字可读性）
                if showChrome {
                    VStack(spacing: 0) {
                        LinearGradient(
                            colors: [Color.black.opacity(0.68), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: isLandscape ? 112 : 140)
                        Spacer()
                        LinearGradient(
                            colors: [.clear, Color.black.opacity(0.76)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: isLandscape ? 160 : 210)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }

                // 5. 顶栏与底栏液态玻璃控制群组
                if showChrome {
                    VStack(spacing: 0) {
                        topGlassBar(isLandscape: isLandscape)
                        Spacer()
                        bottomGlassDock(isLandscape: isLandscape)
                    }
                    .padding(.horizontal, isLandscape ? 18 : 14)
                    .padding(.vertical, isLandscape ? 10 : 8)
                    .transition(.opacity.combined(with: .scale(scale: 0.99)))
                }

                // 6. 中心状态反馈层（加载动画、倍速胶囊、手势提示、亮度/音量 HUD、错误重试）
                centerFeedbackLayer

                // 7. 片尾 5 秒自动连播倒计时玻璃卡
                if vm.nextCountdown > 0, let next = vm.nextEntry {
                    upNextOverlay(entry: next, seconds: vm.nextCountdown)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // 8. 液态玻璃设置浮层菜单
                if let activeMenu = vm.activeMenu {
                    PlayerMenuOverlay(vm: vm, tab: activeMenu, isLandscape: isLandscape)
                }
            }
            .animation(.easeInOut(duration: 0.22), value: showChrome)
            .animation(.spring(response: 0.3, dampingFraction: 0.85), value: vm.activeMenu)
        }
        .statusBarHidden(!vm.controlsVisible)
        .persistentSystemOverlays(vm.controlsVisible ? .automatic : .hidden)
        .task {
            vm.bind(app: app)
            await vm.start(request: request)
        }
        .onDisappear {
            vm.teardown()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                Task { await vm.saveProgress(ended: false) }
                if !vm.isPiPActive {
                    vm.pausePlayback(saveNow: false)
                }
            }
        }
    }

    // MARK: - Top Liquid Glass Bar

    private func topGlassBar(isLandscape: Bool) -> some View {
        LiquidGlassContainer(spacing: 10) {
            HStack(spacing: 10) {
                GlassIconButton(systemName: "chevron.backward", size: 40, iconSize: 17, variant: .clear) {
                    closePlayer()
                }

                // 标题与当前流状态胶囊
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vm.item?.title ?? "正在准备播放…")
                            .font(.system(size: isLandscape ? 15 : 14, weight: .semibold))
                            .foregroundStyle(LPTheme.textPrimary)
                            .lineLimit(1)

                        HStack(spacing: 6) {
                            if let folder = vm.item?.lastFolderName {
                                Text(folder)
                                    .font(.system(size: 11))
                                    .foregroundStyle(LPTheme.textSecondary)
                                    .lineLimit(1)
                            }
                            if !vm.activeModeBadge.isEmpty {
                                Text(vm.activeModeBadge)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(LPTheme.accentBright)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(LPTheme.accent.opacity(0.18)))
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .frame(height: 40)
                .liquidGlassCapsule(.clear, shadowRadius: 8)

                // AirPlay 隔空播放按钮
                AirPlayRoutePicker()
                    .frame(width: 40, height: 40)
                    .liquidGlass(.clear, in: Circle(), interactive: true, shadowRadius: 8)

                // 原生画中画按钮
                if vm.isPiPSupported {
                    GlassIconButton(
                        systemName: vm.isPiPActive ? "pip.exit" : "pip.enter",
                        size: 40,
                        iconSize: 16,
                        variant: .clear,
                        isActive: vm.isPiPActive
                    ) {
                        vm.togglePictureInPicture()
                    }
                }

                // 画面比例按钮
                GlassIconButton(
                    systemName: "aspectratio",
                    size: 40,
                    iconSize: 16,
                    variant: .clear,
                    isActive: vm.isAspectCustomized
                ) {
                    vm.openMenu(.aspect)
                }

                // 屏幕方向锁 / 旋转切换
                GlassIconButton(
                    systemName: orientation.isLocked ? "lock.rotation" : "rotate.right",
                    size: 40,
                    iconSize: 16,
                    variant: .clear,
                    isActive: orientation.isLocked
                ) {
                    if isLandscape {
                        let locked = orientation.toggleLock()
                        vm.showFlash(locked ? "已锁定当前方向" : "已解锁屏幕旋转")
                    } else {
                        orientation.toggleLandscapePortrait()
                    }
                    vm.wakeControls()
                }
            }
        }
    }

    // MARK: - Bottom Liquid Glass Control Dock

    private func bottomGlassDock(isLandscape: Bool) -> some View {
        VStack(spacing: 10) {
            // 流体进度条与时间显示
            VStack(spacing: 4) {
                LiquidTimelineSlider(
                    currentTime: vm.currentTime,
                    duration: vm.duration,
                    scrubbingTime: vm.scrubbingTime,
                    previewImage: vm.previewImage,
                    onScrubChange: { vm.updateScrubbing(to: $0) },
                    onScrubCommit: { vm.seek(to: $0) }
                )

                HStack {
                    Text(LPFormat.duration(vm.displayedTime))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(LPTheme.textPrimary)
                    Spacer()
                    if vm.isAspectCustomized {
                        Text(vm.aspectSummary)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(LPTheme.accentBright)
                    }
                    Spacer()
                    Text(LPFormat.duration(vm.duration))
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(LPTheme.textSecondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .liquidGlassCard(.clear, cornerRadius: 20, shadowRadius: 12)

            // 播控 + 工具按钮行
            LiquidGlassContainer(spacing: 10) {
                if isLandscape {
                    HStack(spacing: 10) {
                        transportPill
                        Spacer(minLength: 8)
                        toolsPillBar
                    }
                } else {
                    VStack(spacing: 10) {
                        transportPill
                        ScrollView(.horizontal, showsIndicators: false) {
                            toolsPillBar
                        }
                    }
                }
            }
        }
    }

    private var transportPill: some View {
        HStack(spacing: 6) {
            if vm.previousEntry != nil {
                GlassIconButton(systemName: "backward.end.fill", size: 38, iconSize: 14, variant: .clear) {
                    vm.playPrevious()
                }
            }

            GlassIconButton(systemName: "gobackward.10", size: 40, iconSize: 17, variant: .clear) {
                vm.skip(by: -10)
            }

            Button {
                Haptics.medium()
                vm.togglePlayPause()
            } label: {
                Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(LPTheme.accentInk)
                    .frame(width: 52, height: 44)
                    .background(Capsule().fill(LPTheme.brandGradient))
                    .overlay(Capsule().stroke(Color.white.opacity(0.42), lineWidth: 0.9))
                    .shadow(color: LPTheme.accent.opacity(0.4), radius: 10, y: 3)
            }
            .disabled(!vm.isLoaded)

            GlassIconButton(systemName: "goforward.10", size: 40, iconSize: 17, variant: .clear) {
                vm.skip(by: 10)
            }

            if vm.nextEntry != nil {
                GlassIconButton(systemName: "forward.end.fill", size: 38, iconSize: 14, variant: .clear) {
                    vm.playNext()
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .liquidGlassCapsule(.clear, shadowRadius: 12)
    }

    private var toolsPillBar: some View {
        HStack(spacing: 8) {
            if vm.playlistOrder.count > 1 {
                toolChip(
                    title: "选集 \(vm.currentIndex + 1)/\(vm.playlistOrder.count)",
                    icon: "list.bullet",
                    active: false
                ) {
                    vm.openMenu(.playlist)
                }
            }

            toolChip(
                title: vm.activeQuality.title,
                icon: "sparkles.tv",
                active: vm.activeQuality != .auto
            ) {
                vm.openMenu(.quality)
            }

            if vm.info.audio.count > 1 {
                toolChip(
                    title: "音轨",
                    icon: "waveform",
                    active: false
                ) {
                    vm.openMenu(.audio)
                }
            }

            toolChip(
                title: vm.isLoadingSubtitle ? "字幕…" : "字幕",
                icon: vm.selectedSubtitleID != nil ? "captions.bubble.fill" : "captions.bubble",
                active: vm.selectedSubtitleID != nil
            ) {
                vm.openMenu(.subtitles)
            }

            let speedText = vm.playbackSpeed == 1.0
                ? "倍速"
                : (vm.playbackSpeed == floor(vm.playbackSpeed) ? "\(Int(vm.playbackSpeed))×" : String(format: "%.2g×", vm.playbackSpeed))
            toolChip(
                title: speedText,
                icon: "gauge.with.needle",
                active: abs(vm.playbackSpeed - 1.0) >= 0.01
            ) {
                vm.openMenu(.speed)
            }
        }
    }

    private func toolChip(title: String, icon: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.light()
            action()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? LPTheme.accentBright : LPTheme.textPrimary)
            .padding(.horizontal, 13)
            .frame(height: 38)
        }
        .buttonStyle(LiquidGlassButtonStyle(variant: active ? .tinted(LPTheme.accent) : .clear))
    }

    // MARK: - Center Feedback, Boost Pill, HUD & Error

    @ViewBuilder
    private var centerFeedbackLayer: some View {
        VStack(spacing: 14) {
            if vm.isTempBoosting {
                let rate = max(vm.playbackSpeed, 2.0)
                let label = rate == floor(rate) ? "\(Int(rate))×" : String(format: "%.2g×", rate)
                HStack(spacing: 7) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(LPTheme.accentBright)
                    Text("正在 \(label) 倍速快进")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LPTheme.textPrimary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .liquidGlassCapsule(.regular, shadowRadius: 14)
                .transition(.scale.combined(with: .opacity))
            }

            if let hint = vm.flashHint, !vm.isTempBoosting {
                Text(hint)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(LPTheme.textPrimary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .liquidGlassCapsule(.regular, shadowRadius: 16)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }

            if let hud = vm.hudIndicator {
                HStack(spacing: 10) {
                    Image(systemName: hud.kind == .brightness ? "sun.max.fill" : (hud.value <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(LPTheme.accentBright)
                        .frame(width: 22)

                    GeometryReader { barGeo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.22))
                            Capsule()
                                .fill(LPTheme.brandGradient)
                                .frame(width: barGeo.size.width * CGFloat(hud.value))
                        }
                    }
                    .frame(width: 112, height: 6)

                    Text("\(Int((hud.value * 100).rounded()))%")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(LPTheme.textPrimary)
                        .frame(width: 36, alignment: .trailing)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .liquidGlassCapsule(.regular, shadowRadius: 16)
            }

            if let error = vm.errorMessage {
                VStack(spacing: 14) {
                    Image(systemName: "video.slash.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(LPTheme.danger)
                    Text(error)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(LPTheme.textPrimary)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 10) {
                        Button {
                            vm.openMenu(.quality)
                        } label: {
                            Label("切换画质", systemImage: "sparkles.tv")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(LPTheme.textPrimary)
                                .padding(.horizontal, 16)
                                .frame(height: 40)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(variant: .regular))

                        Button {
                            Task {
                                if let id = vm.item?.id {
                                    await vm.openVideo(videoID: id, startAtZero: false, buildFolderQueue: false)
                                } else {
                                    await vm.start(request: request)
                                }
                            }
                        } label: {
                            Label("重试", systemImage: "arrow.clockwise")
                                .padding(.horizontal, 18)
                                .frame(height: 40)
                        }
                        .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 20))
                    }
                }
                .padding(22)
                .frame(maxWidth: 340)
                .liquidGlassCard(.regular, cornerRadius: 24, shadowRadius: 24)
            } else if vm.isBuffering {
                VStack(spacing: 10) {
                    ProgressView()
                        .tint(LPTheme.accentBright)
                        .scaleEffect(1.2)
                    if !vm.activeModeBadge.isEmpty && !vm.isLoaded {
                        Text(vm.activeModeBadge)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(LPTheme.textSecondary)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .liquidGlassCard(.clear, cornerRadius: 20, shadowRadius: 16)
            }
        }
        .allowsHitTesting(vm.errorMessage != nil)
    }

    // MARK: - Up Next Countdown Glass Card

    private func upNextOverlay(entry: QueueEntry, seconds: Int) -> some View {
        VStack {
            Spacer()
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(seconds) 秒后自动播放下一条")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(LPTheme.accentBright)
                    Text(entry.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(LPTheme.textPrimary)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Button {
                    vm.cancelCountdown()
                } label: {
                    Text("取消")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(LPTheme.textSecondary)
                        .padding(.horizontal, 12)
                        .frame(height: 36)
                }
                .buttonStyle(LiquidGlassButtonStyle(variant: .clear))

                Button {
                    vm.playNext()
                } label: {
                    Label("立即播放", systemImage: "forward.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                }
                .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 18))
            }
            .padding(14)
            .frame(maxWidth: 460)
            .liquidGlassCard(.regular, cornerRadius: 22, shadowRadius: 24)
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
    }

    private func closePlayer() {
        vm.teardown()
        dismiss()
    }
}
