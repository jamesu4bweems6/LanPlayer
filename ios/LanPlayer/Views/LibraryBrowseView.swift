import SwiftUI

/// 媒体库浏览页：支持 PIN 解锁/重锁、全部/文件夹视图、目录面包屑、排序/状态筛选与连播队列启动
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
                // 视图模式 & 排序筛选液态工具栏
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        // 全部 / 文件夹 分段胶囊
                        HStack(spacing: 4) {
                            segmentChip(title: "全部", icon: "square.grid.2x2", selected: !folderMode) {
                                folderMode = false
                                currentFolder = ""
                                sort = .added
                            }
                            segmentChip(title: "文件夹", icon: "folder", selected: folderMode) {
                                folderMode = true
                                currentFolder = ""
                                sort = .title
                            }
                        }
                        .padding(3)
                        .liquidGlassCapsule(.clear, shadowRadius: 4)

                        Spacer()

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
                                HStack(spacing: 4) {
                                    Image(systemName: "line.3.horizontal.decrease.circle")
                                    Text(filter == .all ? "筛选" : filter.title)
                                }
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(filter == .all ? LPTheme.textPrimary : LPTheme.accentBright)
                                .padding(.horizontal, 11)
                                .frame(height: 34)
                                .liquidGlassCapsule(filter == .all ? .clear : .tinted(LPTheme.accent), shadowRadius: 4)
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
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.up.arrow.down")
                                Text(sort.title)
                            }
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(LPTheme.textPrimary)
                            .padding(.horizontal, 11)
                            .frame(height: 34)
                            .liquidGlassCapsule(.clear, shadowRadius: 4)
                        }
                    }

                    // 顺序播放 / 随机播放
                    if !videos.isEmpty || !folders.isEmpty {
                        HStack(spacing: 10) {
                            Button {
                                Haptics.medium()
                                launchQueue(shuffled: false)
                            } label: {
                                Label("顺序播放", systemImage: "play.fill")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 38)
                            }
                            .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 13))

                            Button {
                                Haptics.light()
                                launchQueue(shuffled: true)
                            } label: {
                                Label("随机播放", systemImage: "shuffle")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(LPTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 38)
                            }
                            .buttonStyle(LiquidGlassButtonStyle(variant: .regular, cornerRadius: 13))
                        }
                    }
                }
                .padding(.horizontal, 18)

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
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .liquidGlassCapsule(.tinted(LPTheme.accent), shadowRadius: 0)
                                }
                            }
                            Button {
                                currentFolder = ""
                            } label: {
                                Text("根目录")
                                    .font(.system(size: 13, weight: breadcrumbs.isEmpty ? .bold : .medium))
                                    .foregroundStyle(breadcrumbs.isEmpty ? LPTheme.accentBright : LPTheme.textSecondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .liquidGlassCapsule(.clear, shadowRadius: 0)
                            }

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
                                        .font(.system(size: 13, weight: isLast ? .bold : .medium))
                                        .foregroundStyle(isLast ? LPTheme.accentBright : LPTheme.textSecondary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .liquidGlassCapsule(.clear, shadowRadius: 0)
                                }
                            }
                        }
                        .padding(.horizontal, 18)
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
                                    Image(systemName: "folder.fill")
                                        .font(.system(size: 20))
                                        .foregroundStyle(LPTheme.accentBright)
                                        .frame(width: 38, height: 38)
                                        .liquidGlass(.tinted(LPTheme.accent), in: Circle(), shadowRadius: 4)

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
                                        .foregroundStyle(LPTheme.textSecondary)
                                }
                                .padding(12)
                                .liquidGlassCard(.regular, cornerRadius: 18, shadowRadius: 8)
                            }
                        }
                    }
                    .padding(.horizontal, 18)
                }

                // 视频网格
                if let errorMessage, videos.isEmpty && folders.isEmpty {
                    VStack(spacing: 12) {
                        Text(errorMessage)
                            .font(.system(size: 14))
                            .foregroundStyle(LPTheme.danger)
                        Button("重试") { Task { await loadVideos(append: false) } }
                            .padding(.horizontal, 20)
                            .frame(height: 38)
                            .buttonStyle(LiquidGlassButtonStyle(variant: .regular))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 44)
                } else if videos.isEmpty && folders.isEmpty && !isLoading {
                    VStack(spacing: 10) {
                        Image(systemName: "film")
                            .font(.system(size: 36))
                            .foregroundStyle(LPTheme.textSecondary.opacity(0.6))
                        Text(filter != .all ? "没有符合当前筛选条件的视频" : "此目录下还没有视频")
                            .font(.system(size: 14))
                            .foregroundStyle(LPTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 52)
                } else if !videos.isEmpty {
                    let gridColumns = usePosterGrid
                        ? [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]
                        : [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

                    LazyVGrid(columns: gridColumns, spacing: 16) {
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
                    .padding(.horizontal, 18)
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
            .padding(.bottom, 110)
        }
        .refreshable {
            await loadVideos(append: false)
        }
    }

    // MARK: - PIN Unlock Glass Panel

    private func unlockPanel(_ lib: LibraryItem) -> some View {
        VStack(spacing: 18) {
            Image(systemName: "lock.shield.fill")
                .font(.system(size: 42))
                .foregroundStyle(LPTheme.accentBright)

            VStack(spacing: 6) {
                Text("解锁「\(lib.name)」")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(LPTheme.textPrimary)
                Text("本次解锁在当前设备上有效 12 小时，也可随时主动锁定。")
                    .font(.system(size: 13))
                    .foregroundStyle(LPTheme.textSecondary)
                    .multilineTextAlignment(.center)
            }

            LiquidGlassField(icon: "number.square.fill") {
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
        .liquidGlassCard(.regular, cornerRadius: 26, shadowRadius: 22)
        .padding(.horizontal, 22)
    }

    private func segmentChip(title: String, icon: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(selected ? LPTheme.accentInk : LPTheme.textSecondary)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background {
                if selected { Capsule().fill(LPTheme.brandGradient) }
            }
        }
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
