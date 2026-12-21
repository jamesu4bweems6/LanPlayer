package main

import (
	"bytes"
	"context"
	"database/sql"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"math"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"sync"
	"time"
)

type playbackEngine struct {
	tools         mediaTools
	ctx           context.Context
	cancel        context.CancelFunc
	ready         chan struct{}
	workers       chan struct{}
	aux           chan struct{}
	mu            sync.Mutex
	encoders      []string
	selected      string
	preferred     string
	hevcDecoders  []string
	preferredHEVC string
	jobs          map[*job]job
	cache         map[string]any
}

type capabilities struct {
	Encoder      string   `json:"encoder"`
	Available    []string `json:"available"`
	HEVCDecoder  string   `json:"hevcDecoder"`
	HEVCDecoders []string `json:"hevcDecoders"`
	Probing      bool     `json:"probing"`
	Preview      bool     `json:"preview"`
	Remux        bool     `json:"remux"`
	Active       int      `json:"active"`
}

func newPlaybackEngine(parent context.Context, tools mediaTools) *playbackEngine {
	ctx, cancel := context.WithCancel(parent)
	p := &playbackEngine{tools: tools, ctx: ctx, cancel: cancel, ready: make(chan struct{}), workers: make(chan struct{}, 2), aux: make(chan struct{}, 2), cache: make(map[string]any)}
	go p.probeCodecs()
	return p
}
func (p *playbackEngine) close() { p.cancel(); <-p.ready }
func (p *playbackEngine) capabilities() capabilities {
	p.mu.Lock()
	defer p.mu.Unlock()
	out := capabilities{
		Encoder: p.selected, Available: append([]string{}, p.encoders...),
		HEVCDecoders: append([]string{}, p.hevcDecoders...),
		Preview:      p.tools.ffmpeg != "", Remux: p.tools.mask() == 3, Active: len(p.workers),
	}
	if slices.Contains(p.encoders, p.preferred) {
		out.Encoder = p.preferred
	}
	if slices.Contains(p.hevcDecoders, p.preferredHEVC) {
		out.HEVCDecoder = p.preferredHEVC
	} else if len(p.hevcDecoders) > 0 {
		out.HEVCDecoder = p.hevcDecoders[0]
	}
	select {
	case <-p.ready:
	default:
		out.Probing = true
	}
	return out
}

func (p *playbackEngine) probeCodecs() {
	defer close(p.ready)
	if p.tools.ffmpeg == "" {
		return
	}
	var probes sync.WaitGroup
	probes.Go(p.probeEncoders)
	probes.Go(p.probeHEVC)
	probes.Wait()
}

func (p *playbackEngine) probeHEVC() {
	// One black IDR frame. Testing a real decode doesn't require an HEVC encoder on the host.
	// ffmpeg -f lavfi -i color=s=320x192:r=24 -c:v libx265 -x265-params info=0 -frames:v 1 -f hevc -
	sample, err := base64.StdEncoding.DecodeString("AAAAAUABDAH//wFgAAADAJAAAAMAAAMAPJWYCQAAAAFCAQEBYAAAAwCQAAADAAADADygCggMFllZpJMrwFoCAAADAAIAAAMAMBAAAAABRAHBcrRiQAAAASgBrx1leiD3AVv/8k7+xwAf0TKUFaPqqXHKBRiBJ7qgkw2UIAAHxA==")
	if err != nil {
		panic(err)
	}
	for _, decoder := range []string{"hevc", "hevc_cuvid", "hevc_qsv", "hevc_amf"} {
		if p.ctx.Err() != nil {
			return
		}
		frame, err := p.command(p.ctx, p.aux, 5*time.Second, p.tools.ffmpeg, sample, 1024,
			"-nostdin", "-v", "error", "-xerror", "-f", "hevc", "-c:v", decoder, "-i", "pipe:0",
			"-frames:v", "1", "-vf", "scale=16:16", "-pix_fmt", "yuv420p", "-f", "rawvideo", "pipe:1")
		if err != nil || len(frame) != 16*16*3/2 {
			continue
		}
		// Make software available immediately, but prefer working hardware in auto mode.
		p.mu.Lock()
		at := len(p.hevcDecoders)
		if at > 0 && p.hevcDecoders[at-1] == "hevc" {
			at--
		}
		p.hevcDecoders = slices.Insert(p.hevcDecoders, at, decoder)
		p.mu.Unlock()
	}
	log.Printf("可用 HEVC 解码器：%v", p.capabilities().HEVCDecoders)
}

