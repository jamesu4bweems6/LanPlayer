package main

import (
	"bufio"
	"bytes"
	"context"
	"fmt"
	"math"
	"net/http"
	"net/url"
	"slices"
	"strconv"
	"strings"
	"time"
)

type quality struct{ width, height, kbps int }

var qualities = map[string]quality{
	"1080": {1920, 1080, 6000}, "720": {1280, 720, 3200},
	"480": {854, 480, 1500}, "360": {640, 360, 850},
}

type boundary struct {
	// presentation is used by the player. cut is a decoder packet boundary.
	presentation, cut float64
}

func encoderArgs(name string, bitrate int) []string {
	pixelFormat := "yuv420p"
	if name == "h264_qsv" {
		pixelFormat = "nv12"
	}
	args := []string{"-c:v", name, "-b:v", fmt.Sprintf("%dk", bitrate), "-maxrate", fmt.Sprintf("%dk", bitrate*5/4),
		"-bufsize", fmt.Sprintf("%dk", bitrate*2), "-pix_fmt", pixelFormat, "-bf", "0", "-g", "100"}
	switch name {
	case "libx264":
		args = append(args, "-preset", "veryfast", "-threads", "4", "-tune", "zerolatency")
	case "h264_nvenc":
		args = append(args, "-preset", "p3")
	case "h264_qsv":
		args = append(args, "-preset", "veryfast")
	case "h264_amf":
		args = append(args, "-quality", "speed")
	}
	return args
}

func fixedBounds(d float64) []boundary {
	bounds := []boundary{{}}
	for at := 4.0; at < d-0.25; at += 4 {
		bounds = append(bounds, boundary{at, at})
	}
	return append(bounds, boundary{d, d})
}

// H.264 passthrough must start on a real random-access packet, including on
// sources with B-frames. Stop probing large or difficult files and use the
// fixed-duration encoder instead of blocking playback on an index scan.
func (p *playbackEngine) copyBounds(ctx context.Context, f sourceFile, m mediaInfo) []boundary {
	key := f.key + "/keyframes"
	if cached, ok := p.get(key).([]boundary); ok {
		return cached
	}
	if m.Video != "h264" {
		return nil
	}
	b, err := p.command(ctx, p.aux, 4*time.Second, p.tools.probe, nil, 24<<20,
		"-v", "error", "-protocol_whitelist", "file", "-format_whitelist", formats,
		"-select_streams", "V:0", "-show_entries", "packet=pts_time,dts_time,flags", "-of", "csv=p=0", f.path)
	if err != nil {
		return nil
	}
	bounds := []boundary{{}}
	reader := bufio.NewScanner(bytes.NewReader(b))
	haveKey := false
	for reader.Scan() {
		if !bytes.Contains(reader.Bytes(), []byte("K")) {
			continue
		}
		fields := strings.Split(reader.Text(), ",")
		if len(fields) < 3 || !strings.Contains(fields[2], "K") {
			continue
		}
		pts, e := strconv.ParseFloat(fields[0], 64)
		if e != nil {
			continue
		}
		pts -= m.start
		if !haveKey && pts > 0.4 {
			return nil
		}
		haveKey = true
		last := bounds[len(bounds)-1]
		if pts < last.presentation+3.5 || pts > m.Duration-0.25 {
			continue
		}
		dts, e := strconv.ParseFloat(fields[1], 64)
		if e != nil {
			return nil
		}
		// Allow for container rounding without including a preceding frame.
		cut := dts - m.start - 0.003
		if cut <= last.cut || math.Abs(pts-cut) > 0.5 || pts-last.presentation > 12 {
			return nil
		}
		bounds = append(bounds, boundary{pts, cut})
	}
	if !haveKey || reader.Err() != nil || m.Duration-bounds[len(bounds)-1].presentation > 12 {
		return nil
	}
	bounds = append(bounds, boundary{m.Duration, m.Duration})
	p.put(key, bounds)
	return bounds
}

