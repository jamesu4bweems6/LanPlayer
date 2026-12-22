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

/// 线程安全的 LanPlayer HTTP 客户端，负责自动携带 X-LanPlayer 头与 Keychain 托管的 lanplayer_session Cookie
actor LanPlayerAPI {
    private var baseURLString: String = ""
    private var sessionToken: String?
    private let session: URLSession
    private let userAgent: String

    init(deviceLabel: String = "iPhone") {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 18
        config.timeoutIntervalForResource = 60
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 150 * 1024 * 1024)
        self.session = URLSession(configuration: config)
        self.userAgent = "LanPlayer-iOS/1.1.7 (\(deviceLabel); AppleCoreMedia)"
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

    private func executeRaw(
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        jsonBody: Data? = nil,
        timeout: TimeInterval? = nil
    ) async throws -> (Data, HTTPURLResponse) {
        let request = try buildRequest(path: path, method: method, queryItems: queryItems, jsonBody: jsonBody, timeout: timeout)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let err as URLError {
            if err.code == .cancelled { throw CancellationError() }
            throw APIError.network("无法连接主机，请检查局域网和 LanPlayer 服务状态")
        } catch {
            throw APIError.network("网络请求失败：\(error.localizedDescription)")
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.network("服务器返回了无效响应")
        }
        if let url = request.url {
            captureSessionCookie(from: http, url: url)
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
            throw APIError.decoding("解析服务器数据失败")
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

    func fetchSession(testBaseURL: String? = nil) async throws -> SessionResponse {
        if let testBaseURL {
            configure(baseURL: testBaseURL)
        }
        return try await requestJSON(SessionResponse.self, path: "session", timeout: 8)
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
