package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"slices"
	"strconv"
	"sync"
	"sync/atomic"
	"time"
)

type preferences struct {
	Port            int      `json:"port"`
	Enabled         bool     `json:"enabled"`
	Encoder         string   `json:"encoder"`
	HEVCDecoder     string   `json:"hevcDecoder"`
	Parallel        int      `json:"parallel"`
	LoginRequired   bool     `json:"loginRequired"`
	ExternalEnabled bool     `json:"externalEnabled"`
	ExternalURLs    []string `json:"externalUrls"`
}
type serviceConfig struct {
	sync.RWMutex
	value    preferences
	external []externalOrigin
}

func (c *serviceConfig) get() preferences {
	c.RLock()
	defer c.RUnlock()
	opt := c.value
	if opt.ExternalURLs == nil {
		opt.ExternalURLs = []string{}
	} else {
		opt.ExternalURLs = slices.Clone(opt.ExternalURLs)
	}
	return opt
}
func (c *serviceConfig) externalSnapshot() (bool, []externalOrigin) {
	c.RLock()
	defer c.RUnlock()
	if !c.value.ExternalEnabled || len(c.external) == 0 {
		return false, nil
	}
	return true, c.external
}
func (c *serviceConfig) externalURLs() []string {
	c.RLock()
	defer c.RUnlock()
	if !c.value.ExternalEnabled || len(c.value.ExternalURLs) == 0 {
		return nil
	}
	return slices.Clone(c.value.ExternalURLs)
}
func (c *serviceConfig) load(s *server) {
	port, _ := strconv.Atoi(s.network.port)
	opt := preferences{Port: port, Enabled: true, Encoder: "auto", HEVCDecoder: "auto", Parallel: 2, LoginRequired: true, ExternalURLs: []string{}}
	var raw string
	if s.db.QueryRow("SELECT value FROM settings WHERE key='service'").Scan(&raw) == nil {
		saved := opt
		if json.Unmarshal([]byte(raw), &saved) == nil && saved.Port > 0 && saved.Port <= 65535 && saved.Parallel >= 1 && saved.Parallel <= 6 {
			opt = saved
		}
	}
	if _, normalized, err := parseExternalURLs(opt.ExternalURLs); err == nil {
		opt.ExternalURLs = normalized
		if len(normalized) == 0 {
			opt.ExternalEnabled = false
		}
	} else {
		opt.ExternalEnabled = false
		opt.ExternalURLs = []string{}
	}
	c.set(s, opt)
}
func (c *serviceConfig) set(s *server, opt preferences) {
	parsed, normalized, err := parseExternalURLs(opt.ExternalURLs)
	if err != nil {
		parsed = nil
		normalized = []string{}
		opt.ExternalEnabled = false
	}
	opt.ExternalURLs = normalized
	if len(parsed) == 0 {
		opt.ExternalEnabled = false
	}
	c.Lock()
	defer c.Unlock()
	c.value = opt
	c.external = parsed
	p := s.playback
	p.mu.Lock()
	defer p.mu.Unlock()
	if cap(p.workers) != opt.Parallel {
		p.workers = make(chan struct{}, opt.Parallel)
	}
	p.preferred = opt.Encoder
	p.preferredHEVC = opt.HEVCDecoder
}
func savedPort(data string) int {
	path := filepath.Join(data, "lanplayer.db")
	if _, err := os.Stat(path); err != nil {
		return 8098
	}
	db, err := sql.Open("sqlite", path)
	if err != nil {
		return 8098
	}
	defer db.Close()
	var raw string
	var pref preferences
	if db.QueryRow("SELECT value FROM settings WHERE key='service'").Scan(&raw) == nil && json.Unmarshal([]byte(raw), &pref) == nil && pref.Port > 0 && pref.Port <= 65535 {
		return pref.Port
	}
	return 8098
}
func (s *server) configure(w http.ResponseWriter, r *http.Request) {
	opt := s.config.get()
	if !body(w, r, &opt) {
		return
	}
	if opt.Port < 1 || opt.Port > 65535 || opt.Parallel < 1 || opt.Parallel > 6 {
		fail(w, 400, "端口或并发数超出范围")
		return
	}
	caps := s.playback.capabilities()
	if opt.Encoder != "auto" && !slices.Contains(caps.Available, opt.Encoder) {
		fail(w, 400, "编码器不可用，请选择自动")
		return
	}
	if opt.HEVCDecoder == "" {
		opt.HEVCDecoder = "auto"
	}
	if opt.HEVCDecoder != "auto" && !slices.Contains(caps.HEVCDecoders, opt.HEVCDecoder) {
		fail(w, 400, "HEVC 解码器不可用，请选择自动")
		return
	}
	_, normalized, err := parseExternalURLs(opt.ExternalURLs)
	if err != nil {
		fail(w, 400, err.Error())
		return
	}
	opt.ExternalURLs = normalized
	if opt.ExternalEnabled && len(opt.ExternalURLs) == 0 {
		fail(w, 400, "请至少填写一个外部访问网址")
		return
	}
	if strconv.Itoa(opt.Port) != s.network.port {
		l, err := listenTCP(opt.Port, s.desktop != nil && s.desktop.local)
		if err != nil {
			fail(w, 409, "此端口暂不可用，请更换端口")
			return
		}
		l.Close()
	}
	b, _ := json.Marshal(opt)
	if _, err := s.db.Exec("INSERT OR REPLACE INTO settings VALUES('service',?)", string(b)); err != nil {
		dbError(w, err)
		return
	}
	s.config.set(s, opt)
	if opt.LoginRequired {
		s.live.interruptGuests()
	}
	reply(w, opt)
}

