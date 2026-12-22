import Foundation

enum StreamMode: Equatable, Sendable {
    case hvc1
    case direct
    case copy
    case transcode(String)

    var isDirect: Bool {
        self == .direct || self == .hvc1
    }

    func displayBadge(isHEVC: Bool) -> String {
        var label: String
        switch self {
        case .direct, .hvc1:
            label = "原画"
        case .copy:
            label = "原画 · 转封装"
        case .transcode(let preset):
            label = "\(preset)P"
        }
        if isHEVC {
            label = (isDirect ? "HEVC · " : "主机解码 · ") + label
        }
        if self == .hvc1 {
            label += " · hvc1"
        }
        return label
    }
}

/// 针对 iOS AVPlayer 原生硬件解码能力定制的 LanPlayer 智能选流器（完整对齐 web/src/useStream.js）
enum StreamResolver {
    private static let appleContainers: Set<String> = ["mp4", "m4v", "mov"]
    private static let appleAudioCodecs: Set<String> = ["aac", "mp3", "alac", "ac3", "eac3", "flac", "pcm_s16le", "pcm_s24le"]

    static func canTranscode(info: MediaInfo, capabilities: PlaybackCapabilities) -> Bool {
        guard info.duration > 0 else { return false }
        if capabilities.probing { return true }
        guard !capabilities.encoder.isEmpty else { return false }
        if info.video == "hevc" && capabilities.hevcDecoder.isEmpty { return false }
        return true
    }

    static func isHEVCMP4(item: VideoItem, info: MediaInfo) -> Bool {
        info.video == "hevc" && appleContainers.contains(item.fileExtension)
    }

    static func defaultQuality(for item: VideoItem, info: MediaInfo) -> PlaybackQuality {
        isHEVCMP4(item: item, info: info) ? .original : .auto
    }

    static func canDirectPlayOnIOS(item: VideoItem, info: MediaInfo) -> Bool {
        if info.video.isEmpty { return true }
        guard appleContainers.contains(item.fileExtension) else { return false }

        if let defaultAudio = info.audio.first(where: { $0.isDefault }) ?? info.audio.first {
            if !appleAudioCodecs.contains(defaultAudio.codec.lowercased()) {
                return false
            }
        }

        switch info.video.lowercased() {
        case "hevc":
            if !info.videoProfile.isEmpty && !["Main", "Main 10"].contains(info.videoProfile) {
                return false
            }
            return true
        case "h264", "mpeg4":
            return true
        default:
            return false
        }
    }

    static func candidateModes(
        item: VideoItem,
        info: MediaInfo,
        capabilities: PlaybackCapabilities,
        quality: PlaybackQuality,
        selectedAudioID: Int
    ) -> [StreamMode] {
        let primaryAudioID = (info.audio.first(where: { $0.isDefault }) ?? info.audio.first)?.id ?? -1
        let usingOtherAudio = selectedAudioID != primaryAudioID
        let transcodeAvailable = canTranscode(info: info, capabilities: capabilities)
        let compatiblePreset = item.height > 720 ? "1080" : "720"
        let hevcContainer = isHEVCMP4(item: item, info: info)

        var effectiveQuality = quality
        if !transcodeAvailable && effectiveQuality.isTranscodePreset {
            effectiveQuality = .auto
        }

        var modes: [StreamMode] = []

        if effectiveQuality.isTranscodePreset {
            modes.append(.transcode(effectiveQuality.rawValue))
            return modes
        }

        let wantOriginal = (effectiveQuality == .original)
        if !usingOtherAudio {
            if wantOriginal || canDirectPlayOnIOS(item: item, info: info) {
                modes.append(.direct)
            }
            // iOS 对 hev1 封装支持不完整，优先使用主机零转码重封装的 hvc1.mp4 视图
            if capabilities.remux && hevcContainer && info.videoTag == "hev1" {
                modes.insert(.hvc1, at: 0)
            }
        }

        if !wantOriginal {
            if capabilities.remux && info.video == "h264" && info.duration > 0 {
                modes.append(.copy)
            }
            if transcodeAvailable {
                modes.append(.transcode(compatiblePreset))
            }
        }

        if modes.isEmpty && !usingOtherAudio {
            modes.append(.direct)
        }
        return modes
    }

    static func failureMessage(
        info: MediaInfo,
        capabilities: PlaybackCapabilities,
        quality: PlaybackQuality
    ) -> String {
        if info.video == "hevc" {
            if quality == .original {
                var msg = "此设备无法直接解码该视频的 HEVC 原画（未触发主机转码）。"
                if info.videoTag == "hev1" && !capabilities.remux {
                    msg += "请检查主机和账户的转封装权限。"
                }
                return msg
            } else if !canTranscode(info: info, capabilities: capabilities) {
                return "此设备无法直放 HEVC，且主机解码不可用。请检查转码权限与 FFmpeg 状态。"
            } else {
                return "主机解码 HEVC 失败，请尝试切换较低画质或在管理后台改用 CPU 软件解码。"
            }
        }
        if quality == .original {
            return "iOS 无法直接解码此视频封装格式，请切换为「自动」或较低画质。"
        }
        return "没有可用的视频流，请检查源文件与主机 FFmpeg 状态，或切换画质重试。"
    }
}
