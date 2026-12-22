import SwiftUI

/// 全局实时防抖搜索页
struct SearchView: View {
    @EnvironmentObject private var app: AppState

    @State private var query: String = ""
    @State private var sort: VideoSort = .added
    @State private var results: [VideoItem] = []
    @State private var hasMore: Bool = false
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var debounceTask: Task<Void, Never>?

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // 液态玻璃搜索框
                    HStack(spacing: 10) {
                        LiquidGlassField(icon: "magnifyingglass") {
                            TextField("搜索影片名称、类型或文件夹…", text: $query)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .submitLabel(.search)
                                .onSubmit { triggerSearch(immediate: true) }
                            if !query.isEmpty {
                                Button {
                                    query = ""
                                    results = []
                                    hasMore = false
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(LPTheme.textSecondary)
                                }
                            }
                        }

                        Menu {
                            ForEach(VideoSort.allCases) { s in
                                Button {
                                    sort = s
                                    triggerSearch(immediate: true)
                                } label: {
                                    if sort == s {
                                        Label(s.title, systemImage: "checkmark")
                                    } else {
                                        Text(s.title)
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(LPTheme.cyan)
                                .frame(width: 50, height: 50)
                                .liquidGlassCard(.tinted(LPTheme.cyan), cornerRadius: 15, shadowRadius: 6)
                        }
                    }

                    if !results.isEmpty {
                        HStack(spacing: 10) {
                            Button {
                                Haptics.medium()
                                launchSearchQueue(shuffled: false)
                            } label: {
                                Label("顺序播放结果", systemImage: "play.fill")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 38)
                            }
                            .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 13))

                            Button {
                                Haptics.light()
                                launchSearchQueue(shuffled: true)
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

                    if let errorMessage, results.isEmpty {
                        Text(errorMessage)
                            .font(.system(size: 14))
                            .foregroundStyle(LPTheme.danger)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else if query.trimmingCharacters(in: .whitespaces).isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "sparkle.magnifyingglass")
                                .font(.system(size: 40))
                                .foregroundStyle(LPTheme.accentBright.opacity(0.75))
                            Text("输入片名、文件夹名或类型关键词")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(LPTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 70)
                    } else if results.isEmpty && !isLoading {
                        VStack(spacing: 10) {
                            Image(systemName: "film.stack")
                                .font(.system(size: 36))
                                .foregroundStyle(LPTheme.textSecondary.opacity(0.6))
                            Text("没有找到匹配的视频")
                                .font(.system(size: 15))
                                .foregroundStyle(LPTheme.textSecondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 70)
                    } else {
                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(results) { item in
                                NavigationLink(value: item) {
                                    VideoGlassCard(video: item, isPoster: false)
                                }
                                .buttonStyle(.plain)
                                .onAppear {
                                    if item.id == results.last?.id && hasMore && !isLoading {
                                        Task { await fetchResults(append: true) }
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
            .scrollDismissesKeyboard(.interactively)
        }
        .navigationTitle("搜索")
        .navigationBarTitleDisplayMode(.large)
        .onChange(of: query) { _, _ in
            triggerSearch(immediate: false)
        }
    }

    private func triggerSearch(immediate: Bool) {
        debounceTask?.cancel()
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else {
            results = []
            hasMore = false
            isLoading = false
            return
        }
        debounceTask = Task {
            if !immediate {
                try? await Task.sleep(for: .milliseconds(240))
            }
            guard !Task.isCancelled else { return }
            await fetchResults(append: false)
        }
    }

    private func fetchResults(append: Bool) async {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        isLoading = true
        errorMessage = nil
        do {
            let res = try await app.api.fetchVideos(
                search: term,
                sort: sort,
                offset: append ? results.count : 0
            )
            if append {
                results.append(contentsOf: res.items)
            } else {
                results = res.items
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

    private func launchSearchQueue(shuffled: Bool) {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return }
        Task {
            do {
                let entries = try await app.api.fetchQueue(search: term, sort: sort, mode: "tree")
                guard !entries.isEmpty else {
                    app.notify("没有可播放的搜索结果", isError: true)
                    return
                }
                let first = shuffled ? (entries.randomElement() ?? entries[0]) : entries[0]
                app.play(videoID: first.id, startAtZero: false, presetQueue: entries, shuffled: shuffled)
            } catch {
                app.notify(error.localizedDescription, isError: true)
            }
        }
    }
}