func playlist(bounds []boundary, q string, audio int) string {
	var body strings.Builder
	longest := 0.0
	for i := 0; i < len(bounds)-1; i++ {
		length := bounds[i+1].presentation - bounds[i].presentation
		longest = max(length, longest)
		fmt.Fprintf(&body, "#EXTINF:%.6f,\n%d.ts?quality=%s&audio=%d\n", length, i, q, audio)
	}
	return fmt.Sprintf("#EXTM3U\n#EXT-X-VERSION:6\n#EXT-X-TARGETDURATION:%d\n#EXT-X-MEDIA-SEQUENCE:0\n#EXT-X-PLAYLIST-TYPE:VOD\n#EXT-X-INDEPENDENT-SEGMENTS\n%s#EXT-X-ENDLIST\n", int(math.Ceil(longest)), body.String())
}

func audioChoice(m mediaInfo, params url.Values) (track, bool) {
	if len(m.Audio) == 0 {
		return track{ID: -1}, params.Get("audio") == "" || params.Get("audio") == "-1"
	}
	if !params.Has("audio") {
		for _, t := range m.Audio {
			if t.Default {
				return t, true
			}
		}
		return m.Audio[0], true
	}
	n, err := strconv.Atoi(params.Get("audio"))
	if err != nil {
		return track{}, false
	}
	return m.audio(n)
}

func seconds(n float64) string { return strconv.FormatFloat(n, 'f', 6, 64) }

func segmentArgs(f sourceFile, from, to boundary, audio track, q, decoder, enc string) []string {
	start := from.cut
	var trim float64
	if q == "copy" {
		trim = min(start, 0.5)
	}
	args := []string{"-nostdin", "-v", "error", "-threads", "3", "-filter_threads", "2", "-ss", seconds(start - trim)}
	if decoder != "" {
		// Only override the first non-cover input stream. Audio alone is not a valid result.
		args = append(args, "-abort_on", "empty_output_stream", "-c:V:0", decoder)
	}
	args = append(args, inputArgs(f.path)...)
	if trim > 0 {
		args = append(args, "-ss", seconds(trim))
	}
	args = append(args, "-t", seconds(to.cut-start), "-map", "0:V:0", "-sn", "-dn")
	if audio.ID >= 0 {
		args = append(args, "-map", "0:"+strconv.Itoa(audio.ID))
		transcodeAudio := q != "copy" || audio.Codec != "aac"
		if !transcodeAudio {
			args = append(args, "-c:a", "copy")
		} else {
			// FFmpeg's native AAC encoder adds a 1024-sample priming frame. MPEG-TS
			// has no edit list to describe it, so compensate before encoding. This
			// keeps the audio PTS aligned with the video PTS in every independent
			// segment while preserving any offset present in the source.
			filters := []string{"asetpts=PTS+" + seconds(1024.0/48000.0) + "/TB"}
			// Keep a short audio track from tripping empty_output_stream on later segments.
			// The output -t above bounds the silence to this segment.
			if decoder != "" {
				filters = append(filters, "apad")
			}
			args = append(args, "-af", strings.Join(filters, ","))
			args = append(args, "-c:a", "aac", "-ac", "2", "-ar", "48000", "-b:a", "160k")
		}
	} else {
		args = append(args, "-an")
	}
	if q == "copy" {
		args = append(args, "-c:v", "copy", "-bsf:v", "h264_mp4toannexb")
	} else {
		profile := qualities[q]
		scale := fmt.Sprintf("scale=w='min(iw,%d)':h='min(ih,%d)':force_original_aspect_ratio=decrease:force_divisible_by=2:reset_sar=1", profile.width, profile.height)
		args = append(args, "-vf", scale)
		args = append(args, encoderArgs(enc, profile.kbps)...)
	}
	// Keep timestamps continuous across independent requests. The fixed lead-in
	// keeps reordered video and priming audio away from negative timestamps.
	return append(args, "-output_ts_offset", seconds(start+1), "-mpegts_copyts", "1", "-muxdelay", "0", "-f", "mpegts", "pipe:1")
}

