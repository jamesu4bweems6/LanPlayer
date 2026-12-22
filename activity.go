package main

import (
	"context"
	"net"
	"net/http"
	"sync"
	"time"
)

type presence struct {
	IP         string  `json:"ip"`
	Seen       int64   `json:"seen"`
	Online     bool    `json:"online"`
	Title      string  `json:"title,omitempty"`
	Position   float64 `json:"position,omitempty"`
	Duration   float64 `json:"duration,omitempty"`
	Mode       string  `json:"mode,omitempty"`
	Paused     bool    `json:"paused"`
	Rate       int64   `json:"rate"`
	activity   int64
	user       int64
	library    int64
	bytes      [6]int64
	lastSecond int64
}
type connection struct {
	user, device, library int64
	cancel                context.CancelFunc
}
type attempt struct {
	started time.Time
	count   int
}
type liveState struct {
	mu           sync.Mutex
	devices      map[int64]*presence
	streams      map[*connection]bool
	attempts     map[[2]int64]attempt
	authAttempts map[string]attempt
}

func (l *liveState) device(id int64) *presence {
	if l.devices == nil {
		l.devices = make(map[int64]*presence)
	}
	d := l.devices[id]
	if d == nil {
		d = &presence{}
		l.devices[id] = d
	}
	return d
}
func (l *liveState) seen(id int64, addr string) {
	ip := addr
	if host, _, err := net.SplitHostPort(addr); err == nil {
		ip = host
	}
	l.mu.Lock()
	defer l.mu.Unlock()
	d := l.device(id)
	d.Seen = now()
	d.IP = ip
}
func (l *liveState) register(v viewer, library int64, cancel context.CancelFunc) func() {
	c := &connection{v.ID, v.Device, library, cancel}
	l.mu.Lock()
	if l.streams == nil {
		l.streams = make(map[*connection]bool)
	}
	l.streams[c] = true
	l.mu.Unlock()
	return func() {
		cancel()
		l.mu.Lock()
		delete(l.streams, c)
		l.mu.Unlock()
	}
}
func (l *liveState) interrupt(user, device, library int64) {
	l.mu.Lock()
	defer l.mu.Unlock()
	for c := range l.streams {
		if (user == 0 || user == c.user) && (device == 0 || device == c.device) && (library == 0 || library == c.library) {
			c.cancel()
		}
	}
	for id, d := range l.devices {
		if (user == 0 || user == d.user) && (device == 0 || device == id) && (library == 0 || library == d.library) {
			delete(l.devices, id)
		}
	}
}
func (l *liveState) interruptGuests() {
	l.mu.Lock()
	defer l.mu.Unlock()
	for c := range l.streams {
		if c.user == 0 {
			c.cancel()
		}
	}
	delete(l.devices, 0)
}

// Bound password derivations per peer, including account registrations.
func (l *liveState) allowAuth(ip string) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.authAttempts == nil {
		l.authAttempts = make(map[string]attempt)
	}
	for addr, a := range l.authAttempts {
		if time.Since(a.started) >= time.Minute {
			delete(l.authAttempts, addr)
		}
	}
	a := l.authAttempts[ip]
	if a.count == 0 {
		a.started = time.Now()
	}
	a.count++
	l.authAttempts[ip] = a
	return a.count <= 15
}

func (l *liveState) pinAttempt(device, lib int64, clear bool) bool {
	key := [2]int64{device, lib}
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.attempts == nil {
		l.attempts = make(map[[2]int64]attempt)
	}
	if clear {
		delete(l.attempts, key)
		return true
	}
	a := l.attempts[key]
	if time.Since(a.started) >= time.Minute {
		a = attempt{started: time.Now()}
	}
	a.count++
	l.attempts[key] = a
	return a.count <= 6
}

func (d *presence) roll(sec int64) {
	for n := max(d.lastSecond+1, sec-5); n <= sec; n++ {
		d.bytes[n%6] = 0
	}
	d.lastSecond = sec
}
func (l *liveState) snapshot(id int64) presence {
	l.mu.Lock()
	defer l.mu.Unlock()
	d := l.device(id)
	sec := time.Now().Unix()
	d.roll(sec)
	out := *d
	out.Online = now()-d.Seen < 35000
	for i := int64(1); i <= 5; i++ {
		out.Rate += out.bytes[(sec-i)%6]
	}
	out.Rate /= 5
	if now()-d.activity > 25000 {
		out.Title = ""
		out.Mode = ""
		out.Position = 0
		out.Duration = 0
		out.Paused = false
	}
	return out
}

type meterWriter struct {
	http.ResponseWriter
	ctx    context.Context
	live   *liveState
	device int64
}

func (w *meterWriter) Unwrap() http.ResponseWriter { return w.ResponseWriter }
func (w *meterWriter) Write(p []byte) (int, error) {
	if w.ctx.Err() != nil {
		return 0, w.ctx.Err()
	}
	n, err := w.ResponseWriter.Write(p)
	if n > 0 {
		w.live.mu.Lock()
		d := w.live.device(w.device)
		sec := time.Now().Unix()
		d.roll(sec)
		d.bytes[sec%6] += int64(n)
		w.live.mu.Unlock()
	}
	return n, err
}

func (s *server) activity(w http.ResponseWriter, r *http.Request) {
	var data struct {
		Position, Duration float64
		Paused             bool
		Mode               string
	}
	if !body(w, r, &data) {
		return
	}
	if data.Position < 0 || data.Duration <= 0 || data.Position > data.Duration+1 || len(data.Mode) > 60 {
		fail(w, 400, "播放状态无效")
		return
	}
	var title string
	var lib int64
	err := s.db.QueryRow("SELECT coalesce(nullif(m.title,''),v.title),v.library FROM videos v LEFT JOIN metadata m ON m.video=v.id WHERE v.id=?", idOf(r)).Scan(&title, &lib)
	if err != nil {
		dbError(w, err)
		return
	}
	v := current(r)
	s.live.mu.Lock()
	d := s.live.device(v.Device)
	d.Title = title
	d.Position = data.Position
	d.Duration = data.Duration
	d.Paused = data.Paused
	d.Mode = data.Mode
	d.activity = now()
	d.Seen = d.activity
	d.user = v.ID
	d.library = lib
	s.live.mu.Unlock()
	w.WriteHeader(204)
}
func (s *server) idle(w http.ResponseWriter, r *http.Request) {
	s.live.mu.Lock()
	s.live.device(current(r).Device).activity = 0
	s.live.mu.Unlock()
	w.WriteHeader(204)
}
