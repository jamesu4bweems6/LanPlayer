import SwiftUI
import UIKit

enum AppPhase: Equatable {
    case connectServer
    case loading
    case requiresAuth
    case ready
}

@MainActor
final class AppState: ObservableObject {
    let api: LanPlayerAPI
    let serverStore: ServerStore

    @Published var phase: AppPhase = .connectServer
    @Published var activeBaseURL: String?
    @Published var serverVersion: String = ""
    @Published var connectionError: String?

    // Auth & Session
    @Published var authorized: Bool = false
    @Published var authenticated: Bool = false
    @Published var loginRequired: Bool = true
    @Published var registered: Bool = false
    @Published var localSetup: Bool = false
    @Published var user: Viewer = .guest

    // Library & Sync State
    @Published var libraries: [LibraryItem] = []
    @Published var scan: ScanState = .idle
    @Published var historyRevision: UInt64 = 0
    @Published var refreshToken: Int = 0

    // Player presentation & Modals
    @Published var activePlayback: PlaybackRequest?
    @Published var showAuthSheet: Bool = false
    @Published var toastMessage: String?
    @Published var toastIsError: Bool = false

    // Local User Preferences
    @Published var autoPlayNext: Bool {
        didSet { UserDefaults.standard.set(autoPlayNext, forKey: "lanplayer.autoPlayNext") }
    }
    @Published var defaultSubtitleSize: SubtitleSize {
        didSet { UserDefaults.standard.set(defaultSubtitleSize.rawValue, forKey: "lanplayer.subtitleSize") }
    }
    @Published var preferHapticFeedback: Bool {
        didSet { UserDefaults.standard.set(preferHapticFeedback, forKey: "lanplayer.haptics") }
    }
    @Published var allowSelfSignedTLS: Bool {
        didSet {
            UserDefaults.standard.set(allowSelfSignedTLS, forKey: "lanplayer.allowSelfSignedTLS")
            Task { await api.updateConnectionOptions(allowSelfSignedTLS: allowSelfSignedTLS, bypassSystemProxy: bypassSystemProxy) }
        }
    }
    @Published var bypassSystemProxy: Bool {
        didSet {
            UserDefaults.standard.set(bypassSystemProxy, forKey: "lanplayer.bypassSystemProxy")
            Task { await api.updateConnectionOptions(allowSelfSignedTLS: allowSelfSignedTLS, bypassSystemProxy: bypassSystemProxy) }
        }
    }

    private var toastTask: Task<Void, Never>?
    private var syncLoopTask: Task<Void, Never>?

    init() {
        let deviceLabel = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        self.api = LanPlayerAPI(deviceLabel: deviceLabel)
        self.serverStore = ServerStore()

        if UserDefaults.standard.object(forKey: "lanplayer.autoPlayNext") == nil {
            self.autoPlayNext = true
        } else {
            self.autoPlayNext = UserDefaults.standard.bool(forKey: "lanplayer.autoPlayNext")
        }
        if let rawSize = UserDefaults.standard.string(forKey: "lanplayer.subtitleSize"),
           let parsed = SubtitleSize(rawValue: rawSize) {
            self.defaultSubtitleSize = parsed
        } else {
            self.defaultSubtitleSize = .normal
        }
        if UserDefaults.standard.object(forKey: "lanplayer.haptics") == nil {
            self.preferHapticFeedback = true
        } else {
            self.preferHapticFeedback = UserDefaults.standard.bool(forKey: "lanplayer.haptics")
        }
        self.allowSelfSignedTLS = UserDefaults.standard.bool(forKey: "lanplayer.allowSelfSignedTLS")
        self.bypassSystemProxy = UserDefaults.standard.bool(forKey: "lanplayer.bypassSystemProxy")
    }

    func bootstrap() async {
        await api.updateConnectionOptions(allowSelfSignedTLS: allowSelfSignedTLS, bypassSystemProxy: bypassSystemProxy)
        if let savedURL = serverStore.activeServerURL {
            await connect(to: savedURL, displayName: serverStore.activeServer?.name, silentSwitch: true)
        } else {
            phase = .connectServer
        }
    }

