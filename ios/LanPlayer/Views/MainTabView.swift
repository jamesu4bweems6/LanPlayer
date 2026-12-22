import SwiftUI

enum AppTab: Int, CaseIterable, Identifiable {
    case home
    case libraries
    case search
    case collections
    case settings

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .home: return "首页"
        case .libraries: return "媒体库"
        case .search: return "搜索"
        case .collections: return "收藏"
        case .settings: return "设置"
        }
    }

    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .libraries: return "square.stack.3d.up.fill"
        case .search: return "magnifyingglass"
        case .collections: return "heart.text.square.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

/// 主应用液态玻璃导航骨架（iOS 26+ 自动使用系统原生 Liquid Glass TabBar；iOS 17–18 渲染悬浮液态玻璃胶囊底栏）
struct MainTabView: View {
    @EnvironmentObject private var app: AppState
    @State private var selectedTab: AppTab = .home
    @Namespace private var tabHighlightNamespace

    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            nativeLiquidTabView
        } else {
            floatingGlassTabShell
        }
        #else
        floatingGlassTabShell
        #endif
    }

    #if compiler(>=6.2)
    @available(iOS 26.0, *)
    private var nativeLiquidTabView: some View {
        TabView(selection: $selectedTab) {
            Tab("首页", systemImage: "house.fill", value: AppTab.home) {
                tabNavigationStack { HomeView(onSelectTab: { selectedTab = $0 }) }
            }
            Tab("媒体库", systemImage: "square.stack.3d.up.fill", value: AppTab.libraries) {
                tabNavigationStack { LibrariesView() }
            }
            Tab("收藏", systemImage: "heart.text.square.fill", value: AppTab.collections) {
                tabNavigationStack { CollectionsView() }
            }
            Tab("设置", systemImage: "gearshape.fill", value: AppTab.settings) {
                tabNavigationStack { SettingsView() }
            }
            Tab(value: AppTab.search, role: .search) {
                tabNavigationStack { SearchView() }
            }
        }
        .tint(LPTheme.accent)
        .tabBarMinimizeBehavior(.onScrollDown)
    }
    #endif

    /// iOS 17–18 专属高保真悬浮液态玻璃胶囊导航栏
    private var floatingGlassTabShell: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch selectedTab {
                case .home:
                    tabNavigationStack { HomeView(onSelectTab: { selectedTab = $0 }) }
                case .libraries:
                    tabNavigationStack { LibrariesView() }
                case .search:
                    tabNavigationStack { SearchView() }
                case .collections:
                    tabNavigationStack { CollectionsView() }
                case .settings:
                    tabNavigationStack { SettingsView() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // 悬浮液态玻璃胶囊底栏
            LiquidGlassContainer(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach(AppTab.allCases) { tab in
                        let isSelected = (selectedTab == tab)
                        Button {
                            guard selectedTab != tab else { return }
                            if app.preferHapticFeedback { Haptics.selection() }
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                                selectedTab = tab
                            }
                        } label: {
                            VStack(spacing: 3) {
                                Image(systemName: tab.icon)
                                    .font(.system(size: 17, weight: isSelected ? .bold : .medium))
                                Text(tab.title)
                                    .font(.system(size: 10.5, weight: isSelected ? .bold : .medium))
                            }
                            .foregroundStyle(isSelected ? LPTheme.accentBright : LPTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background {
                                if isSelected {
                                    Capsule()
                                        .fill(LPTheme.accent.opacity(0.22))
                                        .overlay(
                                            Capsule()
                                                .stroke(LPTheme.accentBright.opacity(0.42), lineWidth: 0.8)
                                        )
                                        .matchedGeometryEffect(id: "liquidTabPill", in: tabHighlightNamespace)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .liquidGlassCapsule(.regular, shadowRadius: 22)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 8)
        }
    }

    private func tabNavigationStack<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        NavigationStack {
            content()
                .navigationDestination(for: LibraryItem.self) { lib in
                    LibraryBrowseView(libraryID: lib.id)
                }
                .navigationDestination(for: VideoItem.self) { video in
                    VideoDetailView(videoID: video.id, initialVideo: video)
                }
        }
    }
}
