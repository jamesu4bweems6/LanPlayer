import SwiftUI
import AVFoundation
import AVKit

/// 承载 AVPlayerLayer、画面比例/缩放变换与原生画中画（PiP）的底层 UIKit 容器
final class PlayerSurfaceUIView: UIView {
    let playerLayer = AVPlayerLayer()
    private var pipController: AVPictureInPictureController?
    private weak var pipDelegateProxy: PiPDelegateProxy?

    var aspectMode: AspectMode = .fit {
        didSet { if oldValue != aspectMode { setNeedsLayout() } }
    }
    var zoomScale: CGFloat = 1.0 {
        didSet { if abs(oldValue - zoomScale) > 0.001 { setNeedsLayout() } }
    }
    var naturalVideoSize: CGSize = .zero {
        didSet { if oldValue != naturalVideoSize { setNeedsLayout() } }
    }

    var onPiPStateChanged: ((Bool) -> Void)?
    var onPiPSupportChanged: ((Bool) -> Void)?
    var onPiPRestoreUI: ((@escaping (Bool) -> Void) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        playerLayer.backgroundColor = UIColor.black.cgColor
        playerLayer.videoGravity = .resizeAspect
        layer.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func attach(player: AVPlayer) {
        if playerLayer.player !== player {
            playerLayer.player = player
            setupPiP()
        }
    }

    func togglePictureInPicture() {
        guard let pip = pipController else { return }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        } else if pip.isPictureInPicturePossible {
            pip.startPictureInPicture()
        }
    }

    func stopPictureInPicture() {
        if pipController?.isPictureInPictureActive == true {
            pipController?.stopPictureInPicture()
        }
    }

    private func setupPiP() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            onPiPSupportChanged?(false)
            return
        }
        let controller = AVPictureInPictureController(playerLayer: playerLayer)
        controller?.canStartPictureInPictureAutomaticallyFromInline = true
        let proxy = PiPDelegateProxy(owner: self)
        controller?.delegate = proxy
        self.pipController = controller
        self.pipDelegateProxy = proxy
        onPiPSupportChanged?(controller != nil)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layoutPlayerLayer()
    }

    private func layoutPlayerLayer() {
        let stage = bounds
        guard stage.width > 0 && stage.height > 0 else { return }

        let vw = naturalVideoSize.width > 0 ? naturalVideoSize.width : stage.width
        let vh = naturalVideoSize.height > 0 ? naturalVideoSize.height : stage.height
        let videoRatio = vw / vh
        let stageRatio = stage.width / stage.height

        var targetWidth: CGFloat
        var targetHeight: CGFloat

        switch aspectMode {
        case .fit:
            playerLayer.videoGravity = .resizeAspect
            if videoRatio > stageRatio {
                targetWidth = stage.width
                targetHeight = stage.width / videoRatio
            } else {
                targetHeight = stage.height
                targetWidth = stage.height * videoRatio
            }
        case .cover:
            playerLayer.videoGravity = .resizeAspectFill
            targetWidth = stage.width
            targetHeight = stage.height
        case .stretch:
            playerLayer.videoGravity = .resize
            targetWidth = stage.width
            targetHeight = stage.height
        case .ratio16x9, .ratio4x3, .ratio21x9:
            playerLayer.videoGravity = .resize
            let forcedRatio = aspectMode.targetRatio ?? videoRatio
            if forcedRatio > stageRatio {
                targetWidth = stage.width
                targetHeight = stage.width / forcedRatio
            } else {
                targetHeight = stage.height
                targetWidth = stage.height * forcedRatio
            }
        }

        let clampedZoom = min(max(zoomScale, 0.5), 2.0)
        targetWidth *= clampedZoom
        targetHeight *= clampedZoom

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = CGRect(
            x: (stage.width - targetWidth) * 0.5,
            y: (stage.height - targetHeight) * 0.5,
            width: targetWidth,
            height: targetHeight
        )
        CATransaction.commit()
    }
}

private final class PiPDelegateProxy: NSObject, AVPictureInPictureControllerDelegate {
    weak var owner: PlayerSurfaceUIView?

    init(owner: PlayerSurfaceUIView) {
        self.owner = owner
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        DispatchQueue.main.async { [weak self] in
            self?.owner?.onPiPStateChanged?(true)
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        DispatchQueue.main.async { [weak self] in
            self?.owner?.onPiPStateChanged?(false)
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        DispatchQueue.main.async { [weak self] in
            if let handler = self?.owner?.onPiPRestoreUI {
                handler(completionHandler)
            } else {
                completionHandler(true)
            }
        }
    }
}

/// SwiftUI 视频播放画布桥接视图
struct VideoSurfaceRepresentable: UIViewRepresentable {
    let player: AVPlayer
    let aspectMode: AspectMode
    let zoomScale: CGFloat
    let naturalVideoSize: CGSize
    let bindSurface: (PlayerSurfaceUIView) -> Void

    func makeUIView(context: Context) -> PlayerSurfaceUIView {
        let view = PlayerSurfaceUIView()
        view.attach(player: player)
        view.aspectMode = aspectMode
        view.zoomScale = zoomScale
        view.naturalVideoSize = naturalVideoSize
        bindSurface(view)
        return view
    }

    func updateUIView(_ uiView: PlayerSurfaceUIView, context: Context) {
        uiView.attach(player: player)
        uiView.aspectMode = aspectMode
        uiView.zoomScale = zoomScale
        uiView.naturalVideoSize = naturalVideoSize
    }
}

/// 系统原生 AirPlay 隔空播放按钮（嵌入液态玻璃胶囊中）
struct AirPlayRoutePicker: UIViewRepresentable {
    var tintColor: UIColor = .white
    var activeTintColor: UIColor = UIColor(red: 0.412, green: 0.808, blue: 0.376, alpha: 1)

    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.backgroundColor = .clear
        picker.tintColor = tintColor
        picker.activeTintColor = activeTintColor
        picker.prioritizesVideoDevices = true
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = tintColor
        uiView.activeTintColor = activeTintColor
    }
}
