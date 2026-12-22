import SwiftUI

/// 全屏原生液态玻璃播放器页面（横竖屏自适应防挤压排版 + 高对比度彩色悬浮控件）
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

                // 3. 高对比度字幕层（自动避让底部控制栏）
                if !vm.activeCaptionText.isEmpty {
                    VStack {
                        Spacer()
                        Text(vm.activeCaptionText)
                            .font(.system(size: vm.subtitleSize.fontSize, weight: .semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .shadow(color: .black.opacity(0.9), radius: 2, y: 1)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color.black.opacity(0.70))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(Color.white.opacity(0.18), lineWidth: 0.7)
                            )
                            .padding(.horizontal, 24)
                            .padding(.bottom, showChrome ? (isLandscape ? 132 : 186) : (isLandscape ? 24 : 52))
                            .animation(.easeInOut(duration: 0.22), value: showChrome)
                    }
                    .allowsHitTesting(false)
                }

                // 4. 控制栏上下暗渐变保护层
                if showChrome {
                    VStack(spacing: 0) {
                        LinearGradient(
                            colors: [Color.black.opacity(0.75), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: isLandscape ? 116 : 148)
                        Spacer()
                        LinearGradient(
                            colors: [.clear, Color.black.opacity(0.84)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: isLandscape ? 172 : 230)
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
                    .padding(.horizontal, isLandscape ? 16 : 14)
                    .padding(.vertical, isLandscape ? 10 : 8)
                    .transition(.opacity)
                }

                // 6. 中心状态反馈层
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

    // MARK: - Top Liquid Glass Bar (竖屏精简保标题宽度，横屏全功能展开)

    private func topGlassBar(isLandscape: Bool) -> some View {
        LiquidGlassContainer(spacing: 10) {
            HStack(spacing: 8) {
                GlassIconButton(systemName: "chevron.backward", size: 40, iconSize: 17, variant: .regular, floating: true) {
                    closePlayer()
                }

                // 标题与当前流状态胶囊
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(vm.item?.title ?? "正在准备播放…")
                            .font(.system(size: isLandscape ? 15 : 14, weight: .bold))
                            .foregroundStyle(LPTheme.textPrimary)
                            .lineLimit(1)

                        HStack(spacing: 6) {
                            if let folder = vm.item?.lastFolderName, isLandscape {
                                Text(folder)
                                    .font(.system(size: 11))
                                    .foregroundStyle(LPTheme.textSecondary)
                                    .lineLimit(1)
                            }
                            if !vm.activeModeBadge.isEmpty {
                                Text(vm.activeModeBadge)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(LPTheme.accentBright)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(LPTheme.accent.opacity(0.24)))
                                    .overlay(Capsule().stroke(LPTheme.accent.opacity(0.5), lineWidth: 0.6))
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .frame(height: 40)
                .liquidGlassCapsule(.regular, shadowRadius: 8, floating: true)

                if isLandscape {
                    AirPlayRoutePicker()
                        .frame(width: 40, height: 40)
                        .liquidGlass(.regular, in: Circle(), interactive: true, shadowRadius: 8, floating: true)

                    if vm.isPiPSupported {
                        GlassIconButton(
                            systemName: vm.isPiPActive ? "pip.exit" : "pip.enter",
                            size: 40,
                            iconSize: 16,
                            variant: .regular,
                            tint: LPTheme.cyan,
                            isActive: vm.isPiPActive,
                            floating: true
                        ) {
                            vm.togglePictureInPicture()
                        }
                    }

                    GlassIconButton(
                        systemName: "aspectratio",
                        size: 40,
                        iconSize: 16,
                        variant: .regular,
                        tint: LPTheme.indigo,
                        isActive: vm.isAspectCustomized,
                        floating: true
                    ) {
                        vm.openMenu(.aspect)
                    }
                }

                // 横屏：方向锁；竖屏：一键切横屏
                GlassIconButton(
                    systemName: isLandscape ? (orientation.isLocked ? "lock.rotation" : "lock.open.rotation") : "rectangle.landscape.rotate",
                    size: 40,
                    iconSize: 16,
                    variant: .regular,
                    tint: LPTheme.accentBright,
                    isActive: isLandscape && orientation.isLocked,
                    floating: true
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
            // 流体进度条与时间显示卡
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
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(LPTheme.accentBright)
                    Spacer()
                    if vm.isAspectCustomized {
                        Text(vm.aspectSummary)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(LPTheme.indigo)
                    }
                    Spacer()
                    Text(LPFormat.duration(vm.duration))
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundStyle(LPTheme.textSecondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .liquidGlassCard(.regular, cornerRadius: 20, shadowRadius: 12)

            // 播控 + 功能胶囊栏
            if isLandscape {
                HStack(spacing: 10) {
                    transportPill
                    Spacer(minLength: 8)
                    ScrollView(.horizontal, showsIndicators: false) {
                        toolsPillBar(isLandscape: true)
                    }
                }
            } else {
                VStack(spacing: 10) {
                    transportPill
                    ScrollView(.horizontal, showsIndicators: false) {
                        toolsPillBar(isLandscape: false)
                    }
                }
            }
        }
    }

    private var transportPill: some View {
        HStack(spacing: 8) {
            if vm.previousEntry != nil {
                GlassIconButton(systemName: "backward.end.fill", size: 38, iconSize: 14, variant: .regular, floating: false) {
                    vm.playPrevious()
                }
            }

            GlassIconButton(systemName: "gobackward.10", size: 40, iconSize: 17, variant: .regular, tint: LPTheme.textPrimary, floating: false) {
                vm.skip(by: -10)
            }

            Button {
                Haptics.medium()
                vm.togglePlayPause()
            } label: {
                Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(LPTheme.accentInk)
                    .frame(width: 56, height: 44)
                    .background(Capsule().fill(LPTheme.brandGradient))
                    .overlay(Capsule().stroke(Color.white.opacity(0.50), lineWidth: 1.0))
                    .shadow(color: LPTheme.accent.opacity(0.50), radius: 10, y: 3)
            }
            .buttonStyle(.plain)
            .disabled(!vm.isLoaded)

            GlassIconButton(systemName: "goforward.10", size: 40, iconSize: 17, variant: .regular, tint: LPTheme.textPrimary, floating: false) {
                vm.skip(by: 10)
            }

            if vm.nextEntry != nil {
                GlassIconButton(systemName: "forward.end.fill", size: 38, iconSize: 14, variant: .regular, floating: false) {
                    vm.playNext()
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .liquidGlassCapsule(.regular, shadowRadius: 12)
    }

    private func toolsPillBar(isLandscape: Bool) -> some View {
        HStack(spacing: 8) {
            if vm.playlistOrder.count > 1 {
                toolChip(
                    title: "选集 \(vm.currentIndex + 1)/\(vm.playlistOrder.count)",
                    icon: "list.bullet",
                    accentColor: LPTheme.accentBright,
                    active: false
                ) {
                    vm.openMenu(.playlist)
                }
            }

            toolChip(
                title: vm.activeQuality.title,
                icon: "sparkles.tv",
                accentColor: LPTheme.accentBright,
                active: vm.activeQuality != .auto
            ) {
                vm.openMenu(.quality)
            }

            if vm.info.audio.count > 1 {
                toolChip(
                    title: "音轨",
                    icon: "waveform",
                    accentColor: LPTheme.cyan,
                    active: false
                ) {
                    vm.openMenu(.audio)
                }
            }

            toolChip(
                title: vm.isLoadingSubtitle ? "字幕…" : "字幕",
                icon: vm.selectedSubtitleID != nil ? "captions.bubble.fill" : "captions.bubble",
                accentColor: LPTheme.cyan,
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
                accentColor: LPTheme.amber,
                active: abs(vm.playbackSpeed - 1.0) >= 0.01
            ) {
                vm.openMenu(.speed)
            }

            if !isLandscape {
                toolChip(
                    title: vm.aspectMode == .fit ? "比例" : vm.aspectMode.title,
                    icon: "aspectratio",
                    accentColor: LPTheme.indigo,
                    active: vm.isAspectCustomized
                ) {
                    vm.openMenu(.aspect)
                }

                if vm.isPiPSupported {
                    toolChip(
                        title: "画中画",
                        icon: vm.isPiPActive ? "pip.exit" : "pip.enter",
                        accentColor: LPTheme.cyan,
                        active: vm.isPiPActive
                    ) {
                        vm.togglePictureInPicture()
                    }
                }

                AirPlayRoutePicker()
                    .frame(width: 38, height: 38)
                    .liquidGlass(.regular, in: Circle(), interactive: true, shadowRadius: 6, floating: false)
            }
        }
    }

    private func toolChip(title: String, icon: String, accentColor: Color, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.light()
            action()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(active ? LPTheme.accentInk : accentColor)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(active ? LPTheme.accentInk : LPTheme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 13)
            .frame(height: 38)
            .background {
                if active {
                    Capsule().fill(accentColor)
                }
            }
        }
        .buttonStyle(LiquidGlassButtonStyle(
            variant: active ? .tinted(accentColor) : .regular,
            floating: false
        ))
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
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(LPTheme.textPrimary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .liquidGlassCapsule(.tinted(LPTheme.accent), shadowRadius: 14, floating: true)
                .transition(.scale.combined(with: .opacity))
            }

            if let hint = vm.flashHint, !vm.isTempBoosting {
                Text(hint)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(LPTheme.textPrimary)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 9)
                    .liquidGlassCapsule(.regular, shadowRadius: 16, floating: true)
                    .transition(.scale(scale: 0.92).combined(with: .opacity))
            }

            if let hud = vm.hudIndicator {
                HStack(spacing: 10) {
                    Image(systemName: hud.kind == .brightness ? "sun.max.fill" : (hud.value <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill"))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(hud.kind == .brightness ? LPTheme.amber : LPTheme.cyan)
                        .frame(width: 22)

                    GeometryReader { barGeo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.24))
                            Capsule()
                                .fill(hud.kind == .brightness ? LPTheme.amber : LPTheme.cyan)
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
                .liquidGlassCapsule(.regular, shadowRadius: 16, floating: true)
            }

            if let error = vm.errorMessage {
                VStack(spacing: 14) {
                    TintedIconCircle(systemName: "video.slash.fill", color: LPTheme.danger, size: 58, iconSize: 26)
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
                                .foregroundStyle(LPTheme.cyan)
                                .padding(.horizontal, 16)
                                .frame(height: 42)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.cyan), cornerRadius: 14))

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
                                .padding(.horizontal, 20)
                                .frame(height: 42)
                        }
                        .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 14))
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
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(LPTheme.accentBright)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .liquidGlassCard(.regular, cornerRadius: 20, shadowRadius: 16)
            }
        }
        .allowsHitTesting(vm.errorMessage != nil)
    }

    // MARK: - Up Next Countdown Glass Card

    private func upNextOverlay(entry: QueueEntry, seconds: Int) -> some View {
        VStack {
            Spacer()
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(seconds) 秒后自动播放下一条")
                        .font(.system(size: 12, weight: .bold))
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
                .buttonStyle(LiquidGlassButtonStyle(variant: .regular))

                Button {
                    vm.playNext()
                } label: {
                    Label("立即播放", systemImage: "forward.fill")
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 14)
                        .frame(height: 36)
                }
                .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 18))
            }
            .padding(14)
            .frame(maxWidth: 460)
            .liquidGlassCard(.regular, cornerRadius: 22, shadowRadius: 24)
            .padding(.horizontal, 16)
            .padding(.bottom, 128)
        }
    }

    private func closePlayer() {
        vm.teardown()
        dismiss()
    }
}
