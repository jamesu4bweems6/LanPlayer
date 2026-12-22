import SwiftUI
import UIKit

/// 首次连接与多主机管理页（支持手动输入、扫二维码与局域网自动发现）
struct ServerConnectView: View {
    @EnvironmentObject private var app: AppState

    @State private var addressInput: String = ""
    @State private var scanPortText: String = "8098"
    @State private var isScanningLAN: Bool = false
    @State private var discoveredHosts: [DiscoveredHost] = []
    @State private var hasScannedOnce: Bool = false
    @State private var showQRScanner: Bool = false
    @State private var showAdvancedOptions: Bool = false

    private let lanScanner = LANScanner()

    var body: some View {
        ZStack {
            LiquidAmbientBackground()

            ScrollView {
                VStack(spacing: 22) {
                    // 品牌头图
                    VStack(spacing: 14) {
                        LanPlayerLogoMark(size: 64)
                            .padding(.top, 26)

                        VStack(spacing: 6) {
                            Text("LanPlayer")
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .foregroundStyle(LPTheme.textPrimary)
                            Text("连接家庭局域网或远程视频主机")
                                .font(.system(size: 14))
                                .foregroundStyle(LPTheme.textSecondary)
                        }
                    }

                    // 主连接液态玻璃面板
                    VStack(alignment: .leading, spacing: 14) {
                        Text("主机地址")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(LPTheme.textSecondary)

                        LiquidGlassField(icon: "server.rack") {
                            TextField("例如 192.168.1.100:8098 或 https://...", text: $addressInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .submitLabel(.go)
                                .onSubmit { connectManual() }
                        }

                        if let err = app.connectionError {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "exclamationmark.circle.fill")
                                        .foregroundStyle(LPTheme.danger)
                                    Text(err)
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(LPTheme.danger)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if err.contains("本地网络") {
                                    Button {
                                        if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                                            UIApplication.shared.open(settingsURL)
                                        }
                                    } label: {
                                        Label("前往系统设置开启「本地网络」", systemImage: "gear")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(LPTheme.accentBright)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                    }
                                    .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.accent)))
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .liquidGlassCard(.tinted(LPTheme.danger.opacity(0.35)), cornerRadius: 14, shadowRadius: 0)
                        }

                        Button {
                            Haptics.medium()
                            connectManual()
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "bolt.horizontal.fill")
                                Text("连接主机")
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                        }
                        .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 16))
                        .disabled(addressInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .opacity(addressInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.55 : 1)

                        HStack(spacing: 10) {
                            Button {
                                Haptics.light()
                                showQRScanner = true
                            } label: {
                                Label("扫码连接", systemImage: "qrcode.viewfinder")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(LPTheme.cyan)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                            }
                            .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.cyan), cornerRadius: 14))

                            Button {
                                Haptics.light()
                                scanLAN()
                            } label: {
                                HStack(spacing: 6) {
                                    if isScanningLAN {
                                        ProgressView().tint(LPTheme.accentBright).scaleEffect(0.8)
                                    } else {
                                        Image(systemName: "dot.radiowaves.left.and.right")
                                    }
                                    Text(isScanningLAN ? "扫描中…" : "发现局域网")
                                }
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(LPTheme.accentBright)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                            }
                            .buttonStyle(LiquidGlassButtonStyle(variant: .tinted(LPTheme.accent), cornerRadius: 14))
                            .disabled(isScanningLAN)
                        }

                        // 可展开的高级连接选项（自签证书 / 绕过代理）
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                showAdvancedOptions.toggle()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 12))
                                Text("高级连接选项")
                                    .font(.system(size: 12.5, weight: .medium))
                                Spacer()
                                Image(systemName: showAdvancedOptions ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 11, weight: .semibold))
                            }
                            .foregroundStyle(LPTheme.textSecondary)
                            .padding(.top, 4)
                        }

                        if showAdvancedOptions {
                            VStack(spacing: 10) {
                                Toggle(isOn: $app.allowSelfSignedTLS) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("允许自签名 HTTPS 证书")
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(LPTheme.textPrimary)
                                        Text("适用于自建内网 HTTPS 反向代理或 NAS 自签证书")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(LPTheme.textSecondary)
                                    }
                                }
                                .tint(LPTheme.accent)

                                Divider().overlay(Color.white.opacity(0.08))

                                Toggle(isOn: $app.bypassSystemProxy) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("强制绕过系统 HTTP 代理")
                                            .font(.system(size: 13.5, weight: .medium))
                                            .foregroundStyle(LPTheme.textPrimary)
                                        Text("手机开启 Clash/小火箭等代理导致内网连不上时开启")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(LPTheme.textSecondary)
                                    }
                                }
                                .tint(LPTheme.accent)
                            }
                            .padding(12)
                            .liquidGlassCard(.clear, cornerRadius: 14, shadowRadius: 0)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .padding(20)
                    .liquidGlassCard(.regular, cornerRadius: LPTheme.panelCornerRadius, shadowRadius: 22)

                    // 局域网发现结果
                    if !discoveredHosts.isEmpty || hasScannedOnce {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Label("局域网发现", systemImage: "wifi")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(LPTheme.textPrimary)
                                Spacer()
                                HStack(spacing: 6) {
                                    Text("端口")
                                        .font(.system(size: 12))
                                        .foregroundStyle(LPTheme.textSecondary)
                                    TextField("8098", text: $scanPortText)
                                        .keyboardType(.numberPad)
                                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(LPTheme.textPrimary)
                                        .frame(width: 52)
                                        .multilineTextAlignment(.center)
                                        .padding(.vertical, 4)
                                        .liquidGlassCapsule(.clear, shadowRadius: 0)
                                }
                            }

                            if discoveredHosts.isEmpty {
                                Text("未在当前 Wi-Fi 网段（端口 \(scanPortText)）检测到运行中的 LanPlayer 主机，请确认电脑与手机在同一局域网或直接扫码连接。")
                                    .font(.system(size: 13))
                                    .foregroundStyle(LPTheme.textSecondary)
                                    .padding(.vertical, 4)
                            } else {
                                ForEach(discoveredHosts) { host in
                                    Button {
                                        Haptics.medium()
                                        addressInput = host.baseURL
                                        Task { await app.connect(to: host.baseURL, displayName: "局域网主机 \(host.ip)") }
                                    } label: {
                                        HStack(spacing: 12) {
                                            TintedIconCircle(systemName: "desktopcomputer", color: LPTheme.accentBright, size: 38, iconSize: 17)

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(host.baseURL)
                                                    .font(.system(size: 14, weight: .semibold, design: .monospaced))
                                                    .foregroundStyle(LPTheme.textPrimary)
                                                Text("LanPlayer v\(host.version.isEmpty ? "1.x" : host.version) · \(host.loginRequired ? "需要登录" : "支持访客")")
                                                    .font(.system(size: 12))
                                                    .foregroundStyle(LPTheme.textSecondary)
                                            }
                                            Spacer()
                                            Image(systemName: "arrow.right.circle.fill")
                                                .font(.system(size: 20))
                                                .foregroundStyle(LPTheme.accentBright)
                                        }
                                        .padding(12)
                                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.28)))
                                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(LPTheme.accent.opacity(0.32), lineWidth: 0.9))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(18)
                        .liquidGlassCard(.regular, cornerRadius: 22, shadowRadius: 16)
                    }

                    // 历史连接主机
                    if !app.serverStore.servers.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("最近连接")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(LPTheme.textPrimary)

                            ForEach(app.serverStore.servers) { server in
                                HStack(spacing: 12) {
                                    Button {
                                        Haptics.light()
                                        addressInput = server.baseURL
                                        Task { await app.connect(to: server.baseURL, displayName: server.name) }
                                    } label: {
                                        HStack(spacing: 12) {
                                            TintedIconCircle(
                                                systemName: server.baseURL.hasPrefix("https") ? "globe" : "house.fill",
                                                color: server.baseURL.hasPrefix("https") ? LPTheme.indigo : LPTheme.accentBright,
                                                size: 38,
                                                iconSize: 16
                                            )

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(server.name)
                                                    .font(.system(size: 15, weight: .semibold))
                                                    .foregroundStyle(LPTheme.textPrimary)
                                                    .lineLimit(1)
                                                Text(server.baseURL)
                                                    .font(.system(size: 12, design: .monospaced))
                                                    .foregroundStyle(LPTheme.textSecondary)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                        }
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        Haptics.light()
                                        app.serverStore.remove(server)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 14))
                                            .foregroundStyle(LPTheme.danger.opacity(0.85))
                                            .padding(8)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.black.opacity(0.28)))
                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color.white.opacity(0.16), lineWidth: 0.9))
                            }
                        }
                        .padding(18)
                        .liquidGlassCard(.regular, cornerRadius: 22, shadowRadius: 16)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            if addressInput.isEmpty, let first = app.serverStore.servers.first {
                addressInput = first.baseURL
            }
        }
        .sheet(isPresented: $showQRScanner) {
            QRScannerSheet { code in
                addressInput = code
                Task { await app.connect(to: code) }
            }
        }
    }

    private func connectManual() {
        let trimmed = addressInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        Task { await app.connect(to: trimmed) }
    }

    private func scanLAN() {
        let port = Int(scanPortText.trimmingCharacters(in: .whitespaces)) ?? 8098
        let validPort = (1...65535).contains(port) ? port : 8098
        isScanningLAN = true
        Task {
            let found = await lanScanner.scan(port: validPort)
            discoveredHosts = found
            hasScannedOnce = true
            isScanningLAN = false
            if !found.isEmpty {
                Haptics.success()
            }
        }
    }
}