    func connect(to rawAddress: String, displayName: String? = nil, silentSwitch: Bool = false) async {
        let candidates = ServerAddressNormalizer.candidateURLs(for: rawAddress)
        guard !candidates.isEmpty else {
            connectionError = "请输入有效的局域网或外部网址，例如 192.168.1.100:8098 或 https://video.example.com"
            if !silentSwitch { phase = .connectServer }
            return
        }

        connectionError = nil
        phase = .loading
        await api.updateConnectionOptions(allowSelfSignedTLS: allowSelfSignedTLS, bypassSystemProxy: bypassSystemProxy)

        var firstError: Error?
        for candidate in candidates {
            do {
                let probed = try await api.probeSession(baseURL: candidate)
                let resolved = probed.resolvedBaseURL
                activeBaseURL = resolved
                serverVersion = probed.session.version
                serverStore.upsert(baseURL: resolved, name: displayName, version: probed.session.version)
                applySession(probed.session)
                if authorized {
                    await syncLibraries(force: true)
                    phase = .ready
                    startBackgroundSync()
                } else {
                    phase = .requiresAuth
                    stopBackgroundSync()
                }
                return
            } catch let err as APIError {
                if firstError == nil { firstError = err }
                // 服务端已经返回明确 HTTP 业务错误（如 403 访问范围限制），立即呈现不再掩盖
                if case .server = err {
                    firstError = err
                    break
                }
            } catch is CancellationError {
                return
            } catch {
                if firstError == nil { firstError = error }
            }
        }

        connectionError = firstError?.localizedDescription ?? "无法连接主机，请检查网络和主机地址"
        phase = .connectServer
        stopBackgroundSync()
    }

    func refreshSession() async {
        guard activeBaseURL != nil else {
            phase = .connectServer
            return
        }
        do {
            let sess = try await api.fetchSession()
            applySession(sess)
            if authorized {
                await syncLibraries(force: true)
                phase = .ready
                startBackgroundSync()
            } else {
                phase = .requiresAuth
                stopBackgroundSync()
            }
        } catch {
            notify(error.localizedDescription, isError: true)
        }
    }

    func login(username: String, password: String) async throws {
        try await api.login(username: username, password: password)
        await refreshSession()
        showAuthSheet = false
        notify("欢迎回来，\(user.name)")
    }

    func register(username: String, password: String) async throws {
        try await api.register(username: username, password: password)
        await refreshSession()
        showAuthSheet = false
        notify("账户已创建并登录")
    }

    func logout() async {
        do {
            try await api.logout()
        } catch {
            await api.clearSession()
        }
        AuthenticatedImageCache.shared.clear()
        await refreshSession()
        notify("已退出登录")
    }

    func disconnectServer() {
        stopBackgroundSync()
        activePlayback = nil
        serverStore.clearActive()
        activeBaseURL = nil
        libraries = []
        scan = .idle
        authorized = false
        authenticated = false
        user = .guest
        connectionError = nil
        AuthenticatedImageCache.shared.clear()
        phase = .connectServer
    }

    func syncLibraries(force: Bool = false) async {
        guard authorized else { return }
        do {
            let res = try await api.fetchLibraries()
            let switched = user.id != res.user.id
            let changed = force
                || switched
                || scan.running
                || res.scan.running
                || scan.revision != res.scan.revision
                || libraries != res.libraries
                || historyRevision != res.historyRevision

            loginRequired = res.loginRequired
            authenticated = res.user.id != 0
            user = res.user
            libraries = res.libraries
            scan = res.scan
            historyRevision = res.historyRevision
            if changed {
                refreshToken += 1
            }
        } catch let err as APIError where err.isUnauthorized {
            handleSessionExpired()
        } catch {
            // 后台同步偶发失败不打扰用户，由页面自行展示错误
        }
    }

    func handleSessionExpired() {
        stopBackgroundSync()
        activePlayback = nil
        authorized = false
        authenticated = false
        user = .guest
        libraries = []
        scan = .idle
        loginRequired = true
        phase = .requiresAuth
        notify("登录会话已失效，请重新登录", isError: true)
    }

    func triggerRefresh() {
        refreshToken += 1
    }

    func play(videoID: Int64, startAtZero: Bool = false, presetQueue: [QueueEntry]? = nil, shuffled: Bool = false) {
        activePlayback = PlaybackRequest(
            videoID: videoID,
            startAtZero: startAtZero,
            presetQueue: presetQueue,
            startShuffled: shuffled
        )
    }

    func notify(_ message: String, isError: Bool = false) {
        toastTask?.cancel()
        toastIsError = isError
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            toastMessage = message
        }
        if preferHapticFeedback {
            isError ? Haptics.error() : Haptics.light()
        }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.8))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                toastMessage = nil
            }
        }
    }

    private func applySession(_ sess: SessionResponse) {
        authorized = sess.authorized
        authenticated = sess.authenticated
        loginRequired = sess.loginRequired
        registered = sess.registered
        localSetup = sess.localSetup
        user = sess.user
        if !sess.version.isEmpty {
            serverVersion = sess.version
        }
        if !authorized {
            libraries = []
            scan = .idle
        }
    }

    private func startBackgroundSync() {
        stopBackgroundSync()
        syncLoopTask = Task {
            while !Task.isCancelled {
                let interval: UInt64 = scan.running ? 3 : 20
                try? await Task.sleep(for: .seconds(interval))
                guard !Task.isCancelled, activePlayback == nil else { continue }
                await syncLibraries(force: false)
            }
        }
    }

    private func stopBackgroundSync() {
        syncLoopTask?.cancel()
        syncLoopTask = nil
    }
}
