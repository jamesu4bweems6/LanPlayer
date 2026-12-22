import Foundation

// MARK: - API Models (100% aligned with LanPlayer Go backend)

struct Viewer: Codable, Equatable, Sendable {
    var admin: Bool
    var id: Int64
    var device: Int64
    var name: String
    var transcode: Bool

    static let guest = Viewer(admin: false, id: 0, device: 0, name: "访客", transcode: true)

    init(admin: Bool = false, id: Int64 = 0, device: Int64 = 0, name: String = "访客", transcode: Bool = true) {
        self.admin = admin
        self.id = id
        self.device = device
        self.name = name
        self.transcode = transcode
    }

    enum CodingKeys: String, CodingKey {
        case admin, id, device, name, transcode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        admin = try c.decodeIfPresent(Bool.self, forKey: .admin) ?? false
        id = try c.decodeIfPresent(Int64.self, forKey: .id) ?? 0
        device = try c.decodeIfPresent(Int64.self, forKey: .device) ?? 0
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "访客"
        transcode = try c.decodeIfPresent(Bool.self, forKey: .transcode) ?? true
    }
}

struct SessionResponse: Codable, Sendable {
    var authorized: Bool
    var authenticated: Bool
    var loginRequired: Bool
    var registered: Bool
    var localSetup: Bool
    var host: Bool
    var user: Viewer
    var version: String

    enum CodingKeys: String, CodingKey {
        case authorized, authenticated, loginRequired, registered, localSetup, host, user, version
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        authorized = try c.decodeIfPresent(Bool.self, forKey: .authorized) ?? false
        authenticated = try c.decodeIfPresent(Bool.self, forKey: .authenticated) ?? false
        loginRequired = try c.decodeIfPresent(Bool.self, forKey: .loginRequired) ?? true
        registered = try c.decodeIfPresent(Bool.self, forKey: .registered) ?? false
        localSetup = try c.decodeIfPresent(Bool.self, forKey: .localSetup) ?? false
        host = try c.decodeIfPresent(Bool.self, forKey: .host) ?? false
        user = try c.decodeIfPresent(Viewer.self, forKey: .user) ?? .guest
        version = try c.decodeIfPresent(String.self, forKey: .version) ?? ""
    }
}

struct ScanState: Codable, Equatable, Sendable {
    var running: Bool
    var library: String
    var done: Int
    var total: Int
    var revision: Int64

    static let idle = ScanState(running: false, library: "", done: 0, total: 0, revision: 0)

    init(running: Bool = false, library: String = "", done: Int = 0, total: Int = 0, revision: Int64 = 0) {
        self.running = running
        self.library = library
        self.done = done
        self.total = total
        self.revision = revision
    }

    enum CodingKeys: String, CodingKey {
        case running, library, done, total, revision
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        running = try c.decodeIfPresent(Bool.self, forKey: .running) ?? false
        library = try c.decodeIfPresent(String.self, forKey: .library) ?? ""
        done = try c.decodeIfPresent(Int.self, forKey: .done) ?? 0
        total = try c.decodeIfPresent(Int.self, forKey: .total) ?? 0
        revision = try c.decodeIfPresent(Int64.self, forKey: .revision) ?? 0
    }
}

struct LibraryItem: Codable, Identifiable, Hashable, Sendable {
    var id: Int64
    var name: String
    var kind: String
    var count: Int
    var protected: Bool
    var locked: Bool
    var root: String
    var scanned: Int64
    var issue: String

    var kindDisplayName: String {
        switch kind {
        case "movie": return "电影"
        case "tv": return "电视剧"
        default: return "个人视频"
        }
    }

