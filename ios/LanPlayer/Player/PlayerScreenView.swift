import SwiftUI

/// 影院级原生液态玻璃播放器页面（中性克制纯白图标 + 原生独立悬浮 Liquid Glass 胶囊，不抢电影画面风头）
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

                // 1. 原生 AVPlayer 视频渲染层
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

                // 3. 简洁高可读字幕层（自动避让底部控制栏）
                if !vm.activeCaptionText.isEmpty {
                    VStack {
                        Spacer()
                        Text(vm.activeCaptionText)
                            .font(.system(size: vm.subtitleSize.fontSize, weight: .semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.center)
                            .shadow(color: .black.opacity(0.95), radius: 2, y: 1)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.black.opacity(0.62))
                            )
                            .padding(.horizontal, 24)
                            .padding(.bottom, showChrome ? (isLandscape ? 124 : 174) : (isLandscape ? 22 : 48))
                            .animation(.easeInOut(duration: 0.2), value: showChrome)
                    }
                    .allowsHitTesting(false)
                }

                // 4. 上下柔暗影保护层（自然承托文字与悬浮玻璃）
                if showChrome {
                    VStack(spacing: 0) {
                        LinearGradient(
                            colors: [Color.black.opacity(0.65), .clear],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: isLandscape ? 104 : 136)
                        Spacer()
                        LinearGradient(
                            colors: [.clear, Color.black.opacity(0.78)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        .frame(height: isLandscape ? 168 : 220)
                    }
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
                }

                // 5. 顶栏与底栏原生液态玻璃悬浮控件
                if showChrome {
                    VStack(spacing: 0) {
                        topGlassBar(isLandscape: isLandscape)
                        Spacer()
                        bottomControls(isLandscape: isLandscape)
                    }
                    .padding(.horizontal, isLandscape ? 18 : 14)
                    .padding(.vertical, isLandscape ? 10 : 8)
                    .transition(.opacity)
                }

                // 6. 中心状态反馈层
                centerFeedbackLayer

                // 7. 片尾 5 秒连播倒计时浮层
                if vm.nextCountdown > 0, let next = vm.nextEntry {
                    upNextOverlay(entry: next, seconds: vm.nextCountdown)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // 8. 设置浮层菜单
                if let activeMenu = vm.activeMenu {
                    PlayerMenuOverlay(vm: vm, tab: activeMenu, isLandscape: isLandscape)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: showChrome)
            .animation(.spring(response: 0.3, dampingFraction: 0.86), value: vm.activeMenu)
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

    // MARK: - Top Bar

    private func topGlassBar(isLandscape: Bool) -> some View {
        LiquidGlassContainer(spacing: 8) {
            HStack(spacing: 10) {
                GlassIconButton(systemName: "chevron.backward", size: 38, iconSize: 16, variant: .regular, floating: true) {
                    closePlayer()
                }

                // 开放式标题与轻巧状态副标（不包笨重胶囊框）
                VStack(alignment: .leading, spacing: 2) {
                    Text(vm.item?.title ?? "正在加载…")
                        .font(.system(size: isLandscape ? 15.5 : 14.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 3, y: 1)
                        .lineLimit(1)

                    if !vm.activeModeBadge.isEmpty || (isLandscape && vm.item?.lastFolderName != nil) {
                        HStack(spacing: 6) {
                            if isLandscape, let folder = vm.item?.lastFolderName {
                                Text(folder)
                                    .foregroundStyle(.white.opacity(0.72))
                                    .lineLimit(1)
                            }
                            if !vm.activeModeBadge.isEmpty {
                                Text(vm.activeModeBadge)
                                    .foregroundStyle(.white.opacity(0.82))
                            }
                        }
                        .font(.system(size: 11, weight: .medium))
                        .shadow(color: .black.opacity(0.55), radius: 2)
                    }
                }

                Spacer(minLength: 8)

                if isLandscape {
                    AirPlayRoutePicker()
                        .frame(width: 38, height: 38)
                        .liquidGlass(.regular, in: Circle(), interactive: true, floating: true)

                    if vm.isPiPSupported {
                        GlassIconButton(
                            systemName: vm.isPiPActive ? "pip.exit" : "pip.enter",
                            size: 38,
                            iconSize: 15,
                            variant: .regular,
                            isActive: vm.isPiPActive,
                            floating: true
                        ) {
                            vm.togglePictureInPicture()
                        }
                    }

                    GlassIconButton(
                        systemName: "aspectratio",
                        size: 38,
                        iconSize: 15,
                        variant: .regular,
                        isActive: vm.isAspectCustomized,
                        floating: true
                    ) {
                        vm.openMenu(.aspect)
                    }
                }

                GlassIconButton(
                    systemName: isLandscape ? (orientation.isLocked ? "lock.rotation" : "lock.open.rotation") : "rectangle.landscape.rotate",
                    size: 38,
                    iconSize: 15,
                    variant: .regular,
                    isActive: isLandscape && orientation.isLocked,
                    floating: true
                ) {
                    if isLandscape {
                        let locked = orientation.toggleLock()
                        vm.showFlash(locked ? "已锁定当前方向" : "已解锁屏幕方向")
                    } else {
                        orientation.toggleLandscapePortrait()
                    }
                    vm.wakeControls()
                }
            }
        }
    }

    // MARK: - Bottom Controls (无厚重底部黑盒，开放进度条 + 独立悬浮液态胶囊)

    private func bottomControls(isLandscape: Bool) -> some View {
        VStack(spacing: 12) {
            // 开放式流体进度条 + 两侧单行时间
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
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.92))
                    Spacer()
                    if vm.isAspectCustomized {
                        Text(vm.aspectSummary)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    Spacer()
                    Text(LPFormat.duration(vm.duration))
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.68))
                }
                .shadow(color: .black.opacity(0.6), radius: 2)
            }
            .padding(.horizontal, 4)

            // 播控 + 工具胶囊栏
            if isLandscape {
                HStack(spacing: 12) {
                    transportGroup
                    Spacer(minLength: 8)
                    ScrollView(.horizontal, showsIndicators: false) {
                        toolsGroup(isLandscape: true)
                    }
                }
            } else {
                VStack(spacing: 12) {
                    transportGroup
                    ScrollView(.horizontal, showsIndicators: false) {
                        toolsGroup(isLandscape: false)
                    }
                }
            }
        }
    }

    private var transportGroup: some View {
        LiquidGlassContainer(spacing: 8) {
            HStack(spacing: 10) {
                if vm.previousEntry != nil {
                    GlassIconButton(systemName: "backward.end.fill", size: 38, iconSize: 14, variant: .regular, floating: true) {
                        vm.playPrevious()
                    }
                }

                GlassIconButton(systemName: "gobackward.10", size: 40, iconSize: 17, variant: .regular, floating: true) {
                    vm.skip(by: -10)
                }

                Button {
                    Haptics.medium()
                    vm.togglePlayPause()
                } label: {
                    Image(systemName: vm.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(LPTheme.accentInk)
                        .frame(width: 56, height: 42)
                        .background(Capsule().fill(LPTheme.accent))
                }
                .buttonStyle(.plain)
                .disabled(!vm.isLoaded)

                GlassIconButton(systemName: "goforward.10", size: 40, iconSize: 17, variant: .regular, floating: true) {
                    vm.skip(by: 10)
                }

                if vm.nextEntry != nil {
                    GlassIconButton(systemName: "forward.end.fill", size: 38, iconSize: 14, variant: .regular, floating: true) {
                        vm.playNext()
                    }
                }
            }
        }
    }

    private func toolsGroup(isLandscape: Bool) -> some View {
        LiquidGlassContainer(spacing: 8) {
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
                    icon: "slider.horizontal.3",
                    active: vm.activeQuality != .auto
                ) {
                    vm.openMenu(.quality)
                }

                if vm.info.audio.count > 1 {
                    toolChip(title: "音轨", icon: "waveform", active: false) {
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

                if !isLandscape {
                    toolChip(
                        title: vm.aspectMode == .fit ? "比例" : vm.aspectMode.title,
                        icon: "aspectratio",
                        active: vm.isAspectCustomized
                    ) {
                        vm.openMenu(.aspect)
                    }

                    if vm.isPiPSupported {
                        toolChip(
                            title: "画中画",
                            icon: vm.isPiPActive ? "pip.exit" : "pip.enter",
                            active: vm.isPiPActive
                        ) {
                            vm.togglePictureInPicture()
                        }
                    }

                    AirPlayRoutePicker()
                        .frame(width: 36, height: 36)
                        .liquidGlass(.regular, in: Circle(), interactive: true, floating: true)
                }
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
                    .font(.system(size: 12.5, weight: .medium))
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(active ? LPTheme.accent : .white)
            .padding(.horizontal, 12)
            .frame(height: 36)
        }
        .buttonStyle(LiquidGlassButtonStyle(
            variant: active ? .tinted(LPTheme.accent) : .regular,
            floating: true
        ))
    }

    // MARK: - Center Feedback & HUD (纯净中性克制)

    @ViewBuilder
    private var centerFeedbackLayer: some View {
        VStack(spacing: 12) {
            if vm.isTempBoosting {
                let rate = max(vm.playbackSpeed, 2.0)
                let label = rate == floor(rate) ? "\(Int(rate))×" : String(format: "%.2g×", rate)
                HStack(spacing: 6) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(LPTheme.accent)
                    Text("\(label) 快进中")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 8)
                .liquidGlassCapsule(.regular, shadowRadius: 12, floating: true)
                .transition(.opacity)
            }

            if let hint = vm.flashHint, !vm.isTempBoosting {
                Text(hint)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .liquidGlassCapsule(.regular, shadowRadius: 12, floating: true)
                    .transition(.opacity)
            }

            if let hud = vm.hudIndicator {
                HStack(spacing: 10) {
                    Image(systemName: hud.kind == .brightness ? "sun.max.fill" : (hud.value <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill"))
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 20)

                    GeometryReader { barGeo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.24))
                            Capsule()
                                .fill(Color.white)
                                .frame(width: barGeo.size.width * CGFloat(hud.value))
                        }
                    }
                    .frame(width: 104, height: 5)

                    Text("\(Int((hud.value * 100).rounded()))%")
                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 34, alignment: .trailing)
                }
                .padding(.horizontal, 15)
                .padding(.vertical, 9)
                .liquidGlassCapsule(.regular, shadowRadius: 12, floating: true)
            }

            if let error = vm.errorMessage {
                VStack(spacing: 14) {
                    Image(systemName: "video.slash")
                        .font(.system(size: 30, weight: .light))
                        .foregroundStyle(LPTheme.textSecondary)
                    Text(error)
                        .font(.system(size: 14))
                        .foregroundStyle(LPTheme.textPrimary)
                        .multilineTextAlignment(.center)
                    HStack(spacing: 10) {
                        Button {
                            vm.openMenu(.quality)
                        } label: {
                            Text("切换画质")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(LPTheme.textPrimary)
                                .padding(.horizontal, 16)
                                .frame(height: 40)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(variant: .regular, cornerRadius: 11))

                        Button {
                            Task {
                                if let id = vm.item?.id {
                                    await vm.openVideo(videoID: id, startAtZero: false, buildFolderQueue: false)
                                } else {
                                    await vm.start(request: request)
                                }
                            }
                        } label: {
                            Text("重试")
                                .padding(.horizontal, 22)
                                .frame(height: 40)
                        }
                        .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 11))
                    }
                }
                .padding(22)
                .frame(maxWidth: 320)
                .liquidGlassCard(.regular, cornerRadius: 20, shadowRadius: 20)
            } else if vm.isBuffering {
                ProgressView()
                    .tint(.white)
                    .scaleEffect(1.15)
                    .padding(16)
                    .liquidGlass(.regular, in: Circle(), shadowRadius: 12, floating: true)
            }
        }
        .allowsHitTesting(vm.errorMessage != nil)
    }

    // MARK: - Up Next Countdown

    private func upNextOverlay(entry: QueueEntry, seconds: Int) -> some View {
        VStack {
            Spacer()
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(seconds) 秒后播放下一条")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(LPTheme.accent)
                    Text(entry.title)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                Button {
                    vm.cancelCountdown()
                } label: {
                    Text("取消")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(LPTheme.textSecondary)
                        .padding(.horizontal, 12)
                        .frame(height: 34)
                }
                .buttonStyle(LiquidGlassButtonStyle(variant: .regular))

                Button {
                    vm.playNext()
                } label: {
                    Text("立即播放")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14)
                        .frame(height: 34)
                }
                .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 17))
            }
            .padding(14)
            .frame(maxWidth: 440)
            .liquidGlassCard(.regular, cornerRadius: 18, shadowRadius: 18)
            .padding(.horizontal, 16)
            .padding(.bottom, 124)
        }
    }

    private func closePlayer() {
        vm.teardown()
        dismiss()
    }
}
