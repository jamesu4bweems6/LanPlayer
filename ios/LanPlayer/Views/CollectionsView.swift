import SwiftUI

/// 收藏与观看记录合并视图
struct CollectionsView: View {
    @EnvironmentObject private var app: AppState

    enum SectionMode: String, CaseIterable, Identifiable {
        case history = "history"
        case favorites = "favorites"
        var id: String { rawValue }
        var title: String { self == .history ? "观看记录" : "我的收藏" }
        var icon: String { self == .history ? "clock.arrow.circlepath" : "heart.fill" }
    }

    @State private var section: SectionMode = .history
    @State private var items: [VideoItem] = []
    @State private var hasMore: Bool = false
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            if !app.authenticated {
                VStack(spacing: 16) {
                    Image(systemName: section.icon)
                        .font(.system(size: 40))
                        .foregroundStyle(LPTheme.accentBright)
                    Text("登录后同步收藏与观看进度")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(LPTheme.textPrimary)
                    Text("当前处于访客模式，登录账户即可跨设备云同步个人收藏和续播位置。")
                        .font(.system(size: 13.5))
                        .foregroundStyle(LPTheme.textSecondary)
                        .multilineTextAlignment(.center)
                    Button {
                        app.showAuthSheet = true
                    } label: {
                        Text("登录账户")
                            .padding(.horizontal, 28)
                            .frame(height: 46)
                    }
                    .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 16))
                }
                .padding(26)
                .liquidGlassCard(.regular, cornerRadius: 26)
                .padding(.horizontal, 22)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        // 分段胶囊切换
                        HStack(spacing: 6) {
                            ForEach(SectionMode.allCases) { mode in
                                let selected = (section == mode)
                                Button {
                                    Haptics.selection()
                                    withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                        section = mode
                                    }
                                } label: {
                                    Label(mode.title, systemImage: mode.icon)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(selected ? LPTheme.accentInk : LPTheme.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 38)
                                        .background {
                                            if selected { Capsule().fill(LPTheme.brandGradient) }
                                        }
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(4)
                        .liquidGlassCapsule(.regular, shadowRadius: 8)

                        if section == .favorites && !items.isEmpty {
                            HStack(spacing: 10) {
                                Button {
                                    Haptics.medium()
                                    launchFavoritesQueue(shuffled: false)
                                } label: {
                                    Label("顺序播放收藏", systemImage: "play.fill")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 38)
                                }
                                .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 13))

                                Button {
                                    Haptics.light()
                                    launchFavoritesQueue(shuffled: true)
                                } label: {
                                    Label("随机播放", systemImage: "shuffle")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(LPTheme.cyan)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 38)
                                }
                                .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.cyan), cornerRadius: 13))
                            }
                        }

                        if let errorMessage, items.isEmpty {
                            Text(errorMessage)
                                .font(.system(size: 14))
                                .foregroundStyle(LPTheme.danger)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 40)
                        } else if items.isEmpty && !isLoading {
                            VStack(spacing: 10) {
                                Image(systemName: section.icon)
                                    .font(.system(size: 38))
                                    .foregroundStyle(LPTheme.textSecondary.opacity(0.6))
                                Text(section == .history ? "还没有观看记录" : "还没有收藏视频，在影片详情页点击收藏即可添加")
                                    .font(.system(size: 14))
                                    .foregroundStyle(LPTheme.textSecondary)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 60)
                        } else {
                            LazyVGrid(columns: columns, spacing: 16) {
                                ForEach(items) { video in
                                    ZStack(alignment: .topTrailing) {
                                        NavigationLink(value: video) {
                                            VideoGlassCard(
                                                video: video,
                                                isPoster: false,
                                                showResumeBadge: section == .history
                                            )
                                        }
                                        .buttonStyle(.plain)

                                        if section == .history {
                                            Button {
                                                Haptics.light()
                                                removeHistory(video)
                                            } label: {
                                                Image(systemName: "xmark")
                                                    .font(.system(size: 10, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .padding(7)
                                                    .background(Circle().fill(Color.black.opacity(0.68)))
                                                    .overlay(Circle().stroke(Color.white.opacity(0.28), lineWidth: 0.8))
                                            }
                                            .buttonStyle(.plain)
                                            .padding(8)
                                        }
                                    }
                                    .onAppear {
                                        if video.id == items.last?.id && hasMore && !isLoading {
                                            Task { await load(append: true) }
                                        }
                                    }
                                }
                            }
                        }

                        if isLoading {
                            HStack {
                                Spacer()
                                ProgressView().tint(LPTheme.accentBright)
                                Spacer()
                            }
                            .padding(.vertical, 14)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 32)
                }
                .refreshable {
                    await load(append: false)
                }
            }
        }
        .navigationTitle(section.title)
        .navigationBarTitleDisplayMode(.large)
        .task(id: "\(section.rawValue)-\(app.refreshToken)-\(app.authenticated)") {
            guard app.authenticated else { return }
            await load(append: false)
        }
    }

    private func load(append: Bool) async {
        isLoading = true
        errorMessage = nil
        do {
            let res = try await app.api.fetchVideos(
                sort: .added,
                filter: section.rawValue,
                offset: append ? items.count : 0
            )
            if append {
                items.append(contentsOf: res.items)
            } else {
                items = res.items
            }
            hasMore = res.more
        } catch let err as APIError where err.isUnauthorized {
            app.handleSessionExpired()
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func removeHistory(_ video: VideoItem) {
        Task {
            do {
                try await app.api.removeProgress(videoID: video.id)
                withAnimation(.easeOut(duration: 0.2)) {
                    items.removeAll { $0.id == video.id }
                }
                app.notify("已移除观看记录")
                app.triggerRefresh()
            } catch {
                app.notify(error.localizedDescription, isError: true)
            }
        }
    }

    private func launchFavoritesQueue(shuffled: Bool) {
        Task {
            do {
                let entries = try await app.api.fetchQueue(sort: .added, filter: "favorites", mode: "tree")
                guard !entries.isEmpty else { return }
                let first = shuffled ? (entries.randomElement() ?? entries[0]) : entries[0]
                app.play(videoID: first.id, startAtZero: false, presetQueue: entries, shuffled: shuffled)
            } catch {
                app.notify(error.localizedDescription, isError: true)
            }
        }
    }
}
