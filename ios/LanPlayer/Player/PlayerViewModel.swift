import SwiftUI
import AVFoundation
import AVKit
import MediaPlayer
import UIKit

enum PlayerMenuTab: String, Identifiable {
    case quality
    case audio
    case subtitles
    case speed
    case aspect
    case playlist

    var id: String { rawValue }
}

/// 系统音量控制器（通过隐藏 MPVolumeView 调节 iOS 原生系统音量）
@MainActor
final class SystemVolumeController {
    private let volumeView: MPVolumeView

    init() {
        let view = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
        view.alpha = 0.01
        self.volumeView = view
    }

    var currentVolume: Float {
        AVAudioSession.sharedInstance().outputVolume
    }

    func setVolume(_ value: Float) {
        let clamped = min(max(value, 0), 1)
        for subview in volumeView.subviews {
            if let slider = subview as? UISlider {
                slider.value = clamped
                slider.sendActions(for: .touchUpInside)
                break
            }
        }
    }
}

@MainActor
final class PlayerViewModel: ObservableObject {
    let player = AVPlayer()

    // Core Data
    @Published var item: VideoItem?
    @Published var info: MediaInfo = .empty
    @Published var capabilities: PlaybackCapabilities = .empty

    // Playback State
    @Published var isLoaded: Bool = false
    @Published var isPlaying: Bool = false
    @Published var isBuffering: Bool = true
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var naturalVideoSize: CGSize = .zero
    @Published var errorMessage: String?

    // Stream & Quality
    @Published var qualityPreference: PlaybackQuality?
    @Published var activeQuality: PlaybackQuality = .auto
    @Published var activeModeBadge: String = ""
    @Published var selectedAudioID: Int = -1

    // Speed, Aspect & Zoom
    @Published var playbackSpeed: Float = 1.0
    @Published var isTempBoosting: Bool = false
    @Published var aspectMode: AspectMode = .fit
    @Published var zoomScale: CGFloat = 1.0

    // Subtitles
    @Published var selectedSubtitleID: Int?
    @Published var subtitleOffset: Double = 0
    @Published var subtitleSize: SubtitleSize = .normal
    @Published var activeCaptionText: String = ""
    @Published var isLoadingSubtitle: Bool = false

    // Queue & Autoplay
    @Published var playlistOrder: [QueueEntry] = []
    @Published var currentIndex: Int = 0
    @Published var isShuffled: Bool = false
    @Published var autoPlayNext: Bool = true
    @Published var nextCountdown: Int = 0

    // UI Controls & Gestures
    @Published var controlsVisible: Bool = true
    @Published var activeMenu: PlayerMenuTab?
    @Published var flashHint: String?
    @Published var scrubbingTime: Double?
    @Published var previewImage: UIImage?
    @Published var hudIndicator: GestureHUDState?

    // PiP
    @Published var isPiPSupported: Bool = false
    @Published var isPiPActive: Bool = false

    struct GestureHUDState: Equatable {
        enum Kind: Equatable { case brightness, volume }
        let kind: Kind
        let value: Float // 0...1
    }

    private weak var app: AppState?
    private weak var surfaceView: PlayerSurfaceUIView?
    private let volumeController = SystemVolumeController()

    private var normalQueue: [QueueEntry] = []
    private var subtitleCues: [SubtitleCue] = []
    private var previewCache: [Int: UIImage] = [:]

    private var loadTicket: Int = 0
    private var streamGeneration: Int = 0
    private var remainingModes: [StreamMode] = []
    private var desiredPosition: Double = 0
    private var desiredAutoPlay: Bool = true
    private var hasPlayedOnce: Bool = false
    private var lastSavedKey: String = ""
    private var isEndingHandled: Bool = false

    private var timeObserverToken: Any?
    private var itemObservations: [NSKeyValueObservation] = []
    private var endObserver: NSObjectProtocol?
    private var watchdogTask: Task<Void, Never>?
    private var hideControlsTask: Task<Void, Never>?
    private var flashTask: Task<Void, Never>?
    private var progressLoopTask: Task<Void, Never>?
    private var activityLoopTask: Task<Void, Never>?
    private var countdownTask: Task<Void, Never>?
    private var previewTask: Task<Void, Never>?
    private var subtitleTask: Task<Void, Never>?
    private var lastPreviewBucket: Int = -1
    private var nowPlayingArtwork: MPMediaItemArtwork?

