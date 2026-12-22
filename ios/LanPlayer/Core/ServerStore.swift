import Foundation

struct SavedServer: Codable, Identifiable, Hashable, Sendable {
    var id: String { baseURL }
    var name: String
    var baseURL: String
    var lastConnectedAt: Date
    var lastVersion: String

    var url: URL? { URL(string: baseURL) }

    var hostDisplay: String {
        guard let u = URL(string: baseURL), let host = u.host else { return baseURL }
        if let port = u.port {
            return "\(host):\(port)"
        }
        return host
    }
}

enum ServerAddressNormalizer {
    /// 清洗用户输入（支持全角符号、直接粘贴带前缀说明的文本），返回首选与备选连接地址列表
    static func candidateURLs(for raw: String) -> [String] {
        var text = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: "。", with: ".")
            .replacingOccurrences(of: "／", with: "/")
        guard !text.isEmpty else { return [] }

        // 若用户粘贴了整行文字（例如「手机访问 http://192.168.1.100:8098」），自动提取其中的 URL
        if let range = text.range(of: #"https?://[^\s]+"#, options: .regularExpression) {
            text = String(text[range])
        }

        let explicitScheme = text.lowercased().hasPrefix("http://") || text.lowercased().hasPrefix("https://")
        if explicitScheme {
            guard let normalized = normalizeSingle(text) else { return [] }
            return [normalized]
        }

        // 未显式指定协议：私有/内网 IP 优先 http（自动补 8098），外部域名优先 https 再回退 http
        let probeHTTP = "http://" + text
        guard let probeComponents = URLComponents(string: probeHTTP),
              let host = probeComponents.host, !host.isEmpty else {
            return []
        }

        let hasExplicitPort = (probeComponents.port != nil)
        let localHost = isLocalOrPrivateHost(host)

        var candidates: [String] = []
        if localHost {
            if let httpURL = normalizeSingle("http://" + text, defaultLocalPort: !hasExplicitPort) {
                candidates.append(httpURL)
            }
            if let httpsURL = normalizeSingle("https://" + text, defaultLocalPort: false) {
                candidates.append(httpsURL)
            }
        } else {
            if let httpsURL = normalizeSingle("https://" + text, defaultLocalPort: false) {
                candidates.append(httpsURL)
            }
            if let httpURL = normalizeSingle("http://" + text, defaultLocalPort: false) {
                candidates.append(httpURL)
            }
        }
        return candidates
    }

    static func normalize(_ raw: String) -> String? {
        candidateURLs(for: raw).first
    }

    static func normalizeBaseURL(from url: URL) -> String? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = components.host, !host.isEmpty else {
            return nil
        }
        components.scheme = scheme
        components.host = host
        components.path = ""
        components.query = nil
        components.fragment = nil
        if (scheme == "http" && components.port == 80) || (scheme == "https" && components.port == 443) {
            components.port = nil
        }
        guard var result = components.url?.absoluteString else { return nil }
        while result.hasSuffix("/") { result.removeLast() }
        return result
    }

    private static func normalizeSingle(_ text: String, defaultLocalPort: Bool = true) -> String? {
        guard var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = components.host, !host.isEmpty else {
            return nil
        }

        components.scheme = scheme
        components.host = host
        components.path = ""
        components.query = nil
        components.fragment = nil

        if defaultLocalPort && components.port == nil && scheme == "http" && isLocalOrPrivateHost(host) {
            components.port = 8098
        }

        guard var result = components.url?.absoluteString else { return nil }
        while result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }

    static func isLocalOrPrivateHost(_ host: String) -> Bool {
        let lower = host.lowercased()
        if lower == "localhost" || lower == "127.0.0.1" || lower.hasSuffix(".local") || lower.hasSuffix(".lan") {
            return true
        }
        return isPrivateIPv4(lower)
    }

    static func isPrivateIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ $0 >= 0 && $0 <= 255 }) else { return false }
        if parts[0] == 10 { return true }
        if parts[0] == 172 && (16...31).contains(parts[1]) { return true }
        if parts[0] == 192 && parts[1] == 168 { return true }
        // CGNAT / Tailscale 网段 (100.64.0.0/10)
        if parts[0] == 100 && (64...127).contains(parts[1]) { return true }
        return false
    }
}

@MainActor
final class ServerStore: ObservableObject {
    @Published private(set) var servers: [SavedServer] = []
    @Published private(set) var activeServerURL: String?

    private let serversKey = "lanplayer.savedServers.v1"
    private let activeKey = "lanplayer.activeServer.v1"

    init() {
        load()
    }

    var activeServer: SavedServer? {
        guard let activeServerURL else { return nil }
        return servers.first { $0.baseURL == activeServerURL }
    }

    func upsert(baseURL: String, name: String? = nil, version: String = "") {
        let displayName = (name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? URL(string: baseURL)?.host ?? baseURL

        if let index = servers.firstIndex(where: { $0.baseURL == baseURL }) {
            servers[index].lastConnectedAt = Date()
            if !version.isEmpty { servers[index].lastVersion = version }
            if let name, !name.isEmpty { servers[index].name = name }
        } else {
            let entry = SavedServer(
                name: displayName,
                baseURL: baseURL,
                lastConnectedAt: Date(),
                lastVersion: version
            )
            servers.insert(entry, at: 0)
        }
        servers.sort { $0.lastConnectedAt > $1.lastConnectedAt }
        activeServerURL = baseURL
        persist()
    }

    func select(_ server: SavedServer) {
        activeServerURL = server.baseURL
        persist()
    }

    func clearActive() {
        activeServerURL = nil
        UserDefaults.standard.removeObject(forKey: activeKey)
    }

    func remove(_ server: SavedServer) {
        servers.removeAll { $0.baseURL == server.baseURL }
        KeychainStore.deleteToken(for: server.baseURL)
        if activeServerURL == server.baseURL {
            activeServerURL = nil
        }
        persist()
    }

    private func load() {
        if let data = UserDefaults.standard.data(forKey: serversKey),
           let decoded = try? JSONDecoder().decode([SavedServer].self, from: data) {
            servers = decoded
        }
        activeServerURL = UserDefaults.standard.string(forKey: activeKey)
    }

    private func persist() {
        if let encoded = try? JSONEncoder().encode(servers) {
            UserDefaults.standard.set(encoded, forKey: serversKey)
        }
        if let activeServerURL {
            UserDefaults.standard.set(activeServerURL, forKey: activeKey)
        } else {
            UserDefaults.standard.removeObject(forKey: activeKey)
        }
    }
}
