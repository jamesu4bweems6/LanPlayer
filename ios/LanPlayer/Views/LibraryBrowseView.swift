import SwiftUI

/// 媒体库浏览页：宽敞不拥挤的两行工具栏、着色分段与菜单、PIN 解锁、文件夹面包屑与分页网格
struct LibraryBrowseView: View {
    @EnvironmentObject private var app: AppState

    let libraryID: Int64

    @State private var folderMode: Bool = false
    @State private var currentFolder: String = ""
    @State private var sort: VideoSort = .added
    @State private var filter: WatchFilter = .all

    @State private var videos: [VideoItem] = []
    @State private var folders: [FolderItem] = []
    @State private var hasMore: Bool = false
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    @State private var pinInput: String = ""
    @State private var pinError: String?
    @State private var isUnlocking: Bool = false

    private var library: LibraryItem? {
        app.libraries.first { $0.id == libraryID }
    }

    private var breadcrumbs: [String] {
        currentFolder.split(separator: "/").map(String.init).filter { !$0.isEmpty }
    }

    private var usePosterGrid: Bool {
        library?.kind == "movie"
    }

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            if let lib = library, lib.locked {
                unlockPanel(lib)
            } else {
                browseContent
            }
        }
        .navigationTitle(library?.name ?? "媒体库")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let lib = library, lib.protected, !lib.locked, !app.user.admin {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await lockLibrary(lib) }
                    } label: {
                        Label("锁定", systemImage: "lock.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(LPTheme.amber)
                    }
                }
            }
        }
        .task(id: "\(libraryID)-\(folderMode)-\(currentFolder)-\(sort.rawValue)-\(filter.rawValue)-\(app.refreshToken)") {
            guard library?.locked != true else { return }
            await loadVideos(append: false)
        }
    }

    private var browseContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 顶部控制区（分两行防止窄屏挤压截断）
                VStack(spacing: 10) {
                    // 行 1：全部 / 文件夹 整宽分段切换
                    HStack(spacing: 6) {
                        segmentChip(title: "全部影片", icon: "square.grid.2x2.fill", selected: !folderMode) {
                            folderMode = false
                            currentFolder = ""
                            sort = .added
                        }
                        segmentChip(title: "文件夹视图", icon: "folder.fill", selected: folderMode) {
                            folderMode = true
                            currentFolder = ""
                            sort = .title
                        }
                    }
                    .padding(4)
                    .liquidGlassCapsule(.regular, shadowRadius: 8)

                    // 行 2：筛选、排序与总数
                    HStack(spacing: 8) {
                        if !folderMode && app.authenticated {
                            Menu {
                                ForEach(WatchFilter.allCases) { f in
                                    Button {
                                        filter = f
                                    } label: {
                                        if filter == f {
                                            Label(f.title, systemImage: "checkmark")
                                        } else {
                                            Text(f.title)
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "line.3.horizontal.decrease.circle.fill")
                                    Text(filter == .all ? "全部状态" : filter.title)
                                        .lineLimit(1)
                                }
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(filter == .all ? LPTheme.textPrimary : LPTheme.accentBright)
                                .padding(.horizontal, 12)
                                .frame(height: 36)
                                .liquidGlassCapsule(filter == .all ? .regular : .tinted(LPTheme.accent), shadowRadius: 4)
                            }
                        }

                        Menu {
                            ForEach(VideoSort.allCases) { s in
                                Button {
                                    sort = s
                                } label: {
                                    if sort == s {
                                        Label(s.title, systemImage: "checkmark")
                                    } else {
                                        Text(s.title)
                                    }
                                }
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.up.arrow.down.circle.fill")
                                    .foregroundStyle(LPTheme.cyan)
                                Text(sort.title)
                                    .lineLimit(1)
                            }
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(LPTheme.textPrimary)
                            .padding(.horizontal, 12)
                            .frame(height: 36)
                            .liquidGlassCapsule(.tinted(LPTheme.cyan.opacity(0.65)), shadowRadius: 4)
                        }

                        Spacer(minLength: 4)

                        if let count = library?.count {
                            GlassBadge(text: "共 \(count) 项", tint: LPTheme.textSecondary, variant: .regular)
                        }
                    }

                    // 行 3：顺序播放 / 随机播放
                    if !videos.isEmpty || !folders.isEmpty {
                        HStack(spacing: 10) {
                            Button {
                                Haptics.medium()
                                launchQueue(shuffled: false)
                            } label: {
                                Label("顺序播放", systemImage: "play.fill")
                                    .font(.system(size: 14, weight: .bold))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                            }
                            .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 14))

                            Button {
                                Haptics.light()
                                launchQueue(shuffled: true)
                            } label: {
                                Label("随机播放", systemImage: "shuffle")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(LPTheme.cyan)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 40)
                            }
                            .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.cyan), cornerRadius: 14))
                        }
                    }
                }
                .padding(.horizontal, 16)

                // 文件夹面包屑
                if folderMode {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if !breadcrumbs.isEmpty {
                                Button {
                                    Haptics.light()
                                    currentFolder = breadcrumbs.dropLast().joined(separator: "/")
                                } label: {
                                    Label("上级", systemImage: "arrow.uturn.backward")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(LPTheme.accentBright)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(LPTheme.accent.opacity(0.22)))
                                        .overlay(Capsule().stroke(LPTheme.accent.opacity(0.55), lineWidth: 0.9))
                                }
                                .buttonStyle(.plain)
                            }

                            Button {
                                currentFolder = ""
                            } label: {
                                Text("根目录")
                                    .font(.system(size: 12.5, weight: breadcrumbs.isEmpty ? .bold : .medium))
                                    .foregroundStyle(breadcrumbs.isEmpty ? LPTheme.accentBright : LPTheme.textSecondary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .liquidGlassCapsule(.regular, shadowRadius: 0)
                            }
                            .buttonStyle(.plain)

                            ForEach(Array(breadcrumbs.enumerated()), id: \.offset) { idx, part in
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(LPTheme.textSecondary.opacity(0.6))
                                let target = breadcrumbs.prefix(idx + 1).joined(separator: "/")
                                let isLast = idx == breadcrumbs.count - 1
                                Button {
                                    currentFolder = target
                                } label: {
                                    Text(part)
                                        .font(.system(size: 12.5, weight: isLast ? .bold : .medium))
                                        .foregroundStyle(isLast ? LPTheme.accentBright : LPTheme.textSecondary)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .liquidGlassCapsule(isLast ? .tinted(LPTheme.accent) : .regular, shadowRadius: 0)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }
                }

                // 子文件夹列表
                if !folders.isEmpty {
                    VStack(spacing: 10) {
                        ForEach(folders) { dir in
                            Button {
                                Haptics.light()
                                currentFolder = currentFolder.isEmpty ? dir.name : "\(currentFolder)/\(dir.name)"
                            } label: {
                                HStack(spacing: 12) {
                                    TintedIconCircle(systemName: "folder.fill", color: LPTheme.accentBright, size: 40, iconSize: 18)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(dir.name)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundStyle(LPTheme.textPrimary)
                                            .lineLimit(1)
                                        Text("\(dir.count) 个视频")
                                            .font(.system(size: 12))
                                            .foregroundStyle(LPTheme.textSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(LPTheme.accentBright.opacity(0.8))
                                }
                                .padding(12)
                                .liquidGlassCard(.regular, cornerRadius: 18, shadowRadius: 8)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }

                // 视频网格
                if let errorMessage, videos.isEmpty && folders.isEmpty {
                    VStack(spacing: 12) {
                        Text(errorMessage)
                            .font(.system(size: 14))
                            .foregroundStyle(LPTheme.danger)
                            .multilineTextAlignment(.center)
                        Button {
                            Task { await loadVideos(append: false) }
                        } label: {
                            Text("重试")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(LPTheme.accentBright)
                                .padding(.horizontal, 22)
                                .frame(height: 40)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.accent), cornerRadius: 14))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
                } else if videos.isEmpty && folders.isEmpty && !isLoading {
                    VStack(spacing: 10) {
                        TintedIconCircle(systemName: "film", color: LPTheme.textSecondary, size: 54, iconSize: 22)
                        Text(filter != .all ? "没有符合当前筛选条件的视频" : "此目录下还没有视频")
                            .font(.system(size: 14))
                            .foregroundStyle(LPTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 52)
                } else if !videos.isEmpty {
                    let gridColumns = usePosterGrid
                        ? [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                        : [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

                    LazyVGrid(columns: gridColumns, spacing: 14) {
                        ForEach(videos) { item in
                            NavigationLink(value: item) {
                                VideoGlassCard(video: item, isPoster: usePosterGrid)
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                if item.id == videos.last?.id && hasMore && !isLoading {
                                    Task { await loadVideos(append: true) }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }

                if isLoading {
                    HStack {
                        Spacer()
                        ProgressView().tint(LPTheme.accentBright)
                        Spacer()
                    }
                    .padding(.vertical, 16)
                }
            }
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
        .refreshable {
            await loadVideos(append: false)
        }
    }

    // MARK: - PIN Unlock Glass Panel

    private func unlockPanel(_ lib: LibraryItem) -> some View {
        VStack(spacing: 18) {
            TintedIconCircle(systemName: "lock.shield.fill", color: LPTheme.amber, size: 68, iconSize: 30)

            VStack(spacing: 6) {
                Text("解锁「\(lib.name)」")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(LPTheme.textPrimary)
                Text("本次解锁在当前设备上有效 12 小时，也可随时主动锁定。")
                    .font(.system(size: 13))
                    .foregroundStyle(LPTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }

            LiquidGlassField(icon: "number.square.fill", iconColor: LPTheme.amber) {
                SecureField("输入 4 至 8 位数字 PIN", text: $pinInput)
                    .keyboardType(.numberPad)
                    .submitLabel(.done)
                    .onSubmit { submitUnlock(lib) }
            }

            if let pinError {
                Text(pinError)
                    .font(.system(size: 13))
                    .foregroundStyle(LPTheme.danger)
            }

            Button {
                submitUnlock(lib)
            } label: {
                HStack(spacing: 8) {
                    if isUnlocking { ProgressView().tint(LPTheme.accentInk) }
                    Text(isUnlocking ? "正在解锁…" : "解锁媒体库")
                }
                .frame(maxWidth: .infinity)
                .frame(height: 48)
            }
            .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 16))
            .disabled(isUnlocking || pinInput.count < 4)
            .opacity((isUnlocking || pinInput.count < 4) ? 0.55 : 1)
        }
        .padding(24)
        .liquidGlassCard(.regular, cornerRadius: 26, shadowRadius: 20)
        .padding(.horizontal, 20)
    }

    private func segmentChip(title: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                action()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 12.5, weight: .semibold))
                Text(title).font(.system(size: 13.5, weight: .semibold))
            }
            .foregroundStyle(selected ? LPTheme.accentInk : LPTheme.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background {
                if selected { Capsule().fill(LPTheme.brandGradient) }
            }
        }
        .buttonStyle(.plain)
    }

    private func loadVideos(append: Bool) async {
        isLoading = true
        errorMessage = nil
        do {
            let res = try await app.api.fetchVideos(
                libraryID: libraryID,
                folder: folderMode ? currentFolder : nil,
                sort: sort,
                filter: folderMode ? "" : filter.rawValue,
                offset: append ? videos.count : 0
            )
            if !append {
                folders = res.folders
                videos = res.items
            } else {
                videos.append(contentsOf: res.items)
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

    private func launchQueue(shuffled: Bool) {
        Task {
            do {
                var entries = try await app.api.fetchQueue(
                    libraryID: libraryID,
                    folder: folderMode ? currentFolder : nil,
                    sort: sort,
                    filter: folderMode ? "" : filter.rawValue,
                    mode: "tree"
                )
                guard !entries.isEmpty else {
                    app.notify("当前范围内没有可播放的视频", isError: true)
                    return
                }
                if sort == .title {
                    entries.sort {
                        let cmp = $0.title.localizedStandardCompare($1.title)
                        if cmp != .orderedSame { return cmp == .orderedAscending }
                        return $0.id < $1.id
                    }
                }
                let startEntry = shuffled ? (entries.randomElement() ?? entries[0]) : entries[0]
                app.play(videoID: startEntry.id, startAtZero: false, presetQueue: entries, shuffled: shuffled)
            } catch {
                app.notify(error.localizedDescription, isError: true)
            }
        }
    }

    private func submitUnlock(_ lib: LibraryItem) {
        pinError = nil
        isUnlocking = true
        Task {
            do {
                try await app.api.unlockLibrary(id: lib.id, pin: pinInput)
                pinInput = ""
                Haptics.success()
                await app.syncLibraries(force: true)
                app.notify("已解锁「\(lib.name)」")
            } catch {
                pinError = error.localizedDescription
                Haptics.error()
            }
            isUnlocking = false
        }
    }

    private func lockLibrary(_ lib: LibraryItem) async {
        do {
            try await app.api.lockLibrary(id: lib.id)
            await app.syncLibraries(force: true)
            app.notify("已锁定「\(lib.name)」")
        } catch {
            app.notify(error.localizedDescription, isError: true)
        }
    }
}