    var displayedTime: Double {
        scrubbingTime ?? currentTime
    }

    var nextEntry: QueueEntry? {
        let nextIdx = currentIndex + 1
        guard playlistOrder.indices.contains(nextIdx) else { return nil }
        return playlistOrder[nextIdx]
    }

    var previousEntry: QueueEntry? {
        let prevIdx = currentIndex - 1
        guard playlistOrder.indices.contains(prevIdx) else { return nil }
        return playlistOrder[prevIdx]
    }

    var aspectSummary: String {
        let pct = Int((zoomScale * 100).rounded())
        return pct == 100 ? aspectMode.title : "\(aspectMode.title) · \(pct)%"
    }

    var isAspectCustomized: Bool {
        aspectMode != .fit || abs(zoomScale - 1.0) >= 0.01
    }

    var canTranscodeCurrent: Bool {
        StreamResolver.canTranscode(info: info, capabilities: capabilities)
    }

    func bind(app: AppState) {
        self.app = app
        self.autoPlayNext = app.autoPlayNext
        self.subtitleSize = app.defaultSubtitleSize
        configureAudioSession()
        configureRemoteCommands()
        installTimeObserver()
    }

    func bindSurface(_ view: PlayerSurfaceUIView) {
        self.surfaceView = view
        view.onPiPSupportChanged = { [weak self] supported in
            Task { @MainActor [weak self] in
                self?.isPiPSupported = supported
            }
        }
        view.onPiPStateChanged = { [weak self] active in
            Task { @MainActor [weak self] in
                self?.isPiPActive = active
            }
        }
        view.onPiPRestoreUI = { completion in
            completion(true)
        }
    }

    func start(request: PlaybackRequest) async {
        if let preset = request.presetQueue, !preset.isEmpty {
            normalQueue = preset
            isShuffled = request.startShuffled
            playlistOrder = request.startShuffled ? makeShuffled(preset, pinning: request.videoID) : preset
            currentIndex = max(0, playlistOrder.firstIndex(where: { $0.id == request.videoID }) ?? 0)
            autoPlayNext = true
        }
        await openVideo(videoID: request.videoID, startAtZero: request.startAtZero, buildFolderQueue: request.presetQueue == nil)
        startPeriodicLoops()
    }

    func openVideo(videoID: Int64, startAtZero: Bool = false, buildFolderQueue: Bool = false) async {
        guard let app else { return }
        loadTicket += 1
        let ticket = loadTicket

        cancelCountdown()
        subtitleTask?.cancel()
        previewTask?.cancel()
        detachStream()

        activeMenu = nil
        selectedSubtitleID = nil
        subtitleCues = []
        activeCaptionText = ""
        subtitleOffset = 0
        previewCache.removeAll()
        previewImage = nil
        lastPreviewBucket = -1
        naturalVideoSize = .zero
        currentTime = 0
        duration = 0
        errorMessage = nil
        isBuffering = true
        item = nil
        lastSavedKey = ""
        isEndingHandled = false
        nowPlayingArtwork = nil

        do {
            async let detailReq = app.api.fetchVideoDetail(id: videoID)
            async let playbackReq = app.api.fetchPlaybackInfo(id: videoID)
            let (detail, playback) = try await (detailReq, playbackReq)
            guard ticket == loadTicket else { return }

            self.item = detail.item
            self.info = playback.info
            self.capabilities = playback.capabilities
            self.duration = playback.info.duration > 0 ? playback.info.duration : detail.item.duration
            self.selectedAudioID = (playback.info.audio.first(where: { $0.isDefault }) ?? playback.info.audio.first)?.id ?? -1
            self.activeQuality = qualityPreference ?? StreamResolver.defaultQuality(for: detail.item, info: playback.info)
            if detail.item.width > 0 && detail.item.height > 0 {
                self.naturalVideoSize = CGSize(width: detail.item.width, height: detail.item.height)
            }

            OrientationManager.shared.configureForVideo(isPortrait: detail.item.isPortraitVideo)

            let resumeAt: Double = (!startAtZero && !detail.item.ended && detail.item.position >= 1) ? detail.item.position : 0
            self.currentTime = resumeAt

            Task { [weak self] in
                await self?.loadNowPlayingArtwork(for: detail.item)
            }

            await openStream(at: resumeAt, autoPlay: true)

            if buildFolderQueue {
                await loadFolderQueue(for: detail.item, ticket: ticket)
            }
        } catch let err as APIError where err.isUnauthorized {
            app.handleSessionExpired()
        } catch is CancellationError {
            return
        } catch {
            guard ticket == loadTicket else { return }
            isBuffering = false
            errorMessage = error.localizedDescription
        }
    }

