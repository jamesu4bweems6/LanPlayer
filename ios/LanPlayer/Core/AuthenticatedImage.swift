import SwiftUI
import UIKit

/// 带 Cookie 鉴权的异步图片缓存管理器（解决原生 AsyncImage 无法附带 lanplayer_session Cookie 的问题）
@MainActor
final class AuthenticatedImageCache {
    static let shared = AuthenticatedImageCache()

    private let memory = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]

    private init() {
        memory.countLimit = 220
        memory.totalCostLimit = 90 * 1024 * 1024
    }

    func cached(for key: String) -> UIImage? {
        memory.object(forKey: key as NSString)
    }

    func load(url: URL, api: LanPlayerAPI) async -> UIImage? {
        let key = url.absoluteString
        if let hit = memory.object(forKey: key as NSString) {
            return hit
        }
        if let existing = inFlight[key] {
            return await existing.value
        }

        let task = Task<UIImage?, Never> {
            do {
                let data = try await api.fetchImageData(url: url)
                guard let image = UIImage(data: data) else { return nil }
                return image
            } catch {
                return nil
            }
        }
        inFlight[key] = task
        let image = await task.value
        inFlight[key] = nil

        if let image {
            let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
            memory.setObject(image, forKey: key as NSString, cost: max(cost, 1))
        }
        return image
    }

    func clear() {
        memory.removeAllObjects()
    }
}

/// 鉴权异步封面/海报视图：严格锁定父容器几何边界，防止 .fill 图片撑爆网格或卡片排版
struct AuthenticatedCoverView: View {
    @EnvironmentObject private var app: AppState

    let videoID: Int64
    let coverVersion: Int64
    var contentMode: ContentMode = .fill
    var placeholderIcon: String = "film"

    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .overlay {
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.11, green: 0.17, blue: 0.15),
                            Color(red: 0.06, green: 0.09, blue: 0.08)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )

                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .aspectRatio(contentMode: contentMode)
                            .transition(.opacity.animation(.easeOut(duration: 0.2)))
                    } else {
                        Image(systemName: placeholderIcon)
                            .font(.system(size: 26, weight: .light))
                            .foregroundStyle(LPTheme.accent.opacity(0.40))
                    }
                }
            }
            .clipped()
            .task(id: "\(videoID)-\(coverVersion)-\(app.activeBaseURL ?? "")") {
                guard coverVersion > 0 else {
                    image = nil
                    return
                }
                guard let url = await app.api.coverURL(videoID: videoID, version: coverVersion) else {
                    return
                }
                if let cached = AuthenticatedImageCache.shared.cached(for: url.absoluteString) {
                    self.image = cached
                    return
                }
                let loaded = await AuthenticatedImageCache.shared.load(url: url, api: app.api)
                if !Task.isCancelled {
                    self.image = loaded
                }
            }
    }
}
