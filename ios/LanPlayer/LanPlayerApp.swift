import SwiftUI

@main
struct LanPlayerApp: App {
    @UIApplicationDelegateAdaptor(LanPlayerAppDelegate.self) private var appDelegate
    @StateObject private var app = AppState()

    var body: some Scene {
        WindowGroup {
            RootContainerView()
                .environmentObject(app)
                .preferredColorScheme(.dark)
                .tint(LPTheme.accent)
                .task {
                    OrientationManager.shared.restoreAppDefault()
                    await app.bootstrap()
                }
        }
    }
}

private struct RootContainerView: View {
    @EnvironmentObject private var app: AppState

    var body: some View {
        ZStack {
            switch app.phase {
            case .connectServer:
                ServerConnectView()
                    .transition(.opacity)
            case .loading:
                connectingOverlay
                    .transition(.opacity)
            case .requiresAuth:
                AuthView(isModalSheet: false)
                    .transition(.opacity)
            case .ready:
                MainTabView()
                    .transition(.opacity)
            }

            // 顶部悬浮液态玻璃 Toast 通知
            if let message = app.toastMessage {
                VStack {
                    LiquidToastBanner(message: message, isError: app.toastIsError)
                        .padding(.top, 12)
                        .padding(.horizontal, 20)
                    Spacer()
                }
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(100)
                .allowsHitTesting(false)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: app.phase)
        .fullScreenCover(item: $app.activePlayback) { request in
            PlayerScreenView(request: request)
                .environmentObject(app)
        }
        .sheet(isPresented: $app.showAuthSheet) {
            AuthView(isModalSheet: true)
                .environmentObject(app)
                .preferredColorScheme(.dark)
        }
    }

    private var connectingOverlay: some View {
        ZStack {
            LiquidAmbientBackground()
            VStack(spacing: 16) {
                LanPlayerLogoMark(size: 60)
                ProgressView()
                    .tint(LPTheme.accentBright)
                    .scaleEffect(1.1)
                Text("正在连接 LanPlayer 主机…")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(LPTheme.textSecondary)
            }
            .padding(28)
            .liquidGlassCard(.regular, cornerRadius: 26, shadowRadius: 24)
        }
    }
}