    private func loadFolderQueue(for video: VideoItem, ticket: Int) async {
        guard let app else { return }
        do {
            var entries = try await app.api.fetchQueue(
                libraryID: video.library,
                folder: video.folder,
                sort: .title,
                mode: "folder"
            )
            guard ticket == loadTicket else { return }
            entries.sort {
                let cmp = $0.title.localizedStandardCompare($1.title)
                if cmp != .orderedSame { return cmp == .orderedAscending }
                return $0.id < $1.id
            }
            if entries.isEmpty {
                entries = [QueueEntry(id: video.id, title: video.title)]
            }
            normalQueue = entries
            playlistOrder = isShuffled ? makeShuffled(entries, pinning: video.id) : entries
            currentIndex = max(0, playlistOrder.firstIndex(where: { $0.id == video.id }) ?? 0)
        } catch {
            // 队列加载失败不影响当前影片播放
        }
    }

    // MARK: - Stream Resolution & Fallback Pipeline

    func openStream(at position: Double, autoPlay: Bool) async {
        guard let item else { return }
        let modes = StreamResolver.candidateModes(
            item: item,
            info: info,
            capabilities: capabilities,
            quality: activeQuality,
            selectedAudioID: selectedAudioID
        )
        desiredPosition = max(0, position)
        desiredAutoPlay = autoPlay
        remainingModes = modes
        if let first = remainingModes.first {
            remainingModes.removeFirst()
            await runStream(mode: first)
        } else {
            handleStreamFailure()
        }
    }

