import SwiftUI
import UIKit

/// 原生多手势无冲突播放器交互层：单击、三区双击、长按倍速、横滑快进、左亮度/右音量、双指捏合缩放
struct PlayerGestureRepresentable: UIViewRepresentable {
    let viewModel: PlayerViewModel

    func makeCoordinator() -> Coordinator {
        Coordinator(viewModel: viewModel)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true

        let singleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleSingleTap(_:)))
        singleTap.numberOfTapsRequired = 1

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        singleTap.require(toFail: doubleTap)

        let longPress = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        longPress.minimumPressDuration = 0.42

        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator

        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinch.delegate = context.coordinator

        view.addGestureRecognizer(singleTap)
        view.addGestureRecognizer(doubleTap)
        view.addGestureRecognizer(longPress)
        view.addGestureRecognizer(pan)
        view.addGestureRecognizer(pinch)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.viewModel = viewModel
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var viewModel: PlayerViewModel

        private enum PanAxis {
            case undecided
            case horizontalSeek
            case verticalBrightness
            case verticalVolume
        }

        private var panAxis: PanAxis = .undecided
        private var startSeekTime: Double = 0
        private var startBrightness: Float = 0.5
        private var startVolume: Float = 0.5
        private var startZoom: CGFloat = 1.0

        init(viewModel: PlayerViewModel) {
            self.viewModel = viewModel
        }

        @objc func handleSingleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended else { return }
            viewModel.handleSingleTap()
        }

        @objc func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
            guard gesture.state == .ended, viewModel.isLoaded, viewModel.activeMenu == nil else { return }
            guard let view = gesture.view, view.bounds.width > 0 else { return }
            let x = gesture.location(in: view).x
            let ratio = x / view.bounds.width
            if ratio < 0.34 {
                viewModel.skip(by: -10)
            } else if ratio > 0.66 {
                viewModel.skip(by: 10)
            } else {
                viewModel.togglePlayPause()
                viewModel.showFlash(viewModel.isPlaying ? "继续播放" : "已暂停")
            }
            Haptics.light()
        }

        @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
            guard viewModel.isLoaded, viewModel.activeMenu == nil else { return }
            switch gesture.state {
            case .began:
                viewModel.beginTempBoost()
            case .ended, .cancelled, .failed:
                viewModel.endTempBoost()
            default:
                break
            }
        }

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard viewModel.isLoaded, viewModel.activeMenu == nil, let view = gesture.view else { return }
            let translation = gesture.translation(in: view)
            let location = gesture.location(in: view)

            switch gesture.state {
            case .began:
                panAxis = .undecided
                startSeekTime = viewModel.currentTime
                startBrightness = viewModel.currentBrightness()
                startVolume = viewModel.currentVolume()

            case .changed:
                if panAxis == .undecided {
                    if abs(translation.x) < 10 && abs(translation.y) < 10 { return }
                    if abs(translation.x) >= abs(translation.y) {
                        panAxis = .horizontalSeek
                    } else {
                        panAxis = location.x < view.bounds.width * 0.5 ? .verticalBrightness : .verticalVolume
                    }
                }

                switch panAxis {
                case .horizontalSeek:
                    let width = max(view.bounds.width, 300)
                    let span = min(max(viewModel.duration, 60), 180)
                    let delta = Double(translation.x / width) * span
                    viewModel.updateScrubbing(to: startSeekTime + delta)
                case .verticalBrightness:
                    let height = max(view.bounds.height * 0.6, 180)
                    let delta = Float(-translation.y / height)
                    viewModel.setBrightness(startBrightness + delta)
                case .verticalVolume:
                    let height = max(view.bounds.height * 0.6, 180)
                    let delta = Float(-translation.y / height)
                    viewModel.setVolume(startVolume + delta)
                case .undecided:
                    break
                }

            case .ended, .cancelled, .failed:
                if panAxis == .horizontalSeek, let target = viewModel.scrubbingTime {
                    viewModel.seek(to: target)
                }
                viewModel.clearHUDIndicator()
                panAxis = .undecided

            default:
                break
            }
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard viewModel.isLoaded, viewModel.activeMenu == nil else { return }
            switch gesture.state {
            case .began:
                startZoom = viewModel.zoomScale
            case .changed:
                viewModel.setZoom(startZoom * gesture.scale, announce: false)
            case .ended, .cancelled:
                viewModel.setZoom(viewModel.zoomScale, announce: true)
            default:
                break
            }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            false
        }
    }
}