func (p *playbackEngine) segment(ctx context.Context, f sourceFile, from, to boundary, audio track, q, decoder string) ([]byte, error) {
	caps := p.capabilities()
	p.mu.Lock()
	pool := p.workers
	p.mu.Unlock()
	// Main 10, high resolutions or unusual chroma formats may exceed a GPU's limits.
	// Remember failures per source and decoder without disabling hardware for other files.
	fallbackKey := f.key + "/software/" + decoder
	canRetryDecode := decoder != "" && decoder != "hevc" && slices.Contains(caps.HEVCDecoders, "hevc")
	if canRetryDecode && p.get(fallbackKey) == true {
		decoder = "hevc"
		canRetryDecode = false
	}
	run := func(encoder string) ([]byte, error) {
		args := segmentArgs(f, from, to, audio, q, decoder, encoder)
		return p.command(ctx, pool, 40*time.Second, p.tools.ffmpeg, nil, 64<<20, args...)
	}
	b, err := run(caps.Encoder)
	if (err != nil || len(b) == 0) && ctx.Err() == nil && canRetryDecode {
		decoder = "hevc"
		b, err = run(caps.Encoder)
		if err == nil && len(b) > 0 {
			p.put(fallbackKey, true)
		}
	}
	if (err != nil || len(b) == 0) && ctx.Err() == nil && q != "copy" && caps.Encoder != "libx264" && slices.Contains(caps.Available, "libx264") {
		b, err = run("libx264")
		if err == nil && len(b) > 0 {
			p.mu.Lock()
			p.selected = "libx264"
			p.mu.Unlock()
		}
	}
	return b, err
}

func (s *server) hls(w http.ResponseWriter, r *http.Request) {
	if !current(r).Transcode || !s.config.get().Enabled {
		fail(w, 403, "主机未授权转码或转封装")
		return
	}
	ctx := r.Context()
	q := r.URL.Query().Get("quality")
	if _, ok := qualities[q]; !ok && q != "copy" {
		fail(w, 400, "未提供此画质")
		return
	}
	part := r.PathValue("part")
	i, err := strconv.Atoi(strings.TrimSuffix(part, ".ts"))
	if part != "index.m3u8" && (err != nil || i < 0 || !strings.HasSuffix(part, ".ts")) {
		fail(w, 404, "分片无效")
		return
	}
	f, err := s.source(idOf(r))
	if err != nil {
		dbError(w, err)
		return
	}
	p := s.playback
	if p.tools.ffmpeg == "" {
		fail(w, 503, "未找到 FFmpeg")
		return
	}
	m := p.tracks(ctx, f)
	if m.Duration <= 0 || m.Duration > 604800 {
		fail(w, 422, "无法获取有效的视频时长")
		return
	}
	audio, ok := audioChoice(m, r.URL.Query())
	if !ok {
		fail(w, 400, "音轨无效")
		return
	}
	var bounds []boundary
	var decoder string
	if q == "copy" {
		bounds = p.copyBounds(ctx, f, m)
		if len(bounds) < 2 {
			fail(w, 422, "此视频需要转码播放")
			return
		}
	} else {
		caps := p.capabilities()
		if caps.Encoder == "" || (m.Video == "hevc" && caps.HEVCDecoder == "") {
			select {
			case <-p.ready:
				caps = p.capabilities()
			case <-ctx.Done():
				return
			}
		}
		if m.Video == "hevc" {
			decoder = caps.HEVCDecoder
			if decoder == "" {
				fail(w, 503, "主机未检测到可用的 HEVC 解码器")
				return
			}
		}
		if caps.Encoder == "" {
			fail(w, 503, "未检测到可用的 H.264 编码器")
			return
		}
		bounds = fixedBounds(m.Duration)
	}
	if part == "index.m3u8" {
		w.Header().Set("Content-Type", "application/vnd.apple.mpegurl")
		_, _ = w.Write([]byte(playlist(bounds, q, audio.ID)))
		return
	}
	if i >= len(bounds)-1 {
		fail(w, 404, "分片不存在")
		return
	}
	done := p.addJob(job{Video: idOf(r), User: current(r).Name, Quality: q, Segment: i, Started: now()})
	defer done()
	b, err := p.segment(ctx, f, bounds[i], bounds[i+1], audio, q, decoder)
	if err != nil || len(b) == 0 {
		fail(w, 502, "视频处理失败，请切换画质或音轨")
		return
	}
	w.Header().Set("Content-Type", "video/mp2t")
	http.ServeContent(w, r, part, time.Time{}, bytes.NewReader(b))
}