type desktopService struct {
	exe, data, url       string
	local, noTray, quiet bool
	cancel               context.CancelFunc
	restarting           atomic.Bool
	tray                 atomic.Bool
}

func (d *desktopService) args(background bool) []string {
	args := []string{"-data", d.data}
	if d.local {
		args = append(args, "-local-only")
	}
	if d.noTray {
		args = append(args, "-no-tray")
	}
	if background {
		args = append(args, "-no-open")
	}
	return args
}
func (d *desktopService) requestRestart() {
	d.restarting.Store(true)
	d.cancel()
}
func (s *server) restart(w http.ResponseWriter, r *http.Request) {
	if s.desktop == nil {
		fail(w, 400, "无法从当前环境重启")
		return
	}
	reply(w, map[string]any{"port": s.config.get().Port})
	time.AfterFunc(450*time.Millisecond, s.desktop.requestRestart)
}
func (s *server) startup(w http.ResponseWriter, r *http.Request) {
	var in struct{ Enabled bool }
	if !body(w, r, &in) {
		return
	}
	if s.desktop == nil || runtime.GOOS != "windows" {
		fail(w, 400, "当前环境不支持开机自启")
		return
	}
	if err := s.desktop.setStartup(in.Enabled); err != nil {
		fail(w, 500, "开机自启设置失败，请检查当前用户的注册表权限")
		return
	}
	reply(w, map[string]bool{"enabled": s.desktop.startupEnabled()})
}

func (s *server) overview(w http.ResponseWriter, r *http.Request) {
	var videos, users, devices, totalBytes, posterBytes int64
	err := s.db.QueryRow(`SELECT count(*),coalesce(sum(size),0),(SELECT count(*) FROM users),
 (SELECT count(*) FROM devices WHERE expires>?),(SELECT coalesce(sum(length(image)),0) FROM posters) FROM videos`, now()).Scan(&videos, &totalBytes, &users, &devices, &posterBytes)
	if err != nil {
		dbError(w, err)
		return
	}
	var coverSize int64
	files, _ := os.ReadDir(filepath.Join(s.data, "covers"))
	for _, file := range files {
		if file.Type().IsRegular() {
			if info, e := file.Info(); e == nil {
				coverSize += info.Size()
			}
		}
	}
	p := s.playback
	p.mu.Lock()
	entries := len(p.cache)
	tasks := make([]job, 0, len(p.jobs))
	for _, j := range p.jobs {
		tasks = append(tasks, j)
	}
	p.mu.Unlock()
	desktop := s.desktop != nil && runtime.GOOS == "windows"
	reply(w, map[string]any{"started": s.started, "port": s.network.port, "config": s.config.get(), "videoCount": videos,
		"users": users, "devices": devices, "totalBytes": totalBytes, "posterBytes": posterBytes, "coverBytes": coverSize, "cacheEntries": entries, "jobs": tasks,
		"playback": p.capabilities(), "startup": desktop && s.desktop.startupEnabled(), "windows": desktop, "tray": desktop && s.desktop.tray.Load()})
}

func (s *server) clearCache(w http.ResponseWriter, r *http.Request) {
	var req struct{ Covers bool }
	if !body(w, r, &req) {
		return
	}
	s.playback.mu.Lock()
	clear(s.playback.cache)
	s.playback.mu.Unlock()
	if req.Covers {
		if s.scan.state().Running {
			fail(w, 409, "扫描结束后才能重建封面")
			return
		}
		// Only invalidate the generated screenshots; manual posters are stored separately.
		if _, err := s.db.Exec("UPDATE videos SET cover=0,inspected=inspected & ~2"); err != nil {
			dbError(w, err)
			return
		}
		s.scan.request()
	}
	w.WriteHeader(204)
}

type job struct {
	Video   int64  `json:"video"`
	User    string `json:"user"`
	Quality string `json:"quality"`
	Segment int    `json:"segment"`
	Started int64  `json:"started"`
}

func (p *playbackEngine) addJob(j job) func() {
	p.mu.Lock()
	if p.jobs == nil {
		p.jobs = make(map[*job]job)
	}
	p.jobs[&j] = j
	p.mu.Unlock()
	return func() { p.mu.Lock(); delete(p.jobs, &j); p.mu.Unlock() }
}
