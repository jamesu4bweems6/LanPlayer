import Foundation

enum APIError: LocalizedError, Sendable {
    case notConfigured
    case invalidURL
    case unauthorized(String)
    case server(Int, String)
    case network(String)
    case decoding(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "尚未配置 LanPlayer 主机地址"
        case .invalidURL:
            return "主机地址格式不正确"
        case .unauthorized(let msg):
            return msg.isEmpty ? "登录已失效，请重新登录" : msg
        case .server(_, let msg):
            return msg
        case .network(let msg):
            return msg
        case .decoding(let msg):
            return msg
        }
    }

    var isUnauthorized: Bool {
        if case .unauthorized = self { return true }
        return false
    }
}

private struct ServerErrorEnvelope: Decodable {
    let error: String?
}

/// 可选信任自签名 HTTPS 证书的 URLSession 代理
private final class LanPlayerSessionDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    let allowSelfSigned: Bool

    init(allowSelfSigned: Bool) {
        self.allowSelfSigned = allowSelfSigned
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if allowSelfSigned,
           challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }
}

/// 线程安全的 LanPlayer HTTP 客户端：
/// - 自动携带 X-LanPlayer 头与 Keychain 托管的 lanplayer_session Cookie
/// - 支持绕过系统 HTTP 代理直连局域网、支持可选自签 HTTPS 证书
/// - 开启 waitsForConnectivity 避免首次触发 iOS 本地网络权限弹窗时瞬时失败
actor LanPlayerAPI {
    private var baseURLString: String = ""
    private var sessionToken: String?
    private var allowSelfSignedTLS: Bool = false
    private var bypassSystemProxy: Bool = false
    private var session: URLSession
    private let userAgent: String

    init(deviceLabel: String = "iPhone") {
        self.userAgent = "LanPlayer-iOS/1.1.7 (\(deviceLabel); AppleCoreMedia)"
        self.session = Self.makeSession(allowSelfSigned: false, bypassProxy: false)
    }

    private static func makeSession(allowSelfSigned: Bool, bypassProxy: Bool) -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 16
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = true
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 150 * 1024 * 1024)
        if bypassProxy {
            // 禁止走系统 HTTP 代理（防止 Clash / Shadowrocket / Surge 等代理劫持局域网 IP 流量）
            config.connectionProxyDictionary = [:]
        }
        let delegate = LanPlayerSessionDelegate(allowSelfSigned: allowSelfSigned)
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    func updateConnectionOptions(allowSelfSignedTLS: Bool, bypassSystemProxy: Bool) {
        guard self.allowSelfSignedTLS != allowSelfSignedTLS || self.bypassSystemProxy != bypassSystemProxy else { return }
        self.allowSelfSignedTLS = allowSelfSignedTLS
        self.bypassSystemProxy = bypassSystemProxy
        self.session.invalidateAndCancel()
        self.session = Self.makeSession(allowSelfSigned: allowSelfSignedTLS, bypassProxy: bypassSystemProxy)
    }

    func configure(baseURL: String) {
        self.baseURLString = baseURL
        self.sessionToken = KeychainStore.loadToken(for: baseURL)
    }

    func currentBaseURL() -> String {
        baseURLString
    }

    func currentToken() -> String? {
        sessionToken
    }

    func clearSession() {
        if !baseURLString.isEmpty {
            KeychainStore.deleteToken(for: baseURLString)
        }
        sessionToken = nil
    }

    /// 供 AVURLAsset / 图片请求使用的鉴权 HTTP 请求头
    func mediaHTTPHeaders() -> [String: String] {
        var headers: [String: String] = [
            "User-Agent": userAgent
        ]
        if let token = sessionToken, !token.isEmpty {
            headers["Cookie"] = "lanplayer_session=\(token)"
        }
        return headers
    }

    func makeURL(path: String, queryItems: [URLQueryItem] = []) -> URL? {
        guard !baseURLString.isEmpty else { return nil }
        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        guard var components = URLComponents(string: baseURLString + normalizedPath) else {
            return nil
        }
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        return components.url
    }

    func coverURL(videoID: Int64, version: Int64) -> URL? {
        makeURL(path: "/api/videos/\(videoID)/cover", queryItems: [
            URLQueryItem(name: "v", value: String(version))
        ])
    }

    func previewURL(videoID: Int64, second: Int) -> URL? {
        makeURL(path: "/api/videos/\(videoID)/preview", queryItems: [
            URLQueryItem(name: "at", value: String(max(0, second)))
        ])
    }

    func directStreamURL(videoID: Int64, hvc1: Bool) -> URL? {
        let suffix = hvc1 ? "hvc1.mp4" : "stream"
        return makeURL(path: "/api/videos/\(videoID)/\(suffix)")
    }

    func hlsPlaylistURL(videoID: Int64, quality: String, audioTrackID: Int) -> URL? {
        makeURL(path: "/api/videos/\(videoID)/hls/index.m3u8", queryItems: [
            URLQueryItem(name: "quality", value: quality),
            URLQueryItem(name: "audio", value: String(audioTrackID))
        ])
    }

    // MARK: - Core Request Engine

    private func buildRequest(
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        jsonBody: Data? = nil,
        timeout: TimeInterval? = nil
    ) throws -> URLRequest {
        guard !baseURLString.isEmpty else { throw APIError.notConfigured }
        guard let url = makeURL(path: "/api/" + path.trimmingCharacters(in: CharacterSet(charactersIn: "/")), queryItems: queryItems) else {
            throw APIError.invalidURL
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        if let timeout { request.timeoutInterval = timeout }
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("1", forHTTPHeaderField: "X-LanPlayer")
        if let token = sessionToken, !token.isEmpty {
            request.setValue("lanplayer_session=\(token)", forHTTPHeaderField: "Cookie")
        }
        if let jsonBody {
            request.httpBody = jsonBody
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    private func captureSessionCookie(from response: HTTPURLResponse, url: URL) {
        var headerFields: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            if let k = key as? String, let v = value as? String {
                headerFields[k] = v
            }
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: headerFields, for: url)
        for cookie in cookies where cookie.name == "lanplayer_session" {
            let expired = cookie.value.isEmpty || (cookie.expiresDate.map { $0 <= Date() } ?? false)
            if expired {
                sessionToken = nil
                if !baseURLString.isEmpty {
                    KeychainStore.deleteToken(for: baseURLString)
                }
            } else {
                sessionToken = cookie.value
                if !baseURLString.isEmpty {
                    KeychainStore.save(token: cookie.value, for: baseURLString)
                }
            }
        }
    }

    private func describeNetworkError(_ error: URLError, targetURL: URL?) -> String {
        let endpoint = targetURL?.absoluteString ?? baseURLString
        let underlying = (error.userInfo[NSUnderlyingErrorKey] as? NSError)
        let posixCode = underlying?.domain == NSPOSIXErrorDomain ? underlying?.code : nil

        if posixCode == 65 || posixCode == 1 || error.code == .notConnectedToInternet {
            return "无法访问局域网（错误 \(error.errorCode)）：请确认已在 iOS「设置 → 隐私与安全性 → 本地网络」中允许 LanPlayer，且手机已连接 Wi-Fi。\n目标：\(endpoint)"
        }
        switch error.code {
        case .cannotConnectToHost:
            return "目标主机拒绝连接（-1004）：请确认电脑已启动 LanPlayer、端口号正确，且 Windows 防火墙已放行。\n目标：\(endpoint)"
        case .timedOut:
            return "连接主机超时（-1001）：请确认手机与电脑在同一局域网，且未开启路由器的 AP/访客隔离或代理拦截。\n目标：\(endpoint)"
        case .cannotFindHost, .dnsLookupFailed:
            return "无法解析主机地址（\(error.errorCode)）：请检查输入的 IP 或域名是否拼写正确。\n目标：\(endpoint)"
        case .appTransportSecurityRequiresSecureConnection:
            return "明文 HTTP 被系统拦截（-1022）：请改用 HTTPS 或更新至最新客户端版本。\n目标：\(endpoint)"
        case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
            return "HTTPS 证书校验失败（\(error.errorCode)）：若使用自签名证书，请在下方展开「高级连接选项」并开启「允许自签名 HTTPS 证书」。\n目标：\(endpoint)"
        default:
            return "无法连接主机（错误 \(error.errorCode)：\(error.localizedDescription)）。\n目标：\(endpoint)"
        }
    }

    private func executeRaw(
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        jsonBody: Data? = nil,
        timeout: TimeInterval? = nil,
        customSession: URLSession? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        let request = try buildRequest(path: path, method: method, queryItems: queryItems, jsonBody: jsonBody, timeout: timeout)
        let activeSession = customSession ?? session
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await activeSession.data(for: request)
        } catch let err as URLError {
            if err.code == .cancelled { throw CancellationError() }
            throw APIError.network(describeNetworkError(err, targetURL: request.url))
        } catch {
            throw APIError.network("网络请求失败：\(error.localizedDescription)")
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.network("服务器返回了无效响应")
        }
        if let finalURL = http.url ?? request.url {
            captureSessionCookie(from: http, url: finalURL)
        }

        if (200...299).contains(http.statusCode) {
            return (data, http)
        }

        let serverMessage = (try? JSONDecoder().decode(ServerErrorEnvelope.self, from: data))?.error
            ?? "请求失败（HTTP \(http.statusCode)）"

        if http.statusCode == 401 {
            if path != "login" {
                sessionToken = nil
                if !baseURLString.isEmpty {
                    KeychainStore.deleteToken(for: baseURLString)
                }
            }
            throw APIError.unauthorized(serverMessage)
        }
        throw APIError.server(http.statusCode, serverMessage)
    }

    private func requestJSON<T: Decodable>(
        _ type: T.Type,
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        body: (any Encodable)? = nil,
        timeout: TimeInterval? = nil
    ) async throws -> T {
        let encodedBody = try body.map { try JSONEncoder().encode($0) }
        let (data, _) = try await executeRaw(path: path, method: method, queryItems: queryItems, jsonBody: encodedBody, timeout: timeout)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw APIError.decoding("解析服务器数据失败（返回内容可能不是 LanPlayer 服务）")
        }
    }

    private func requestEmpty(
        path: String,
        method: String,
        queryItems: [URLQueryItem] = [],
        body: (any Encodable)? = nil,
        timeout: TimeInterval? = nil
    ) async throws {
        let encodedBody = try body.map { try JSONEncoder().encode($0) }
        _ = try await executeRaw(path: path, method: method, queryItems: queryItems, jsonBody: encodedBody, timeout: timeout)
    }

    // MARK: - Auth & Session Endpoints

    /// 探测并握手 /api/session：自动识别 HTTP→HTTPS 重定向；局域网地址遇代理干扰时自动尝试直连绕过系统代理
    func probeSession(baseURL: String) async throws -> (session: SessionResponse, resolvedBaseURL: String, usedBypassProxy: Bool) {
        configure(baseURL: baseURL)
        let isLocal = URL(string: baseURL)?.host.map { ServerAddressNormalizer.isLocalOrPrivateHost($0) } ?? false

        // 若用户开启了全局绕过代理，或目标是局域网地址，在直连/默认两种链路间自动择优
        let tryOrder: [Bool]
        if bypassSystemProxy {
            tryOrder = [true]
        } else if isLocal {
            tryOrder = [true, false]
        } else {
            tryOrder = [false]
        }

        var lastError: Error = APIError.network("无法连接主机")
        for useDirect in tryOrder {
            let testSession = Self.makeSession(allowSelfSigned: allowSelfSignedTLS, bypassProxy: useDirect)
            defer { testSession.finishTasksAndInvalidate() }
            do {
                let (data, http) = try await executeRaw(path: "session", timeout: 10, customSession: testSession)
                let decoded = try JSONDecoder().decode(SessionResponse.self, from: data)
                var finalBase = baseURL
                if let finalURL = http.url, let normalizedFinal = ServerAddressNormalizer.normalizeBaseURL(from: finalURL) {
                    finalBase = normalizedFinal
                }
                if finalBase != baseURL {
                    configure(baseURL: finalBase)
                }
                // 固化本次实际连通成功的代理策略
                if self.bypassSystemProxy != useDirect {
                    self.bypassSystemProxy = useDirect
                    self.session.invalidateAndCancel()
                    self.session = Self.makeSession(allowSelfSigned: self.allowSelfSignedTLS, bypassProxy: useDirect)
                }
                return (decoded, finalBase, useDirect)
            } catch let err as APIError {
                lastError = err
                // 服务端已经明确返回 HTTP 错误（如 403 外部网址未放行），无需切换代理重试
                if case .server = err { throw err }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = APIError.decoding("目标地址已响应，但不是有效的 LanPlayer 服务（请检查端口和路径）")
            }
        }
        throw lastError
    }

    func fetchSession(testBaseURL: String? = nil) async throws -> SessionResponse {
        if let testBaseURL {
            configure(baseURL: testBaseURL)
        }
        return try await requestJSON(SessionResponse.self, path: "session", timeout: 10)
    }

    func login(username: String, password: String) async throws {
        struct Payload: Encodable { let username: String; let password: String }
        try await requestEmpty(path: "login", method: "POST", body: Payload(username: username, password: password))
    }

    func register(username: String, password: String) async throws {
        struct Payload: Encodable { let username: String; let password: String }
        try await requestEmpty(path: "register", method: "POST", body: Payload(username: username, password: password))
    }

    func logout() async throws {
        try await requestEmpty(path: "logout", method: "POST")
        clearSession()
    }

    // MARK: - Home, Libraries & Videos

    func fetchHome() async throws -> HomeResponse {
        try await requestJSON(HomeResponse.self, path: "home")
    }

    func fetchLibraries() async throws -> LibrariesResponse {
        try await requestJSON(LibrariesResponse.self, path: "libraries")
    }

    func unlockLibrary(id: Int64, pin: String) async throws {
        struct Payload: Encodable { let pin: String }
        try await requestEmpty(path: "libraries/\(id)/unlock", method: "POST", body: Payload(pin: pin))
    }

    func lockLibrary(id: Int64) async throws {
        try await requestEmpty(path: "libraries/\(id)/unlock", method: "DELETE")
    }

    func fetchVideos(
        libraryID: Int64? = nil,
        folder: String? = nil,
        search: String? = nil,
        sort: VideoSort = .added,
        filter: String = "",
        offset: Int = 0
    ) async throws -> VideosResponse {
        var query: [URLQueryItem] = []
        if let libraryID { query.append(URLQueryItem(name: "lib", value: String(libraryID))) }
        if let folder { query.append(URLQueryItem(name: "folder", value: folder)) }
        if let search, !search.isEmpty { query.append(URLQueryItem(name: "q", value: search)) }
        query.append(URLQueryItem(name: "sort", value: sort.rawValue))
        if !filter.isEmpty { query.append(URLQueryItem(name: "filter", value: filter)) }
        if offset > 0 { query.append(URLQueryItem(name: "offset", value: String(offset))) }
        return try await requestJSON(VideosResponse.self, path: "videos", queryItems: query)
    }

    func fetchQueue(
        libraryID: Int64? = nil,
        folder: String? = nil,
        search: String? = nil,
        sort: VideoSort = .title,
        filter: String = "",
        mode: String = "tree"
    ) async throws -> [QueueEntry] {
        var query: [URLQueryItem] = [URLQueryItem(name: "queue", value: mode)]
        if let libraryID { query.append(URLQueryItem(name: "lib", value: String(libraryID))) }
        if let folder { query.append(URLQueryItem(name: "folder", value: folder)) }
        if let search, !search.isEmpty { query.append(URLQueryItem(name: "q", value: search)) }
        query.append(URLQueryItem(name: "sort", value: sort.rawValue))
        if !filter.isEmpty { query.append(URLQueryItem(name: "filter", value: filter)) }
        return try await requestJSON([QueueEntry].self, path: "videos", queryItems: query)
    }

    func fetchVideoDetail(id: Int64) async throws -> VideoDetailResponse {
        try await requestJSON(VideoDetailResponse.self, path: "videos/\(id)")
    }

    func fetchPlaybackInfo(id: Int64) async throws -> PlaybackInfoResponse {
        try await requestJSON(PlaybackInfoResponse.self, path: "videos/\(id)/playback", timeout: 20)
    }

    // MARK: - Favorite, Progress, Activity & Subtitles

    func setFavorite(videoID: Int64, isFavorite: Bool) async throws {
        try await requestEmpty(path: "videos/\(videoID)/favorite", method: isFavorite ? "PUT" : "DELETE")
    }

    func saveProgress(videoID: Int64, position: Double, duration: Double, ended: Bool) async throws {
        struct Payload: Encodable {
            let position: Double
            let duration: Double
            let ended: Bool
        }
        try await requestEmpty(
            path: "videos/\(videoID)/progress",
            method: "POST",
            body: Payload(position: position, duration: duration, ended: ended),
            timeout: 10
        )
    }

    func removeProgress(videoID: Int64) async throws {
        try await requestEmpty(path: "videos/\(videoID)/progress", method: "DELETE")
    }

    func reportActivity(videoID: Int64, position: Double, duration: Double, paused: Bool, mode: String) async throws {
        struct Payload: Encodable {
            let position: Double
            let duration: Double
            let paused: Bool
            let mode: String
        }
        try await requestEmpty(
            path: "videos/\(videoID)/activity",
            method: "POST",
            body: Payload(position: position, duration: duration, paused: paused, mode: mode),
            timeout: 8
        )
    }

    func reportIdle() async {
        try? await requestEmpty(path: "idle", method: "POST", timeout: 5)
    }

    func fetchSubtitleVTT(videoID: Int64, trackID: Int, offset: Double = 0) async throws -> String {
        let (data, _) = try await executeRaw(
            path: "videos/\(videoID)/subtitles/\(trackID)",
            queryItems: [URLQueryItem(name: "offset", value: String(format: "%.1f", offset))],
            timeout: 45
        )
        guard let text = String(data: data, encoding: .utf8) else {
            throw APIError.decoding("字幕解码失败")
        }
        return text
    }

    func fetchImageData(url: URL, timeout: TimeInterval = 12) async throws -> Data {
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        for (k, v) in mediaHTTPHeaders() {
            req.setValue(v, forHTTPHeaderField: k)
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            throw APIError.server((response as? HTTPURLResponse)?.statusCode ?? 0, "图片加载失败")
        }
        return data
    }

    // MARK: - Admin Helpers

    func fetchAdminStatus() async throws -> AdminStatusResponse {
        try await requestJSON(AdminStatusResponse.self, path: "admin/status")
    }

    func requestRescan() async throws {
        try await requestEmpty(path: "admin/scan", method: "POST")
    }
}
