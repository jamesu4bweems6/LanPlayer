# LanPlayer iOS 原生客户端（Liquid Glass）

专为 **LanPlayer** 打造的原生 iOS（iPhone / iPad）视频播放器客户端，使用纯原生 Swift / SwiftUI / AVFoundation / AVKit 编写，无需任何第三方依赖库，采用 Apple **液态玻璃（Liquid Glass）**视觉语言设计。

## 视觉与系统适配

- **iOS 26 原生 Liquid Glass**：使用 Xcode 26+（Swift 6.2+）编译并在 iOS 26 设备运行时，自动启用原生 `GlassEffectContainer`、`.glassEffect(.regular / .clear, in:)`、`.interactive()` 以及原生 Liquid Glass `TabView`（含搜索独立角色与滚动收起）。
- **iOS 17–18 液态玻璃材质兼容**：在较低系统或 Xcode 16 下自动启用多层物理折射玻璃渲染（`.ultraThinMaterial` + 对角镜面高光 + Rim 折射描边 + 动态翡翠极光环境背景 + 悬浮胶囊底栏），保持高度统一的液态玻璃质感。

## 核心功能

1. **快捷主机连接**
   - 原生相机扫描 LanPlayer 网页端「设置 → 局域网访问 / 外部网址访问」二维码
   - 局域网 Wi-Fi 网段自动发现主机（默认端口 8098，支持自定义端口）
   - 多主机历史记录管理，会话 Token (`lanplayer_session`) 按主机隔离并安全保存在 iOS **Keychain** 中（最长保持 90 天）
2. **完整后端接口对齐**
   - 自动携带 `X-LanPlayer: 1` 请求头与 `iPhone/iPad` 设备标识，管理后台可实时监控播放状态与码率
   - 支持首次管理员注册、用户登录/注册、访客免登录浏览
   - 受 PIN 保护媒体库支持 4–8 位数字解锁（12 小时有效）及主动重新锁定
   - 首页（继续观看 / 我的收藏 / 各库最近添加）、媒体库（全部/文件夹层级导航/筛选/排序）、实时防抖搜索、收藏与观看记录管理
3. **原生高性能播放器**
   - **智能选流与无缝回退**：MP4/M4V/MOV 中的 HEVC（H.265）默认走原画硬件解码；`hev1` 优先使用主机零转码 `hvc1.mp4` 兼容流；MKV/AVI/多音轨/降码率自动走主机 H.264 转封装或实时 HLS 转码（1080P/720P/480P/360P）
   - **手势与交互**：单击唤起控制栏、左/中/右双击快退 10s / 播放暂停 / 快进 10s、长按临时 ≥2× 倍速快进、横滑快进并弹出主机提取的实时视频帧预览图、左侧上下滑调亮度、右侧上下滑调系统音量、双指捏合 50%–200% 自由缩放
   - **系统深度集成**：原生画中画（PiP）、AirPlay 隔空播放、锁屏与耳机线控（`MPNowPlayingInfoCenter` / `MPRemoteCommandCenter`）、根据视频宽高比自动旋转并支持方向锁
   - **原生 WebVTT 字幕渲染**：支持内嵌文字轨与外挂 SRT/ASS/SSA/VTT，支持三档字号切换与 ±120s 实时零延迟时间偏移微调
   - **连播与进度同步**：每 5 秒同步进度、播放结束 5 秒倒计时自动连播、顺序/随机切换

## 在 macOS 上打开与运行

1. 将仓库同步到 macOS，双击打开 `ios/LanPlayer.xcodeproj`（推荐 Xcode 16 或 Xcode 26+）。
2. 在 Target `LanPlayer` → **Signing & Capabilities** 中选择你的 Apple Development Team，如有需要修改 Bundle Identifier（默认 `com.lanplayer.ios`）。
3. 连接 iPhone/iPad（与运行 LanPlayer 的电脑处于同一局域网）或选择模拟器，点击 **Run (⌘R)** 即可编译运行。
4. 若你习惯使用 XcodeGen，也可在 `ios/` 目录执行 `xcodegen generate` 从 `project.yml` 重新生成工程。
