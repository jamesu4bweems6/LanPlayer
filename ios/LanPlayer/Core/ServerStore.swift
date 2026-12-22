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
    static func normalize(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if !text.contains("://") {
            text = "http://" + text
        }

        guard var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = components.host, !host.isEmpty else {
            return nil
        }

        components.scheme = scheme
        components.host = host
        // 清理路径、查询与片段，保留站点根地址
        components.path = ""
        components.query = nil
        components.fragment = nil

        // 若未指定端口且是私有 IPv4 地址（http），默认补全 LanPlayer 默认端口 8098
        if components.port == nil && scheme == "http" && isPrivateIPv4(host) {
            components.port = 8098
        }

        guard var result = components.url?.absoluteString else { return nil }
        while result.hasSuffix("/") {
            result.removeLast()
        }
        return result
    }

    private static func isPrivateIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, parts.allSatisfy({ $0 >= 0 && $0 <= 255 }) else { return false }
        if parts[0] == 10 { return true }
        if parts[0] == 172 && (16...31).contains(parts[1]) { return true }
        if parts[0] == 192 && parts[1] == 168 { return true }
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
