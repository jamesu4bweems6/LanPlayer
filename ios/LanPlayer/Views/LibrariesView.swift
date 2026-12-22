import SwiftUI

/// 媒体库总览网格页
struct LibrariesView: View {
    @EnvironmentObject private var app: AppState

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if app.scan.running {
                        ScanProgressBanner(scan: app.scan)
                    }

                    if app.libraries.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "folder.badge.questionmark")
                                .font(.system(size: 40))
                                .foregroundStyle(LPTheme.textSecondary)
                            Text("暂无媒体库")
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(LPTheme.textPrimary)
                            Text("请在主机端添加本地视频文件夹，或由管理员分配权限。")
                                .font(.system(size: 13))
                                .foregroundStyle(LPTheme.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .padding(32)
                        .frame(maxWidth: .infinity)
                        .liquidGlassCard(.regular, cornerRadius: 24)
                    } else {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(app.libraries) { lib in
                                NavigationLink(value: lib) {
                                    LibraryGlassTile(library: lib)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 110)
            }
            .refreshable {
                await app.syncLibraries(force: true)
            }
        }
        .navigationTitle("媒体库")
        .navigationBarTitleDisplayMode(.large)
    }
}