    var kindIcon: String {
        switch kind {
        case "movie": return "film"
        case "tv": return "tv"
        default: return "play.rectangle.on.rectangle"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, name, kind, count, protected, locked, root, scanned, issue
    }

    init(
        id: Int64, name: String, kind: String = "video", count: Int = 0,
        protected: Bool = false, locked: Bool = false, root: String = "",
        scanned: Int64 = 0, issue: String = ""
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.count = count
        self.protected = protected
        self.locked = locked
        self.root = root
        self.scanned = scanned
        self.issue = issue
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int64.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "媒体库"
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "video"
        count = try c.decodeIfPresent(Int.self, forKey: .count) ?? 0
        protected = try c.decodeIfPresent(Bool.self, forKey: .protected) ?? false
        locked = try c.decodeIfPresent(Bool.self, forKey: .locked) ?? false
        root = try c.decodeIfPresent(String.self, forKey: .root) ?? ""
        scanned = try c.decodeIfPresent(Int64.self, forKey: .scanned) ?? 0
        issue = try c.decodeIfPresent(String.self, forKey: .issue) ?? ""
    }
}

struct LibrariesResponse: Codable, Sendable {
    var libraries: [LibraryItem]
    var user: Viewer
    var loginRequired: Bool
    var scan: ScanState
    var historyRevision: UInt64

    enum CodingKeys: String, CodingKey {
        case libraries, user, loginRequired, scan, historyRevision
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        libraries = try c.decodeIfPresent([LibraryItem].self, forKey: .libraries) ?? []
        user = try c.decodeIfPresent(Viewer.self, forKey: .user) ?? .guest
        loginRequired = try c.decodeIfPresent(Bool.self, forKey: .loginRequired) ?? true
        scan = try c.decodeIfPresent(ScanState.self, forKey: .scan) ?? .idle
        historyRevision = try c.decodeIfPresent(UInt64.self, forKey: .historyRevision) ?? 0
    }
}

struct VideoItem: Codable, Identifiable, Hashable, Sendable {
    var id: Int64
    var library: Int64
    var kind: String
    var title: String
    var file: String
    var folder: String
    var size: Int64
    var added: Int64
    var duration: Double
    var width: Int
    var height: Int
    var codec: String
    var audio: String
    var cover: Int64
    var position: Double
    var updated: Int64
    var ended: Bool
    var favorite: Bool
    var plot: String
    var year: String
    var genre: String
    var rating: String
    var manual: Bool
    var hasPoster: Bool

    var fileExtension: String {
        (file as NSString).pathExtension.lowercased()
    }

    var fileName: String {
        (file as NSString).lastPathComponent
    }

    var lastFolderName: String? {
        let parts = folder.split(separator: "/").filter { !$0.isEmpty }
        return parts.last.map(String.init)
    }

    var canResume: Bool {
        position >= 1 && !ended
    }

    var progressRatio: Double {
        guard duration > 0 else { return 0 }
        if ended { return 1 }
        return min(max(position / duration, 0), 1)
    }

    var resolutionLabel: String? {
        let shortSide = min(width, height)
        if shortSide >= 4320 { return "8K" }
        if shortSide >= 2160 { return "4K" }
        if shortSide >= 1440 { return "2K" }
        if shortSide >= 1080 { return "1080P" }
        if shortSide > 0 { return "\(shortSide)P" }
        return nil
    }

    var isPortraitVideo: Bool {
        width > 0 && height > 0 && height > width
    }

    enum CodingKeys: String, CodingKey {
        case id, library, kind, title, file, folder, size, added, duration
        case width, height, codec, audio, cover, position, updated, ended
        case favorite, plot, year, genre, rating, manual, hasPoster
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int64.self, forKey: .id)
        library = try c.decodeIfPresent(Int64.self, forKey: .library) ?? 0
        kind = try c.decodeIfPresent(String.self, forKey: .kind) ?? "video"
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        file = try c.decodeIfPresent(String.self, forKey: .file) ?? ""
        folder = try c.decodeIfPresent(String.self, forKey: .folder) ?? ""
        size = try c.decodeIfPresent(Int64.self, forKey: .size) ?? 0
        added = try c.decodeIfPresent(Int64.self, forKey: .added) ?? 0
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        width = try c.decodeIfPresent(Int.self, forKey: .width) ?? 0
        height = try c.decodeIfPresent(Int.self, forKey: .height) ?? 0
        codec = try c.decodeIfPresent(String.self, forKey: .codec) ?? ""
        audio = try c.decodeIfPresent(String.self, forKey: .audio) ?? ""
        cover = try c.decodeIfPresent(Int64.self, forKey: .cover) ?? 0
        position = try c.decodeIfPresent(Double.self, forKey: .position) ?? 0
        updated = try c.decodeIfPresent(Int64.self, forKey: .updated) ?? 0
        ended = try c.decodeIfPresent(Bool.self, forKey: .ended) ?? false
        favorite = try c.decodeIfPresent(Bool.self, forKey: .favorite) ?? false
        plot = try c.decodeIfPresent(String.self, forKey: .plot) ?? ""
        year = try c.decodeIfPresent(String.self, forKey: .year) ?? ""
        genre = try c.decodeIfPresent(String.self, forKey: .genre) ?? ""
        rating = try c.decodeIfPresent(String.self, forKey: .rating) ?? ""
        manual = try c.decodeIfPresent(Bool.self, forKey: .manual) ?? false
        hasPoster = try c.decodeIfPresent(Bool.self, forKey: .hasPoster) ?? false
    }
}

