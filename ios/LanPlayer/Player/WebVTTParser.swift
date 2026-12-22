import Foundation

struct SubtitleCue: Sendable, Equatable {
    let start: Double
    let end: Double
    let text: String
}

/// 轻量高速原生 WebVTT 字幕解析器（支持实时本地时间偏移与标签清洗）
enum WebVTTParser {
    static func parse(_ raw: String) -> [SubtitleCue] {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []
        cues.reserveCapacity(blocks.count)

        for block in blocks {
            let lines = block
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard !lines.isEmpty else { continue }
            if lines[0].hasPrefix("WEBVTT") || lines[0].hasPrefix("NOTE") || lines[0].hasPrefix("STYLE") || lines[0].hasPrefix("REGION") {
                continue
            }

            var timingIndex: Int?
            for (idx, line) in lines.enumerated() where line.contains("-->") {
                timingIndex = idx
                break
            }
            guard let tIdx = timingIndex else { continue }

            let timingLine = lines[tIdx]
            let parts = timingLine.components(separatedBy: "-->")
            guard parts.count >= 2 else { continue }

            let startRaw = parts[0].trimmingCharacters(in: .whitespaces)
            let endToken = parts[1]
                .trimmingCharacters(in: .whitespaces)
                .split(whereSeparator: { $0 == " " || $0 == "\t" })
                .first
                .map(String.init) ?? ""

            guard let start = parseTimestamp(startRaw),
                  let end = parseTimestamp(endToken),
                  end >= start else {
                continue
            }

            let textLines = lines.dropFirst(tIdx + 1)
            let joined = textLines.joined(separator: "\n")
            let cleaned = stripFormattingTags(joined).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            cues.append(SubtitleCue(start: start, end: end, text: cleaned))
        }

        return cues.sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            return $0.end < $1.end
        }
    }

    /// 查找指定播放时间（结合本地偏移）对应的活跃字幕文本
    static func activeText(in cues: [SubtitleCue], at playbackTime: Double, offset: Double) -> String {
        guard !cues.isEmpty else { return "" }
        // 正向偏移表示字幕延迟显示（延后出现），等价于查询更早的字幕时间戳
        let target = playbackTime - offset
        guard target >= 0 else { return "" }

        // 二分定位第一个 start > target 的位置，再向前回溯重叠区间
        var low = 0
        var high = cues.count
        while low < high {
            let mid = (low + high) / 2
            if cues[mid].start <= target {
                low = mid + 1
            } else {
                high = mid
            }
        }

        var matched: [String] = []
        var idx = low - 1
        var checked = 0
        while idx >= 0 && checked < 16 {
            let cue = cues[idx]
            if cue.start <= target && target <= cue.end {
                matched.append(cue.text)
            } else if target - cue.start > 30 {
                break
            }
            idx -= 1
            checked += 1
        }
        return matched.reversed().joined(separator: "\n")
    }

    private static func parseTimestamp(_ text: String) -> Double? {
        let sanitized = text.replacingOccurrences(of: ",", with: ".")
        let components = sanitized.split(separator: ":")
        guard components.count == 2 || components.count == 3 else { return nil }

        if components.count == 3 {
            guard let h = Double(components[0]),
                  let m = Double(components[1]),
                  let s = Double(components[2]) else { return nil }
            return h * 3600 + m * 60 + s
        } else {
            guard let m = Double(components[0]),
                  let s = Double(components[1]) else { return nil }
            return m * 60 + s
        }
    }

    private static func stripFormattingTags(_ text: String) -> String {
        var out = text
        // 清理 ASS 花括号标签与 WebVTT HTML 标签
        out = out.replacingOccurrences(of: #"\{\\[^}]*\}"#, with: "", options: .regularExpression)
        out = out.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        out = out.replacingOccurrences(of: "&amp;", with: "&")
        out = out.replacingOccurrences(of: "&lt;", with: "<")
        out = out.replacingOccurrences(of: "&gt;", with: ">")
        out = out.replacingOccurrences(of: "&nbsp;", with: " ")
        out = out.replacingOccurrences(of: "&quot;", with: "\"")
        return out
    }
}