    private func runStream(mode: StreamMode) async {
        guard let app, let item else { return }
        detachStream()
        streamGeneration += 1
        let gen = streamGeneration

        let isHEVC = (info.video == "hevc")
        activeModeBadge = mode.displayBadge(isHEVC: isHEVC)
        isBuffering = true
        errorMessage = nil
        isPlaying = false
        isEndingHandled = false

        let targetURL: URL?
        switch mode {
        case .direct:
            targetURL = await app.api.directStreamURL(videoID: item.id, hvc1: false)
        case .hvc1:
            targetURL = await app.api.directStreamURL(videoID: item.id, hvc1: true)
        case .copy:
            targetURL = await app.api.hlsPlaylistURL(videoID: item.id, quality: "copy", audioTrackID: selectedAudioID)
        case .transcode(let preset):
            targetURL = await app.api.hlsPlaylistURL(videoID: item.id, quality: preset, audioTrackID: selectedAudioID)
        }

        guard let url = targetURL else {
            if gen == streamGeneration { fallbackToNextMode() }
            return
        }

        let headers = await app.api.mediaHTTPHeaders()
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.preferredForwardBufferDuration = mode.isDirect ? 16 : 22

        observe(playerItem: playerItem, generation: gen, mode: mode, isHEVC: isHEVC)
        player.replaceCurrentItem(with: playerItem)

        // Watchdog 防止坏片或无响应卡死
        let timeoutSec: Double = mode.isDirect ? 15 : 45
        watchdogTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(timeoutSec))
            guard !Task.isCancelled, let self, gen == self.streamGeneration, !self.isLoaded else { return }
            self.fallbackToNextMode()
        }
    }

    private func observe(playerItem: AVPlayerItem, generation: Int, mode: StreamMode, isHEVC: Bool) {
        let statusObs = playerItem.observe(\.status, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self, generation == self.streamGeneration else { return }
                switch item.status {
                case .readyToPlay:
                    self.handleItemReady(item, generation: generation, mode: mode, isHEVC: isHEVC)
                case .failed:
                    self.fallbackToNextMode()
                default:
                    break
                }
            }
        }

        let sizeObs = playerItem.observe(\.presentationSize, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self, generation == self.streamGeneration else { return }
                let size = item.presentationSize
                if size.width > 0 && size.height > 0 {
                    self.naturalVideoSize = size
                    self.watchdogTask?.cancel()
                }
            }
        }

        let bufferEmptyObs = playerItem.observe(\.isPlaybackBufferEmpty, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self, generation == self.streamGeneration, self.isLoaded else { return }
                if item.isPlaybackBufferEmpty {
                    self.isBuffering = true
                }
            }
        }

        let keepUpObs = playerItem.observe(\.isPlaybackLikelyToKeepUp, options: [.new]) { [weak self] item, _ in
            Task { @MainActor [weak self] in
                guard let self, generation == self.streamGeneration, self.isLoaded else { return }
                if item.isPlaybackLikelyToKeepUp {
                    self.isBuffering = false
                }
            }
        }

        itemObservations = [statusObs, sizeObs, bufferEmptyObs, keepUpObs]

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: playerItem,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, generation == self.streamGeneration else { return }
                self.handlePlaybackEnded()
            }
        }
    }

    private func handleItemReady(_ playerItem: AVPlayerItem, generation: Int, mode: StreamMode, isHEVC: Bool) {
        guard !isLoaded else { return }

        // 对 HEVC 直放校验是否存在可用视频轨道（防止出现只有声音黑屏）
        if mode.isDirect && isHEVC {
            let size = playerItem.presentationSize
            if size.width > 0 && size.height > 0 {
                naturalVideoSize = size
                watchdogTask?.cancel()
            } else {
                Task { [weak self] in
                    let videoTracks = (try? await playerItem.asset.loadTracks(withMediaType: .video)) ?? []
                    guard let self, generation == self.streamGeneration else { return }
                    if videoTracks.isEmpty {
                        self.fallbackToNextMode()
                        return
                    }
                    self.watchdogTask?.cancel()
                }
            }
        } else {
            watchdogTask?.cancel()
        }

        let itemDuration = playerItem.duration.seconds
        if itemDuration.isFinite && itemDuration > 0 {
            duration = itemDuration
        }

        isLoaded = true
        let finishStart = { [weak self] in
            guard let self, generation == self.streamGeneration else { return }
            self.isBuffering = false
            if self.desiredAutoPlay {
                self.resumePlayback()
            } else {
                self.pausePlayback(saveNow: false)
            }
            self.updateNowPlayingInfo()
            self.wakeControls()
        }

        if desiredPosition > 0.5 && (duration <= 0 || desiredPosition < duration - 0.5) {
            let target = CMTime(seconds: desiredPosition, preferredTimescale: 600)
            player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                Task { @MainActor in
                    finishStart()
                }
            }
        } else {
            finishStart()
        }
    }

    private func fallbackToNextMode() {
        if isLoaded && currentTime > 0 {
            desiredPosition = currentTime
            desiredAutoPlay = isPlaying
        }
        if !remainingModes.isEmpty {
            let next = remainingModes.removeFirst()
            Task { [weak self] in
                await self?.runStream(mode: next)
            }
            return
        }
        handleStreamFailure()
    }

    private func handleStreamFailure() {
        detachStream()
        isPlaying = false
        isBuffering = false
        errorMessage = StreamResolver.failureMessage(info: info, capabilities: capabilities, quality: activeQuality)
        controlsVisible = true
    }

    private func detachStream() {
        streamGeneration += 1
        watchdogTask?.cancel()
        watchdogTask = nil
        for obs in itemObservations { obs.invalidate() }
        itemObservations.removeAll()
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        player.pause()
        player.replaceCurrentItem(with: nil)
        isLoaded = false
        isPlaying = false
        isBuffering = false
    }

    // MARK: - Transport & Controls

    func togglePlayPause() {
        guard isLoaded else { return }
        if isPlaying {
            pausePlayback(saveNow: true)
        } else {
            if isEndingHandled && duration > 0 && currentTime >= duration - 1 {
                seek(to: 0)
            }
            resumePlayback()
        }
        wakeControls()
    }

    func resumePlayback() {
        guard isLoaded else { return }
        cancelCountdown()
        isEndingHandled = false
        hasPlayedOnce = true
        player.play()
        player.rate = isTempBoosting ? max(playbackSpeed, 2.0) : playbackSpeed
        isPlaying = true
        isBuffering = false
        updateNowPlayingInfo()
        Task { await reportActivity() }
    }

    func pausePlayback(saveNow: Bool = true) {
        player.pause()
        isPlaying = false
        isBuffering = false
        updateNowPlayingInfo()
        if saveNow {
            Task {
                await saveProgress(ended: false)
                await reportActivity()
            }
        }
    }

    func seek(to targetSeconds: Double) {
        cancelCountdown()
        let maxTime = duration > 0 ? duration : max(targetSeconds, 0)
        let clamped = min(max(targetSeconds, 0), maxTime)
        scrubbingTime = nil
        previewImage = nil
        lastPreviewBucket = -1
        currentTime = clamped
        updateSubtitleForCurrentTime()

        guard isLoaded else { return }
        isEndingHandled = false
        let cmTime = CMTime(seconds: clamped, preferredTimescale: 600)
        player.seek(to: cmTime, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateNowPlayingInfo()
            }
        }
        wakeControls()
    }

    func skip(by delta: Double) {
        seek(to: currentTime + delta)
        showFlash(delta < 0 ? "后退 \(Int(abs(delta))) 秒" : "前进 \(Int(delta)) 秒")
    }

    func setSpeed(_ speed: Float) {
        playbackSpeed = speed
        if isPlaying && !isTempBoosting {
            player.rate = speed
        }
        updateNowPlayingInfo()
        let label = speed == floor(speed) ? "\(Int(speed))×" : String(format: "%.2g×", speed)
        showFlash("播放速度 \(label)")
    }

    func beginTempBoost() {
        guard isLoaded, isPlaying, !isTempBoosting else { return }
        isTempBoosting = true
        let boosted = max(playbackSpeed, 2.0)
        player.rate = boosted
        if app?.preferHapticFeedback == true { Haptics.medium() }
    }

    func endTempBoost() {
        guard isTempBoosting else { return }
        isTempBoosting = false
        if isPlaying {
            player.rate = playbackSpeed
        }
    }

    // MARK: - Quality, Audio, Aspect & Subtitles

    func selectQuality(_ quality: PlaybackQuality) {
        guard item != nil else { return }
        let startAt = currentTime
        let shouldResume = isPlaying || errorMessage != nil
        Task { await saveProgress(ended: false) }

        qualityPreference = quality
        activeQuality = quality
        if quality == .original {
            selectedAudioID = (info.audio.first(where: { $0.isDefault }) ?? info.audio.first)?.id ?? -1
        }
        showFlash("画质 · \(quality.title)")
        Task { await openStream(at: startAt, autoPlay: shouldResume) }
    }

    func selectAudio(trackID: Int) {
        guard trackID != selectedAudioID else { return }
        if activeQuality == .original && info.video == "hevc" {
            showFlash("原画保留默认音轨，切换音轨请先选「自动」")
            return
        }
        let startAt = currentTime
        let shouldResume = isPlaying || errorMessage != nil
        Task { await saveProgress(ended: false) }

        selectedAudioID = trackID
        if activeQuality == .original {
            activeQuality = .auto
            qualityPreference = .auto
        }
        if let track = info.audio.first(where: { $0.id == trackID }) {
            showFlash("音轨 · \(track.displayName)")
        }
        Task { await openStream(at: startAt, autoPlay: shouldResume) }
    }

    func selectSubtitle(trackID: Int?) {
        subtitleTask?.cancel()
        selectedSubtitleID = trackID
        subtitleOffset = 0
        subtitleCues = []
        activeCaptionText = ""

        guard let trackID, let app, let item else {
            isLoadingSubtitle = false
            showFlash("字幕已关闭")
            return
        }

        isLoadingSubtitle = true
        subtitleTask = Task { [weak self] in
            do {
                let rawVTT = try await app.api.fetchSubtitleVTT(videoID: item.id, trackID: trackID, offset: 0)
                guard !Task.isCancelled, let self else { return }
                let parsed = WebVTTParser.parse(rawVTT)
                self.subtitleCues = parsed
                self.isLoadingSubtitle = false
                self.updateSubtitleForCurrentTime()
                self.showFlash(parsed.isEmpty ? "当前字幕为空" : "字幕已开启")
            } catch is CancellationError {
                return
            } catch {
                guard let self else { return }
                self.isLoadingSubtitle = false
                self.selectedSubtitleID = nil
                self.showFlash("字幕加载失败")
            }
        }
    }

    func adjustSubtitleOffset(by delta: Double) {
        let next = ((subtitleOffset + delta) * 10).rounded() / 10
        subtitleOffset = min(max(next, -120), 120)
        updateSubtitleForCurrentTime()
        let sign = subtitleOffset > 0 ? "+" : ""
        showFlash(subtitleOffset == 0 ? "字幕偏移已重置" : "字幕偏移 \(sign)\(String(format: "%.1f", subtitleOffset))s")
    }

    func setSubtitleSize(_ size: SubtitleSize) {
        subtitleSize = size
        app?.defaultSubtitleSize = size
        showFlash("字幕字号 · \(size.title)")
    }

    func selectAspect(_ mode: AspectMode) {
        aspectMode = mode
        zoomScale = 1.0
        showFlash("画面 · \(mode.title)")
    }

    func setZoom(_ value: CGFloat, announce: Bool = true) {
        let clamped = min(max(value, 0.5), 2.0)
        zoomScale = (clamped * 20).rounded() / 20
        if announce {
            let pct = Int((zoomScale * 100).rounded())
            showFlash(pct == 100 ? "画面缩放已重置" : "画面缩放 \(pct)%")
        }
    }

    // MARK: - Queue Navigation

    func jumpToIndex(_ index: Int) {
        guard playlistOrder.indices.contains(index) else { return }
        let target = playlistOrder[index]
        Task { await saveProgress(ended: false) }
        currentIndex = index
        Task {
            await openVideo(videoID: target.id, startAtZero: false, buildFolderQueue: false)
        }
    }

    func playNext() {
        guard nextEntry != nil else { return }
        jumpToIndex(currentIndex + 1)
    }

    func playPrevious() {
        guard previousEntry != nil else { return }
        jumpToIndex(currentIndex - 1)
    }

    func toggleShuffle() {
        guard let currentID = item?.id else { return }
        isShuffled.toggle()
        if isShuffled {
            playlistOrder = makeShuffled(normalQueue, pinning: currentID)
        } else {
            playlistOrder = normalQueue
        }
        currentIndex = max(0, playlistOrder.firstIndex(where: { $0.id == currentID }) ?? 0)
        showFlash(isShuffled ? "已开启随机播放" : "已恢复顺序播放")
    }

    func toggleAutoPlayNext() {
        autoPlayNext.toggle()
        app?.autoPlayNext = autoPlayNext
        showFlash(autoPlayNext ? "已开启自动连播" : "已关闭自动连播")
    }

    func cancelCountdown() {
        countdownTask?.cancel()
        countdownTask = nil
        nextCountdown = 0
    }

    // MARK: - Preview Thumbnails, Brightness & Volume

    func updateScrubbing(to targetSeconds: Double) {
        let maxTime = duration > 0 ? duration : max(targetSeconds, 0)
        let clamped = min(max(targetSeconds, 0), maxTime)
        scrubbingTime = clamped

        guard capabilities.preview, let item, let app else { return }
        let bucket = (Int(clamped) / 2) * 2
        if let hit = previewCache[bucket] {
            previewImage = hit
            return
        }
        guard bucket != lastPreviewBucket else { return }
        lastPreviewBucket = bucket

        previewTask?.cancel()
        let videoID = item.id
        previewTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            guard let url = await app.api.previewURL(videoID: videoID, second: bucket) else { return }
            do {
                let data = try await app.api.fetchImageData(url: url, timeout: 6)
                guard !Task.isCancelled, let img = UIImage(data: data), let self else { return }
                if self.previewCache.count > 60 {
                    self.previewCache.removeAll()
                }
                self.previewCache[bucket] = img
                if self.scrubbingTime != nil {
                    self.previewImage = img
                }
            } catch {
                // 预览图缺失时平滑保持现有状态
            }
        }
    }

    func currentBrightness() -> Float {
        let screen = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.screen
        return Float(screen?.brightness ?? 0.5)
    }

    func setBrightness(_ value: Float) {
        let clamped = min(max(value, 0.02), 1.0)
        if let screen = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?.screen {
            screen.brightness = CGFloat(clamped)
        }
        hudIndicator = GestureHUDState(kind: .brightness, value: clamped)
    }

    func currentVolume() -> Float {
        volumeController.currentVolume
    }

    func setVolume(_ value: Float) {
        let clamped = min(max(value, 0), 1)
        volumeController.setVolume(clamped)
        hudIndicator = GestureHUDState(kind: .volume, value: clamped)
    }

    func clearHUDIndicator() {
        hudIndicator = nil
    }

    func togglePictureInPicture() {
        surfaceView?.togglePictureInPicture()
    }

    // MARK: - Controls Visibility & Flash Feedback

    func wakeControls() {
        withAnimation(.easeOut(duration: 0.22)) {
            controlsVisible = true
        }
        scheduleAutoHide()
    }

    func handleSingleTap() {
        if activeMenu != nil {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                activeMenu = nil
            }
            wakeControls()
            return
        }
        if !isPlaying && isLoaded {
            togglePlayPause()
            return
        }
        if controlsVisible {
            hideControlsTask?.cancel()
            withAnimation(.easeOut(duration: 0.22)) {
                controlsVisible = false
            }
        } else {
            wakeControls()
        }
    }

    func openMenu(_ tab: PlayerMenuTab) {
        cancelCountdown()
        hideControlsTask?.cancel()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
            activeMenu = tab
        }
    }

    func closeMenu() {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
            activeMenu = nil
        }
        wakeControls()
    }

    func showFlash(_ text: String) {
        flashTask?.cancel()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.82)) {
            flashHint = text
        }
        flashTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(950))
            guard !Task.isCancelled, let self else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                self.flashHint = nil
            }
        }
    }

    private func scheduleAutoHide() {
        hideControlsTask?.cancel()
        hideControlsTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3.2))
            guard !Task.isCancelled, let self else { return }
            guard self.isPlaying, self.activeMenu == nil, self.scrubbingTime == nil, self.errorMessage == nil else { return }
            withAnimation(.easeOut(duration: 0.26)) {
                self.controlsVisible = false
            }
        }
    }

    // MARK: - Progress, Activity & Lifecycle Cleanup

    func saveProgress(ended: Bool) async {
        guard let app, app.authenticated, let item else { return }
        guard (hasPlayedOnce || !lastSavedKey.isEmpty), isLoaded, errorMessage == nil, duration > 0 else { return }

        let pos = ended ? duration : min(max(currentTime, 0), duration)
        let key = "\(item.id)/\(String(format: "%.2f", pos))/\(ended)"
        guard key != lastSavedKey else { return }
        lastSavedKey = key

        do {
            try await app.api.saveProgress(videoID: item.id, position: pos, duration: duration, ended: ended)
        } catch {
            lastSavedKey = ""
        }
    }

    func reportActivity() async {
        guard let app, let item, isLoaded, duration > 0 else { return }
        let videoID = item.id
        do {
            try await app.api.reportActivity(
                videoID: videoID,
                position: min(max(currentTime, 0), duration),
                duration: duration,
                paused: !isPlaying,
                mode: activeModeBadge
            )
        } catch let err as APIError {
            if case .server(404, _) = err, self.item?.id == videoID {
                detachStream()
                errorMessage = "内容不可用或媒体库权限已变更"
            }
        } catch {}
    }

    func teardown() {
        let appRef = app
        let shouldSave = (appRef?.authenticated == true)
            && (hasPlayedOnce || !lastSavedKey.isEmpty)
            && isLoaded
            && errorMessage == nil
            && duration > 0
        let snapshotVideoID = item?.id
        let snapshotDuration = duration
        let snapshotEnded = isEndingHandled
        let snapshotPosition = snapshotEnded ? snapshotDuration : min(max(currentTime, 0), snapshotDuration)

        Task {
            if shouldSave, let videoID = snapshotVideoID {
                try? await appRef?.api.saveProgress(
                    videoID: videoID,
                    position: snapshotPosition,
                    duration: snapshotDuration,
                    ended: snapshotEnded
                )
            }
            await appRef?.api.reportIdle()
            await appRef?.syncLibraries(force: true)
        }

        cancelCountdown()
        progressLoopTask?.cancel()
        activityLoopTask?.cancel()
        hideControlsTask?.cancel()
        flashTask?.cancel()
        previewTask?.cancel()
        subtitleTask?.cancel()

        surfaceView?.stopPictureInPicture()
        detachStream()

        if let token = timeObserverToken {
            player.removeTimeObserver(token)
            timeObserverToken = nil
        }

        clearRemoteCommands()
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        OrientationManager.shared.restoreAppDefault()
    }

    // MARK: - Internal Helpers

    private func installTimeObserver() {
        let interval = CMTime(seconds: 0.2, preferredTimescale: 600)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, self.isLoaded else { return }
                let secs = time.seconds
                if secs.isFinite && secs >= 0 {
                    self.currentTime = secs
                }
                if let itemDur = self.player.currentItem?.duration.seconds, itemDur.isFinite && itemDur > 0 {
                    self.duration = itemDur
                }
                self.updateSubtitleForCurrentTime()
            }
        }
    }

    private func updateSubtitleForCurrentTime() {
        guard selectedSubtitleID != nil, !subtitleCues.isEmpty else {
            if !activeCaptionText.isEmpty { activeCaptionText = "" }
            return
        }
        let nextText = WebVTTParser.activeText(in: subtitleCues, at: currentTime, offset: subtitleOffset)
        if nextText != activeCaptionText {
            activeCaptionText = nextText
        }
    }

    private func handlePlaybackEnded() {
        isEndingHandled = true
        isPlaying = false
        isBuffering = false
        if duration > 0 { currentTime = duration }
        Task {
            await saveProgress(ended: true)
            await reportActivity()
        }
        controlsVisible = true

        guard autoPlayNext, nextEntry != nil else { return }
        activeMenu = nil
        cancelCountdown()
        nextCountdown = 5
        countdownTask = Task { [weak self] in
            while let self, !Task.isCancelled, self.nextCountdown > 0 {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                self.nextCountdown -= 1
                if self.nextCountdown == 0 {
                    self.playNext()
                    return
                }
            }
        }
    }

    private func startPeriodicLoops() {
        progressLoopTask?.cancel()
        activityLoopTask?.cancel()

        progressLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, let self else { return }
                if self.isPlaying {
                    await self.saveProgress(ended: false)
                }
            }
        }

        activityLoopTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(12))
                guard !Task.isCancelled, let self else { return }
                if self.isLoaded {
                    await self.reportActivity()
                }
            }
        }
    }

    private func makeShuffled(_ list: [QueueEntry], pinning currentID: Int64) -> [QueueEntry] {
        guard let current = list.first(where: { $0.id == currentID }) else {
            return list.shuffled()
        }
        var rest = list.filter { $0.id != currentID }
        rest.shuffle()
        return [current] + rest
    }

    // MARK: - Audio Session & System Now Playing Integration

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback)
        try? session.setActive(true)
    }

    private func loadNowPlayingArtwork(for video: VideoItem) async {
        guard video.cover > 0, let app,
              let url = await app.api.coverURL(videoID: video.id, version: video.cover),
              let uiImage = await AuthenticatedImageCache.shared.load(url: url, api: app.api) else {
            return
        }
        nowPlayingArtwork = MPMediaItemArtwork(boundsSize: uiImage.size) { _ in uiImage }
        updateNowPlayingInfo()
    }

    private func updateNowPlayingInfo() {
        guard let item else { return }
        var infoDict: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyMediaType: MPMediaType.movie.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? playbackSpeed : 0.0
        ]
        if let folder = item.lastFolderName {
            infoDict[MPMediaItemPropertyArtist] = folder
        }
        if duration > 0 {
            infoDict[MPMediaItemPropertyPlaybackDuration] = duration
        }
        if let nowPlayingArtwork {
            infoDict[MPMediaItemPropertyArtwork] = nowPlayingArtwork
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = infoDict
    }

    private func configureRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()
        clearRemoteCommands()

        cc.playCommand.isEnabled = true
        cc.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.resumePlayback() }
            return .success
        }

        cc.pauseCommand.isEnabled = true
        cc.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.pausePlayback(saveNow: true) }
            return .success
        }

        cc.togglePlayPauseCommand.isEnabled = true
        cc.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.togglePlayPause() }
            return .success
        }

        cc.skipForwardCommand.isEnabled = true
        cc.skipForwardCommand.preferredIntervals = [10]
        cc.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.skip(by: 10) }
            return .success
        }

        cc.skipBackwardCommand.isEnabled = true
        cc.skipBackwardCommand.preferredIntervals = [10]
        cc.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.skip(by: -10) }
            return .success
        }

        cc.changePlaybackPositionCommand.isEnabled = true
        cc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor [weak self] in self?.seek(to: posEvent.positionTime) }
            return .success
        }

        cc.nextTrackCommand.isEnabled = true
        cc.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.playNext() }
            return .success
        }

        cc.previousTrackCommand.isEnabled = true
        cc.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in self?.playPrevious() }
            return .success
        }
    }

    private func clearRemoteCommands() {
        let cc = MPRemoteCommandCenter.shared()
        cc.playCommand.removeTarget(nil)
        cc.pauseCommand.removeTarget(nil)
        cc.togglePlayPauseCommand.removeTarget(nil)
        cc.skipForwardCommand.removeTarget(nil)
        cc.skipBackwardCommand.removeTarget(nil)
        cc.changePlaybackPositionCommand.removeTarget(nil)
        cc.nextTrackCommand.removeTarget(nil)
        cc.previousTrackCommand.removeTarget(nil)
    }
}