struct FolderItem: Codable, Identifiable, Hashable, Sendable {
    var name: String
    var count: Int
    var id: String { name }
}

struct HomeResponse: Codable, Sendable {
    var libraries: [LibraryItem]
    var continueWatching: [VideoItem]
    var latest: [String: [VideoItem]]
    var favorites: [VideoItem]
    var scan: ScanState

    enum CodingKeys: String, CodingKey {
        case libraries
        case continueWatching = "continue"
        case latest, favorites, scan
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        libraries = try c.decodeIfPresent([LibraryItem].self, forKey: .libraries) ?? []
        continueWatching = try c.decodeIfPresent([VideoItem].self, forKey: .continueWatching) ?? []
        latest = try c.decodeIfPresent([String: [VideoItem]].self, forKey: .latest) ?? [:]
        favorites = try c.decodeIfPresent([VideoItem].self, forKey: .favorites) ?? []
        scan = try c.decodeIfPresent(ScanState.self, forKey: .scan) ?? .idle
    }
}

struct VideosResponse: Codable, Sendable {
    var items: [VideoItem]
    var more: Bool
    var folders: [FolderItem]
    var scan: ScanState

    enum CodingKeys: String, CodingKey {
        case items, more, folders, scan
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = try c.decodeIfPresent([VideoItem].self, forKey: .items) ?? []
        more = try c.decodeIfPresent(Bool.self, forKey: .more) ?? false
        folders = try c.decodeIfPresent([FolderItem].self, forKey: .folders) ?? []
        scan = try c.decodeIfPresent(ScanState.self, forKey: .scan) ?? .idle
    }
}

struct VideoDetailResponse: Codable, Sendable {
    var item: VideoItem
    var related: [VideoItem]
}

struct QueueEntry: Codable, Identifiable, Hashable, Sendable {
    var id: Int64
    var title: String
}

struct MediaTrack: Codable, Identifiable, Hashable, Sendable {
    var id: Int
    var title: String
    var language: String
    var codec: String
    var isDefault: Bool
    var external: Bool
    var supported: Bool

    var displayName: String {
        var parts: [String] = []
        if !title.isEmpty { parts.append(title) }
        if !language.isEmpty && language.lowercased() != "und" {
            let mapped = Self.languageLabel(language)
            if !parts.contains(mapped) { parts.append(mapped) }
        }
        if parts.isEmpty {
            parts.append(external ? "外挂字幕" : "轨道 #\(id)")
        }
        if !codec.isEmpty {
            parts.append(codec.uppercased())
        }
        return parts.joined(separator: " · ")
    }

    private static func languageLabel(_ code: String) -> String {
        switch code.lowercased() {
        case "chi", "zho", "zh", "chs", "sc": return "中文"
        case "cht", "tc": return "繁体中文"
        case "eng", "en": return "英语"
        case "jpn", "ja": return "日语"
        case "kor", "ko": return "韩语"
        case "fre", "fra", "fr": return "法语"
        case "ger", "deu", "de": return "德语"
        case "spa", "es": return "西班牙语"
        default: return code.uppercased()
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, title, language, codec
        case isDefault = "default"
        case external, supported
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? ""
        codec = try c.decodeIfPresent(String.self, forKey: .codec) ?? ""
        isDefault = try c.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        external = try c.decodeIfPresent(Bool.self, forKey: .external) ?? false
        supported = try c.decodeIfPresent(Bool.self, forKey: .supported) ?? true
    }
}

struct MediaInfo: Codable, Sendable {
    var duration: Double
    var video: String
    var videoTag: String
    var videoProfile: String
    var videoLevel: Int
    var audio: [MediaTrack]
    var subtitles: [MediaTrack]

