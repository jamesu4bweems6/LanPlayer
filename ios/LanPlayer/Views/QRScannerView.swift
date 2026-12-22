import SwiftUI
import AVFoundation

/// 原生相机二维码扫描器，用于扫描 LanPlayer 网页端显示的局域网/外部访问二维码
struct QRScannerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onScanned: (String) -> Void

    @State private var torchOn = false
    @State private var permissionDenied = false
    @State private var errorHint: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if permissionDenied {
                VStack(spacing: 16) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 40))
                        .foregroundStyle(LPTheme.accentBright)
                    Text("需要相机权限以扫描二维码")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(LPTheme.textPrimary)
                    Text("请在 iOS「设置 → 隐私与安全性 → 相机」中允许 LanPlayer 使用相机，或返回手动输入主机地址。")
                        .font(.system(size: 13))
                        .foregroundStyle(LPTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Button {
                        dismiss()
                    } label: {
                        Text("返回")
                            .padding(.horizontal, 28)
                            .frame(height: 44)
                    }
                    .buttonStyle(LiquidAccentButtonStyle(cornerRadius: 22))
                }
                .padding(24)
                .liquidGlassCard(.regular, cornerRadius: 26)
                .padding(24)
            } else {
                QRPreviewRepresentable(
                    torchOn: $torchOn,
                    onCodeDetected: { code in
                        Haptics.success()
                        dismiss()
                        onScanned(code)
                    },
                    onFailure: { message in
                        errorHint = message
                    }
                )
                .ignoresSafeArea()

                // 液态玻璃扫描取景框
                VStack {
                    HStack {
                        GlassIconButton(systemName: "xmark", size: 42, iconSize: 16, variant: .regular) {
                            dismiss()
                        }
                        Spacer()
                        GlassIconButton(
                            systemName: torchOn ? "flashlight.on.fill" : "flashlight.off.fill",
                            size: 42,
                            iconSize: 16,
                            variant: .regular,
                            isActive: torchOn
                        ) {
                            torchOn.toggle()
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 16)

                    Spacer()

                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(LPTheme.brandGradient, lineWidth: 2.5)
                        .frame(width: 248, height: 248)
                        .shadow(color: LPTheme.accent.opacity(0.45), radius: 18)

                    Spacer()

                    VStack(spacing: 6) {
                        Text(errorHint ?? "对准 LanPlayer 主机「设置」中的访问二维码")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(LPTheme.textPrimary)
                            .multilineTextAlignment(.center)
                        Text("支持局域网地址与已配置的外部 HTTPS 网址")
                            .font(.system(size: 12))
                            .foregroundStyle(LPTheme.textSecondary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 14)
                    .liquidGlassCard(.regular, cornerRadius: 20, shadowRadius: 16)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 34)
                }
            }
        }
        .task {
            let status = AVCaptureDevice.authorizationStatus(for: .video)
            if status == .denied || status == .restricted {
                permissionDenied = true
            } else if status == .notDetermined {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                permissionDenied = !granted
            }
        }
    }
}

private struct QRPreviewRepresentable: UIViewRepresentable {
    @Binding var torchOn: Bool
    let onCodeDetected: (String) -> Void
    let onFailure: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onCodeDetected: onCodeDetected)
    }

    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        let session = AVCaptureSession()

        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            DispatchQueue.main.async {
                onFailure("当前设备相机不可用（模拟器请手动输入地址）")
            }
            return view
        }
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            output.setMetadataObjectsDelegate(context.coordinator, queue: .main)
            output.metadataObjectTypes = [.qr]
        }

        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        context.coordinator.session = session
        context.coordinator.device = device

        DispatchQueue.global(qos: .userInitiated).async {
            session.startRunning()
        }
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {
        context.coordinator.setTorch(torchOn)
    }

    static func dismantleUIView(_ uiView: CameraPreviewUIView, coordinator: Coordinator) {
        coordinator.stop()
    }

    final class CameraPreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        var session: AVCaptureSession?
        var device: AVCaptureDevice?
        private let onCodeDetected: (String) -> Void
        private var didEmit = false

        init(onCodeDetected: @escaping (String) -> Void) {
            self.onCodeDetected = onCodeDetected
        }

        func setTorch(_ on: Bool) {
            guard let device, device.hasTorch else { return }
            try? device.lockForConfiguration()
            device.torchMode = on ? .on : .off
            device.unlockForConfiguration()
        }

        func stop() {
            setTorch(false)
            let s = session
            session = nil
            DispatchQueue.global(qos: .userInitiated).async {
                s?.stopRunning()
            }
        }

        func metadataOutput(
            _ output: AVCaptureMetadataOutput,
            didOutput metadataObjects: [AVMetadataObject],
            from connection: AVCaptureConnection
        ) {
            guard !didEmit,
                  let obj = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
                  let raw = obj.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else {
                return
            }
            didEmit = true
            stop()
            onCodeDetected(raw)
        }
    }
}
