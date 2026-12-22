import SwiftUI

/// 媒体库浏览页：原生分段切换、导航栏排序/筛选菜单、紧凑播控与分组文件夹视图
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
            if library?.locked != true {
                ToolbarItemGroup(placement: .topBarTrailing) {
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
                            Image(systemName: filter == .all ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                                .foregroundStyle(filter == .all ? LPTheme.textPrimary : LPTheme.accent)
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
                        Image(systemName: "arrow.up.arrow.down")
                    }

                    if let lib = library, lib.protected, !lib.locked, !app.user.admin {
                        Button {
                            Task { await lockLibrary(lib) }
                        } label: {
                            Image(systemName: "lock.fill")
                                .foregroundStyle(LPTheme.warning)
                        }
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
                // 紧凑原生分段切换（全部 / 文件夹）
                Picker("浏览模式", selection: $folderMode) {
                    Text("全部").tag(false)
                    Text("文件夹").tag(true)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .onChange(of: folderMode) { _, isFolder in
                    currentFolder = ""
                    sort = isFolder ? .title : .added
                }

                // 轻巧的顺序/随机播放条
                if !videos.isEmpty || !folders.isEmpty {
                    HStack(spacing: 10) {
                        Button {
                            Haptics.medium()
                            launchQueue(shuffled: false)
                        } label: {
                            Label("顺序播放", systemImage: "play.fill")
                                .font(.system(size: 14, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                        }
                        .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 11))

                        Button {
                            Haptics.light()
                            launchQueue(shuffled: true)
                        } label: {
                            Label("随机播放", systemImage: "shuffle")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(LPTheme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(variant: .regular, cornerRadius: 11))
                    }
                    .padding(.horizontal, 16)
                }

                // 文件夹面包屑
                if folderMode {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            if !breadcrumbs.isEmpty {
                                Button {
                                    Haptics.light()
                                    currentFolder = breadcrumbs.dropLast().joined(separator: "/")
                                } label: {
                                    Image(systemName: "chevron.backward")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(LPTheme.accent)
                                        .frame(width: 28, height: 28)
                                        .background(Circle().fill(Color.white.opacity(0.08)))
                                }
                                .buttonStyle(.plain)
                            }

                            Button {
                                currentFolder = ""
                            } label: {
                                Text("根目录")
                                    .font(.system(size: 13, weight: breadcrumbs.isEmpty ? .semibold : .regular))
                                    .foregroundStyle(breadcrumbs.isEmpty ? LPTheme.textPrimary : LPTheme.textSecondary)
                            }
                            .buttonStyle(.plain)

                            ForEach(Array(breadcrumbs.enumerated()), id: \.offset) { idx, part in
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(LPTheme.textTertiary)
                                let target = breadcrumbs.prefix(idx + 1).joined(separator: "/")
                                let isLast = idx == breadcrumbs.count - 1
                                Button {
                                    currentFolder = target
                                } label: {
                                    Text(part)
                                        .font(.system(size: 13, weight: isLast ? .semibold : .regular))
                                        .foregroundStyle(isLast ? LPTheme.textPrimary : LPTheme.textSecondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 2)
                    }
                }

                // 子文件夹分组列表（原生 Files 风格）
                if !folders.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(folders.enumerated()), id: \.element.id) { index, dir in
                            if index > 0 {
                                Divider().overlay(LPTheme.hairline).padding(.leading, 50)
                            }
                            Button {
                                Haptics.light()
                                currentFolder = currentFolder.isEmpty ? dir.name : "\(currentFolder)/\(dir.name)"
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "folder.fill")
                                        .font(.system(size: 19))
                                        .foregroundStyle(LPTheme.accent)
                                        .frame(width: 26)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(dir.name)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(LPTheme.textPrimary)
                                            .lineLimit(1)
                                        Text("\(dir.count) 个视频")
                                            .font(.system(size: 12))
                                            .foregroundStyle(LPTheme.textSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(LPTheme.textTertiary)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .liquidGlassCard(.regular, cornerRadius: 16)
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
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(LPTheme.textPrimary)
                                .padding(.horizontal, 22)
                                .frame(height: 38)
                        }
                        .buttonStyle(LiquidGlassButtonStyle(variant: .regular, cornerRadius: 10))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                } else if videos.isEmpty && folders.isEmpty && !isLoading {
                    VStack(spacing: 10) {
                        Image(systemName: "film")
                            .font(.system(size: 32, weight: .light))
                            .foregroundStyle(LPTheme.textTertiary)
                        Text(filter != .all ? "没有符合条件的视频" : "这里还没有视频")
                            .font(.system(size: 14))
                            .foregroundStyle(LPTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 56)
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
                        ProgressView().tint(LPTheme.accent)
                        Spacer()
                    }
                    .padding(.vertical, 16)
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .refreshable {
            await loadVideos(append: false)
        }
    }

    private func unlockPanel(_ lib: LibraryItem) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(LPTheme.warning)

            VStack(spacing: 5) {
                Text("解锁「\(lib.name)」")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(LPTheme.textPrimary)
                Text("解锁后在当前设备有效 12 小时。")
                    .font(.system(size: 13.5))
                    .foregroundStyle(LPTheme.textSecondary)
            }

            LiquidGlassField(icon: "number") {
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
                    Text(isUnlocking ? "正在解锁…" : "解锁")
                }
                .frame(maxWidth: .infinity)
                .frame(height: 46)
            }
            .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 13))
            .disabled(isUnlocking || pinInput.count < 4)
            .opacity((isUnlocking || pinInput.count < 4) ? 0.5 : 1)
        }
        .padding(22)
        .liquidGlassCard(.regular, cornerRadius: 20)
        .padding(.horizontal, 20)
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
