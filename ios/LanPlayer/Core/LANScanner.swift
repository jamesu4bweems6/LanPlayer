import Foundation
import Darwin

struct DiscoveredHost: Identifiable, Hashable, Sendable {
    var id: String { baseURL }
    let baseURL: String
    let ip: String
    let port: Int
    let version: String
    let loginRequired: Bool
}

/// 在当前 Wi-Fi 局域网 /24 子网内快速探测运行中的 LanPlayer 主机
actor LANScanner {
    func scan(port: Int = 8098) async -> [DiscoveredHost] {
        guard let localIP = Self.localWiFiIPv4() else { return [] }
        let octets = localIP.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4 else { return [] }
        let prefix = "\(octets[0]).\(octets[1]).\(octets[2])"

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 1.1
        config.timeoutIntervalForResource = 1.4
        config.waitsForConnectivity = false
        config.connectionProxyDictionary = [:]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        let targets = (1...254).compactMap { host -> String? in
            host == octets[3] ? nil : "\(prefix).\(host)"
        }

        var found: [DiscoveredHost] = []
        let maxConcurrency = 28

        await withTaskGroup(of: DiscoveredHost?.self) { group in
            var iterator = targets.makeIterator()
            for _ in 0..<maxConcurrency {
                if let ip = iterator.next() {
                    group.addTask {
                        await Self.probe(ip: ip, port: port, session: session)
                    }
                }
            }

            for await result in group {
                if let host = result {
                    found.append(host)
                }
                if let ip = iterator.next() {
                    group.addTask {
                        await Self.probe(ip: ip, port: port, session: session)
                    }
                }
            }
        }

        return found.sorted { $0.ip < $1.ip }
    }

    private static func probe(ip: String, port: Int, session: URLSession) async -> DiscoveredHost? {
        let baseURL = "http://\(ip):\(port)"
        guard let url = URL(string: "\(baseURL)/api/session") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 1.1
        req.setValue("LanPlayer-iOS-Discovery", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            let decoded = try JSONDecoder().decode(SessionResponse.self, from: data)
            guard !decoded.version.isEmpty || decoded.registered || decoded.authorized else { return nil }
            return DiscoveredHost(
                baseURL: baseURL,
                ip: ip,
                port: port,
                version: decoded.version,
                loginRequired: decoded.loginRequired
            )
        } catch {
            return nil
        }
    }

    static func localWiFiIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var fallback: String?
        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr

        while let current = ptr {
            let flags = Int32(current.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0

            if isUp && !isLoopback, let sa = current.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                var addr = sa.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
                var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                if inet_ntop(AF_INET, &addr, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil {
                    let ip = String(cString: buffer)
                    let name = String(cString: current.pointee.ifa_name)
                    if name == "en0" {
                        return ip
                    }
                    if fallback == nil && (name.hasPrefix("en") || name.hasPrefix("bridge")) {
                        fallback = ip
                    }
                }
            }
            ptr = current.pointee.ifa_next
        }
        return fallback
    }
}