func (p *playbackEngine) probeEncoders() {
	// A compiled-in encoder still needs compatible hardware and a working driver.
	for _, enc := range []string{"libx264", "h264_nvenc", "h264_qsv", "h264_amf"} {
		if p.ctx.Err() != nil {
			return
		}
		ctx, cancel := context.WithTimeout(p.ctx, 5*time.Second)
		args := []string{"-nostdin", "-v", "error", "-f", "lavfi", "-i", "color=c=black:s=1280x720:r=25", "-frames:v", "3"}
		args = append(args, encoderArgs(enc, 2500)...)
		args = append(args, "-f", "null", "-")
		cmd := exec.CommandContext(ctx, p.tools.ffmpeg, args...)
		quiet(cmd)
		err := cmd.Run()
		cancel()
		if err != nil {
			continue
		}
		p.mu.Lock()
		p.encoders = append(p.encoders, enc)
		if p.selected == "" || p.selected == "libx264" {
			p.selected = enc
		}
		p.mu.Unlock()
	}
	log.Printf("可用视频编码器：%v", p.capabilities().Available)
}

func (p *playbackEngine) get(key string) any {
	p.mu.Lock()
	defer p.mu.Unlock()
	return p.cache[key]
}
func (p *playbackEngine) put(key string, value any) {
	p.mu.Lock()
	defer p.mu.Unlock()
	// Cache small previews, metadata and per-file playback decisions, never video segments.
	if len(p.cache) >= 256 {
		for k := range p.cache {
			delete(p.cache, k)
			break
		}
	}
	p.cache[key] = value
}

type limitedBuffer struct {
	buf bytes.Buffer
	max int
}

func (b *limitedBuffer) Write(data []byte) (int, error) {
	if len(data) > b.max-b.buf.Len() {
		return 0, errors.New("media output limit exceeded")
	}
	return b.buf.Write(data)
}

// Bound memory and concurrent processes. A seek or a closed tab cancels obsolete work.
func (p *playbackEngine) command(ctx context.Context, pool chan struct{}, timeout time.Duration, exe string, stdin []byte, maxBytes int, args ...string) ([]byte, error) {
	if exe == "" {
		return nil, errors.New("工具不可用")
	}
	ctx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()
	stop := context.AfterFunc(p.ctx, cancel)
	defer stop()
	select {
	case pool <- struct{}{}:
		defer func() { <-pool }()
	case <-ctx.Done():
		return nil, ctx.Err()
	}
	cmd := exec.CommandContext(ctx, exe, args...)
	quiet(cmd)
	if stdin != nil {
		cmd.Stdin = bytes.NewReader(stdin)
	}
	out := &limitedBuffer{max: maxBytes}
	cmd.Stdout = out
	cmd.Stderr = io.Discard
	if err := cmd.Run(); err != nil {
		return nil, err
	}
	return out.buf.Bytes(), nil
}

type sourceFile struct {
	path     string
	root     string
	key      string
	duration float64
}

func (s *server) source(id int64) (sourceFile, error) {
	var f sourceFile
	var rel string
	err := s.db.QueryRow("SELECT l.root,v.file,v.duration FROM videos v JOIN libraries l ON l.id=v.library WHERE v.id=?", id).Scan(&f.root, &rel, &f.duration)
	if err != nil {
		return f, err
	}
	f.path, err = filepath.EvalSymlinks(filepath.Join(f.root, filepath.FromSlash(rel)))
	if err != nil || !inside(f.root, f.path) || mediaType(f.path) == "" {
		return f, sql.ErrNoRows
	}
	info, err := os.Stat(f.path)
	if err != nil || !info.Mode().IsRegular() {
		return f, sql.ErrNoRows
	}
	f.key = fmt.Sprintf("%d/%d/%d", id, info.Size(), info.ModTime().UnixNano())
	return f, nil
}

type track struct {
	ID        int    `json:"id"`
	Title     string `json:"title"`
	Language  string `json:"language"`
	Codec     string `json:"codec"`
	Default   bool   `json:"default"`
	External  bool   `json:"external"`
	Supported bool   `json:"supported"`
	file      string
}
type mediaInfo struct {
	Duration     float64 `json:"duration"`
	Video        string  `json:"video"`
	VideoTag     string  `json:"videoTag,omitempty"`
	VideoProfile string  `json:"videoProfile,omitempty"`
	VideoLevel   int     `json:"videoLevel,omitempty"`
	Audio        []track `json:"audio"`
	Subtitles    []track `json:"subtitles"`
	start        float64
}

func (m mediaInfo) audio(id int) (track, bool) {
	for _, t := range m.Audio {
		if t.ID == id {
			return t, true
		}
	}
	return track{}, false
}

