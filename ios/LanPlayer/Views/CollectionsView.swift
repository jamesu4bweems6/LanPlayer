import SwiftUI

/// 收藏与观看记录合并视图（采用系统原生分段控制器）
struct CollectionsView: View {
    @EnvironmentObject private var app: AppState

    enum SectionMode: String, CaseIterable, Identifiable {
        case history = "history"
        case favorites = "favorites"
        var id: String { rawValue }
        var title: String { self == .history ? "观看记录" : "我的收藏" }
        var icon: String { self == .history ? "clock" : "heart" }
    }

    @State private var section: SectionMode = .history
    @State private var items: [VideoItem] = []
    @State private var hasMore: Bool = false
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            if !app.authenticated {
                VStack(spacing: 14) {
                    Image(systemName: section.icon)
                        .font(.system(size: 34, weight: .light))
                        .foregroundStyle(LPTheme.textSecondary)
                    Text("登录后同步收藏与观看记录")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(LPTheme.textPrimary)
                    Text("同一账户可在多台设备间保持续播进度。")
                        .font(.system(size: 13.5))
                        .foregroundStyle(LPTheme.textSecondary)
                        .multilineTextAlignment(.center)
                    Button {
                        app.showAuthSheet = true
                    } label: {
                        Text("登录账户")
                            .padding(.horizontal, 26)
                            .frame(height: 44)
                    }
                    .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 13))
                    .padding(.top, 4)
                }
                .padding(28)
                .frame(maxWidth: .infinity)
                .liquidGlassCard(.regular, cornerRadius: 20)
                .padding(.horizontal, 20)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Picker("分类", selection: $section) {
                            ForEach(SectionMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        if section == .favorites && !items.isEmpty {
                            HStack(spacing: 10) {
                                Button {
                                    Haptics.medium()
                                    launchFavoritesQueue(shuffled: false)
                                } label: {
                                    Label("顺序播放", systemImage: "play.fill")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 38)
                                }
                                .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 11))

                                Button {
                                    Haptics.light()
                                    launchFavoritesQueue(shuffled: true)
                                } label: {
                                    Label("随机播放", systemImage: "shuffle")
                                        .font(.system(size: 13.5, weight: .medium))
                                        .foregroundStyle(LPTheme.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 38)
                                }
                                .buttonStyle(LiquidGlassButtonStyle(variant: .regular, cornerRadius: 11))
                            }
                        }

                        if let errorMessage, items.isEmpty {
                            Text(errorMessage)
                                .font(.system(size: 14))
                                .foregroundStyle(LPTheme.danger)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 44)
                        } else if items.isEmpty && !isLoading {
                            VStack(spacing: 10) {
                                Image(systemName: section.icon)
                                    .font(.system(size: 32, weight: .light))
                                    .foregroundStyle(LPTheme.textTertiary)
                                Text(section == .history ? "还没有观看记录" : "还没有收藏视频")
                                    .font(.system(size: 14.5))
                                    .foregroundStyle(LPTheme.textSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.top, 72)
                        } else {
                            LazyVGrid(columns: columns, spacing: 14) {
                                ForEach(items) { video in
                                    ZStack(alignment: .topTrailing) {
                                        NavigationLink(value: video) {
                                            VideoGlassCard(
                                                video: video,
                                                isPoster: false,
                                                showResumeInfo: section == .history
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
                                                    .frame(width: 24, height: 24)
                                                    .background(Circle().fill(Color.black.opacity(0.65)))
                                            }
                                            .buttonStyle(.plain)
                                            .padding(6)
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
                                ProgressView().tint(LPTheme.accent)
                                Spacer()
                            }
                            .padding(.vertical, 14)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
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