    static let empty = MediaInfo(duration: 0, video: "", videoTag: "", videoProfile: "", videoLevel: 0, audio: [], subtitles: [])

    init(
        duration: Double = 0, video: String = "", videoTag: String = "",
        videoProfile: String = "", videoLevel: Int = 0,
        audio: [MediaTrack] = [], subtitles: [MediaTrack] = []
    ) {
        self.duration = duration
        self.video = video
        self.videoTag = videoTag
        self.videoProfile = videoProfile
        self.videoLevel = videoLevel
        self.audio = audio
        self.subtitles = subtitles
    }

    enum CodingKeys: String, CodingKey {
        case duration, video, videoTag, videoProfile, videoLevel, audio, subtitles
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        video = try c.decodeIfPresent(String.self, forKey: .video) ?? ""
        videoTag = try c.decodeIfPresent(String.self, forKey: .videoTag) ?? ""
        videoProfile = try c.decodeIfPresent(String.self, forKey: .videoProfile) ?? ""
        videoLevel = try c.decodeIfPresent(Int.self, forKey: .videoLevel) ?? 0
        audio = try c.decodeIfPresent([MediaTrack].self, forKey: .audio) ?? []
        subtitles = try c.decodeIfPresent([MediaTrack].self, forKey: .subtitles) ?? []
    }
}

struct PlaybackCapabilities: Codable, Sendable {
    var encoder: String
    var available: [String]
    var hevcDecoder: String
    var hevcDecoders: [String]
    var probing: Bool
    var preview: Bool
    var remux: Bool
    var active: Int

    static let empty = PlaybackCapabilities(
        encoder: "", available: [], hevcDecoder: "", hevcDecoders: [],
        probing: false, preview: false, remux: false, active: 0
    )

    init(
        encoder: String = "", available: [String] = [], hevcDecoder: String = "",
        hevcDecoders: [String] = [], probing: Bool = false, preview: Bool = false,
        remux: Bool = false, active: Int = 0
    ) {
        self.encoder = encoder
        self.available = available
        self.hevcDecoder = hevcDecoder
        self.hevcDecoders = hevcDecoders
        self.probing = probing
        self.preview = preview
        self.remux = remux
        self.active = active
    }

    enum CodingKeys: String, CodingKey {
        case encoder, available, hevcDecoder, hevcDecoders, probing, preview, remux, active
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        encoder = try c.decodeIfPresent(String.self, forKey: .encoder) ?? ""
        available = try c.decodeIfPresent([String].self, forKey: .available) ?? []
        hevcDecoder = try c.decodeIfPresent(String.self, forKey: .hevcDecoder) ?? ""
        hevcDecoders = try c.decodeIfPresent([String].self, forKey: .hevcDecoders) ?? []
        probing = try c.decodeIfPresent(Bool.self, forKey: .probing) ?? false
        preview = try c.decodeIfPresent(Bool.self, forKey: .preview) ?? false
        remux = try c.decodeIfPresent(Bool.self, forKey: .remux) ?? false
        active = try c.decodeIfPresent(Int.self, forKey: .active) ?? 0
    }
}

struct PlaybackInfoResponse: Codable, Sendable {
    var info: MediaInfo
    var capabilities: PlaybackCapabilities
}

struct AdminStatusResponse: Codable, Sendable {
    var libraries: [LibraryItem]
    var scan: ScanState
    var ffmpeg: Bool
    var ffprobe: Bool
    var data: String
    var playback: PlaybackCapabilities
}

// MARK: - Playback & Browse Enums

enum PlaybackQuality: String, CaseIterable, Identifiable, Sendable {
    case auto
    case original
    case p1080 = "1080"
    case p720 = "720"
    case p480 = "480"
    case p360 = "360"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "自动"
        case .original: return "原画"
        case .p1080: return "1080P"
        case .p720: return "720P"
        case .p480: return "480P"
        case .p360: return "360P"
        }
    }

    var subtitle: String {
        switch self {
        case .auto: return "优先原画硬解，按兼容性自动切换"
        case .original: return "直接播放源文件，保留原始码率与色深"
        case .p1080: return "实时转码 · 约 6 Mbps"
        case .p720: return "实时转码 · 约 3.2 Mbps"
        case .p480: return "实时转码 · 约 1.5 Mbps"
        case .p360: return "实时转码 · 约 850 Kbps"
        }
    }

    var isTranscodePreset: Bool {
        switch self {
        case .auto, .original: return false
        case .p1080, .p720, .p480, .p360: return true
        }
    }
}