func (p *playbackEngine) tracks(ctx context.Context, f sourceFile) mediaInfo {
	if old, ok := p.get(f.key).(mediaInfo); ok {
		return old
	}
	info := mediaInfo{Duration: f.duration, Audio: []track{}, Subtitles: []track{}}
	if p.tools.probe == "" {
		return info
	}
	b, err := p.command(ctx, p.aux, 12*time.Second, p.tools.probe, nil, 2<<20, "-v", "error", "-protocol_whitelist", "file", "-format_whitelist", formats,
		"-show_entries", "format=duration,start_time:stream=index,codec_type,codec_name,codec_tag_string,profile,level:stream_tags=language,title:stream_disposition=default,attached_pic", "-of", "json", f.path)
	if err != nil {
		return info
	}
	var data struct {
		Format struct {
			Duration string
			Start    string `json:"start_time"`
		}
		Streams []struct {
			Index       int
			Kind        string `json:"codec_type"`
			Name        string `json:"codec_name"`
			Tag         string `json:"codec_tag_string"`
			Profile     string
			Level       int
			Tags        struct{ Title, Language string }
			Disposition struct {
				Default int
				Picture int `json:"attached_pic"`
			}
		}
	}
	if json.Unmarshal(b, &data) != nil {
		return info
	}
	if n, err := strconv.ParseFloat(data.Format.Duration, 64); err == nil && n > 0 && !math.IsInf(n, 0) {
		info.Duration = n
	}
	info.start, _ = strconv.ParseFloat(data.Format.Start, 64)
	for _, st := range data.Streams {
		t := track{ID: st.Index, Codec: st.Name, Title: st.Tags.Title, Language: st.Tags.Language, Default: st.Disposition.Default == 1, Supported: true}
		switch st.Kind {
		case "video":
			if info.Video == "" && st.Disposition.Picture == 0 {
				info.Video = st.Name
				if st.Name == "hevc" {
					info.VideoTag, info.VideoProfile, info.VideoLevel = st.Tag, st.Profile, st.Level
				}
			}
		case "audio":
			info.Audio = append(info.Audio, t)
		case "subtitle":
			switch st.Name {
			case "ass", "ssa", "subrip", "webvtt", "mov_text", "text", "srt", "microdvd", "sami", "realtext", "ttml":
			default:
				t.Supported = false
			}
			info.Subtitles = append(info.Subtitles, t)
		}
	}
	p.put(f.key, info)
	return info
}

func (s *server) playbackInfo(w http.ResponseWriter, r *http.Request) {
	f, err := s.source(idOf(r))
	if err != nil {
		dbError(w, err)
		return
	}
	info := s.playback.tracks(r.Context(), f)
	info.Subtitles = append(append([]track{}, info.Subtitles...), externalTracks(f)...)
	caps := s.playback.capabilities()
	if !current(r).Transcode || !s.config.get().Enabled {
		caps.Encoder = ""
		caps.HEVCDecoder = ""
		caps.HEVCDecoders = nil
		caps.Remux = false
		caps.Available = nil
		caps.Probing = false
	}
	reply(w, map[string]any{"info": info, "capabilities": caps})
}

func (s *server) preview(w http.ResponseWriter, r *http.Request) {
	f, err := s.source(idOf(r))
	if err != nil {
		dbError(w, err)
		return
	}
	at, err := strconv.Atoi(r.URL.Query().Get("at"))
	if err != nil || at < 0 || at > 604800 {
		fail(w, 400, "无效的预览时间")
		return
	}
	at = at / 2 * 2
	if f.duration > 0 && float64(at) >= f.duration {
		at = max(0, int(f.duration)-1)
	}
	key := f.key + "/preview/" + strconv.Itoa(at)
	b, ok := s.playback.get(key).([]byte)
	if !ok {
		b, err = s.playback.command(r.Context(), s.playback.aux, 8*time.Second, s.tools.ffmpeg, nil, 256<<10,
			"-nostdin", "-v", "error", "-threads", "2", "-filter_threads", "1", "-ss", strconv.Itoa(at),
			"-protocol_whitelist", "file", "-format_whitelist", formats, "-i", f.path,
			"-map", "0:V:0", "-an", "-sn", "-frames:v", "1", "-vf", "scale=320:180:force_original_aspect_ratio=decrease",
			"-q:v", "5", "-c:v", "mjpeg", "-f", "image2pipe", "pipe:1")
		if err != nil || !bytes.HasPrefix(b, []byte{0xff, 0xd8}) {
			fail(w, 404, "没有可用的预览图")
			return
		}
		s.playback.put(key, b)
	}
	w.Header().Set("Content-Type", "image/jpeg")
	w.Header().Set("Cache-Control", "private, max-age=120")
	_, _ = w.Write(b)
}

func inputArgs(path string) []string {
	return []string{"-protocol_whitelist", "file", "-format_whitelist", formats, "-i", path}
}
