import SwiftUI
import UIKit

/// 主机连接与发现页：干净利落的苹果原生质感，无花哨光斑与彩色边框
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
                VStack(spacing: 24) {
                    VStack(spacing: 12) {
                        LanPlayerLogoMark(size: 56)
                            .padding(.top, 36)

                        VStack(spacing: 4) {
                            Text("LanPlayer")
                                .font(.system(size: 28, weight: .bold))
                                .foregroundStyle(LPTheme.textPrimary)
                            Text("连接到你的 LanPlayer 主机")
                                .font(.system(size: 14))
                                .foregroundStyle(LPTheme.textSecondary)
                        }
                    }

                    // 连接表单卡片
                    VStack(alignment: .leading, spacing: 14) {
                        LiquidGlassField(icon: "network") {
                            TextField("192.168.1.100:8098 或 https://...", text: $addressInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .submitLabel(.go)
                                .onSubmit { connectManual() }
                        }

                        if let err = app.connectionError {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(err)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(LPTheme.danger)
                                    .fixedSize(horizontal: false, vertical: true)
                                if err.contains("本地网络") {
                                    Button("前往系统设置") {
                                        if let settingsURL = URL(string: UIApplication.openSettingsURLString) {
                                            UIApplication.shared.open(settingsURL)
                                        }
                                    }
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(LPTheme.accent)
                                }
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(LPTheme.danger.opacity(0.12)))
                        }

                        Button {
                            Haptics.medium()
                            connectManual()
                        } label: {
                            Text("连接")
                                .frame(maxWidth: .infinity)
                                .frame(height: 48)
                        }
                        .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 13))
                        .disabled(addressInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .opacity(addressInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)

                        HStack(spacing: 10) {
                            Button {
                                Haptics.light()
                                showQRScanner = true
                            } label: {
                                Label("扫码", systemImage: "qrcode.viewfinder")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(LPTheme.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 42)
                            }
                            .buttonStyle(LiquidGlassButtonStyle(variant: .regular, cornerRadius: 12))

                            Button {
                                Haptics.light()
                                scanLAN()
                            } label: {
                                HStack(spacing: 6) {
                                    if isScanningLAN {
                                        ProgressView().tint(LPTheme.textPrimary).scaleEffect(0.8)
                                    } else {
                                        Image(systemName: "wifi")
                                    }
                                    Text(isScanningLAN ? "扫描中…" : "扫描局域网")
                                }
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(LPTheme.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 42)
                            }
                            .buttonStyle(LiquidGlassButtonStyle(variant: .regular, cornerRadius: 12))
                            .disabled(isScanningLAN)
                        }

                        DisclosureGroup("高级选项", isExpanded: $showAdvancedOptions) {
                            VStack(spacing: 10) {
                                Toggle("允许自签名 HTTPS 证书", isOn: $app.allowSelfSignedTLS)
                                    .font(.system(size: 14))
                                    .foregroundStyle(LPTheme.textPrimary)
                                    .tint(LPTheme.accent)

                                Divider().overlay(LPTheme.hairline)

                                Toggle("绕过系统 HTTP 代理", isOn: $app.bypassSystemProxy)
                                    .font(.system(size: 14))
                                    .foregroundStyle(LPTheme.textPrimary)
                                    .tint(LPTheme.accent)
                            }
                            .padding(.top, 10)
                        }
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(LPTheme.textSecondary)
                        .tint(LPTheme.textSecondary)
                    }
                    .padding(18)
                    .liquidGlassCard(.regular, cornerRadius: 20)

                    // 局域网发现结果
                    if !discoveredHosts.isEmpty || hasScannedOnce {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("局域网发现")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(LPTheme.textSecondary)
                                Spacer()
                                HStack(spacing: 5) {
                                    Text("端口")
                                        .font(.system(size: 12))
                                        .foregroundStyle(LPTheme.textSecondary)
                                    TextField("8098", text: $scanPortText)
                                        .keyboardType(.numberPad)
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .foregroundStyle(LPTheme.textPrimary)
                                        .frame(width: 48)
                                        .multilineTextAlignment(.center)
                                        .padding(.vertical, 3)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.08)))
                                }
                            }
                            .padding(.horizontal, 14)

                            VStack(spacing: 0) {
                                if discoveredHosts.isEmpty {
                                    Text("未在当前 Wi-Fi 网段（端口 \(scanPortText)）发现主机。")
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(LPTheme.textSecondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(16)
                                } else {
                                    ForEach(Array(discoveredHosts.enumerated()), id: \.element.id) { idx, host in
                                        if idx > 0 { Divider().overlay(LPTheme.hairline).padding(.leading, 16) }
                                        Button {
                                            Haptics.medium()
                                            addressInput = host.baseURL
                                            Task { await app.connect(to: host.baseURL, displayName: host.ip) }
                                        } label: {
                                            HStack(spacing: 12) {
                                                Image(systemName: "desktopcomputer")
                                                    .font(.system(size: 18))
                                                    .foregroundStyle(LPTheme.accent)
                                                    .frame(width: 24)
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(host.baseURL)
                                                        .font(.system(size: 14.5, weight: .medium, design: .monospaced))
                                                        .foregroundStyle(LPTheme.textPrimary)
                                                    Text("v\(host.version.isEmpty ? "1.x" : host.version) · \(host.loginRequired ? "需要登录" : "允许访客")")
                                                        .font(.system(size: 12))
                                                        .foregroundStyle(LPTheme.textSecondary)
                                                }
                                                Spacer()
                                                Image(systemName: "chevron.right")
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(LPTheme.textTertiary)
                                            }
                                            .padding(.horizontal, 16)
                                            .padding(.vertical, 12)
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .liquidGlassCard(.regular, cornerRadius: 16)
                        }
                    }

                    // 最近连接
                    if !app.serverStore.servers.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("最近连接")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(LPTheme.textSecondary)
                                .padding(.horizontal, 14)

                            VStack(spacing: 0) {
                                ForEach(Array(app.serverStore.servers.enumerated()), id: \.element.id) { idx, server in
                                    if idx > 0 { Divider().overlay(LPTheme.hairline).padding(.leading, 16) }
                                    HStack(spacing: 12) {
                                        Button {
                                            Haptics.light()
                                            addressInput = server.baseURL
                                            Task { await app.connect(to: server.baseURL, displayName: server.name) }
                                        } label: {
                                            HStack(spacing: 12) {
                                                Image(systemName: server.baseURL.hasPrefix("https") ? "globe" : "desktopcomputer")
                                                    .font(.system(size: 17))
                                                    .foregroundStyle(LPTheme.textSecondary)
                                                    .frame(width: 24)

                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(server.name)
                                                        .font(.system(size: 15, weight: .medium))
                                                        .foregroundStyle(LPTheme.textPrimary)
                                                        .lineLimit(1)
                                                    Text(server.baseURL)
                                                        .font(.system(size: 12, design: .monospaced))
                                                        .foregroundStyle(LPTheme.textSecondary)
                                                        .lineLimit(1)
                                                }
                                                Spacer()
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            Haptics.light()
                                            app.serverStore.remove(server)
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 14))
                                                .foregroundStyle(LPTheme.textTertiary)
                                                .padding(6)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                }
                            }
                            .liquidGlassCard(.regular, cornerRadius: 16)
                        }
                    }
                }
                .padding(.horizontal, 18)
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