enum AspectMode: String, CaseIterable, Identifiable, Sendable {
    case fit
    case cover
    case stretch
    case ratio16x9 = "16:9"
    case ratio4x3 = "4:3"
    case ratio21x9 = "21:9"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fit: return "自适应"
        case .cover: return "裁剪铺满"
        case .stretch: return "拉伸铺满"
        case .ratio16x9: return "16:9"
        case .ratio4x3: return "4:3"
        case .ratio21x9: return "21:9"
        }
    }

    var targetRatio: CGFloat? {
        switch self {
        case .ratio16x9: return 16.0 / 9.0
        case .ratio4x3: return 4.0 / 3.0
        case .ratio21x9: return 21.0 / 9.0
        default: return nil
        }
    }
}

enum SubtitleSize: String, CaseIterable, Identifiable, Sendable {
    case small
    case normal
    case large

    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return "小"
        case .normal: return "标准"
        case .large: return "大"
        }
    }

    var fontSize: CGFloat {
        switch self {
        case .small: return 15
        case .normal: return 19
        case .large: return 24
        }
    }
}

enum VideoSort: String, CaseIterable, Identifiable, Sendable {
    case added
    case title
    case duration
    case size

    var id: String { rawValue }

    var title: String {
        switch self {
        case .added: return "最新添加"
        case .title: return "名称"
        case .duration: return "时长"
        case .size: return "文件大小"
        }
    }
}

enum WatchFilter: String, CaseIterable, Identifiable, Sendable {
    case all = ""
    case unwatched
    case watching
    case watched

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部状态"
        case .unwatched: return "未看"
        case .watching: return "观看中"
        case .watched: return "已看完"
        }
    }
}

/// 播放器启动请求
struct PlaybackRequest: Identifiable, Hashable, Sendable {
    let id = UUID()
    let videoID: Int64
    let startAtZero: Bool
    let presetQueue: [QueueEntry]?
    let startShuffled: Bool

    init(videoID: Int64, startAtZero: Bool = false, presetQueue: [QueueEntry]? = nil, startShuffled: Bool = false) {
        self.videoID = videoID
        self.startAtZero = startAtZero
        self.presetQueue = presetQueue
        self.startShuffled = startShuffled
    }
}

// MARK: - Formatting Helpers

enum LPFormat {
    static func duration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds : 0))
        let h = total / 3600
        let m = (total / 60) % 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    static func fileSize(_ bytes: Int64) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = Double(max(0, bytes))
        var index = 0
        while value >= 1024 && index < units.count - 1 {
            value /= 1024
            index += 1
        }
        return index == 0 ? "\(Int(value)) B" : String(format: "%.1f %@", value, units[index])
    }

    static func date(_ millis: Int64) -> String {
        guard millis > 0 else { return "-" }
        let date = Date(timeIntervalSince1970: Double(millis) / 1000.0)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    static func encoderDisplayName(_ code: String) -> String {
        switch code {
        case "libx264": return "CPU · x264"
        case "h264_nvenc": return "NVIDIA · NVENC"
        case "h264_qsv": return "Intel · Quick Sync"
        case "h264_amf": return "AMD · AMF"
        default: return code.isEmpty ? "不可用" : code
        }
    }

    static func hevcDecoderDisplayName(_ code: String) -> String {
        switch code {
        case "hevc": return "CPU · 软件解码"
        case "hevc_cuvid": return "NVIDIA · NVDEC"
        case "hevc_qsv": return "Intel · Quick Sync"
        case "hevc_amf": return "AMD · AMF"
        default: return code.isEmpty ? "不可用" : code
        }
    }
}
