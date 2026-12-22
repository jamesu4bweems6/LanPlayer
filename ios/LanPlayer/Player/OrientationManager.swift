import UIKit

/// 原生屏幕方向管理器，用于播放器自动横竖屏适配与手动方向锁定
@MainActor
final class LanPlayerAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        OrientationManager.shared.orientationMask
    }
}

@MainActor
final class OrientationManager: ObservableObject {
    static let shared = OrientationManager()

    @Published private(set) var isLocked: Bool = false
    @Published private(set) var orientationMask: UIInterfaceOrientationMask = .portrait

    private init() {}

    /// 退出播放器，恢复应用默认的竖屏体验（iPad 保持全方向）
    func restoreAppDefault() {
        isLocked = false
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let mask: UIInterfaceOrientationMask = isPad ? .all : .portrait
        apply(mask: mask, preferred: isPad ? nil : .portrait)
    }

    /// 进入播放器时，根据视频宽高比自动选择最舒适的初始方向
    func configureForVideo(isPortrait: Bool) {
        isLocked = false
        let preferred: UIInterfaceOrientationMask = isPortrait ? .portrait : .landscapeRight
        // 允许自由旋转，但先平滑切到视频对应方向
        apply(mask: .allButUpsideDown, preferred: preferred)
    }

    /// 切换锁定/解锁当前屏幕方向
    func toggleLock() -> Bool {
        if isLocked {
            isLocked = false
            apply(mask: .allButUpsideDown, preferred: nil)
            return false
        } else {
            let current = currentInterfaceOrientation()
            let mask: UIInterfaceOrientationMask
            switch current {
            case .landscapeLeft:
                mask = .landscapeLeft
            case .landscapeRight:
                mask = .landscapeRight
            case .portraitUpsideDown:
                mask = .portrait
            default:
                mask = .portrait
            }
            isLocked = true
            apply(mask: mask, preferred: mask)
            return true
        }
    }

    /// 一键在横屏与竖屏间切换
    func toggleLandscapePortrait() {
        let current = currentInterfaceOrientation()
        let nextMask: UIInterfaceOrientationMask = current.isLandscape ? .portrait : .landscapeRight
        isLocked = false
        apply(mask: .allButUpsideDown, preferred: nextMask)
    }

    func currentInterfaceOrientation() -> UIInterfaceOrientation {
        guard let scene = activeWindowScene() else { return .portrait }
        return scene.interfaceOrientation
    }

    private func activeWindowScene() -> UIWindowScene? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    }

    private func apply(mask: UIInterfaceOrientationMask, preferred: UIInterfaceOrientationMask?) {
        orientationMask = mask
        guard let scene = activeWindowScene() else { return }
        for window in scene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
        let target = preferred ?? mask
        let preferences = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: target)
        scene.requestGeometryUpdate(preferences) { _ in }
    }
}
