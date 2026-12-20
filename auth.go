package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"fmt"
	"math/big"
	"net"
	"net/http"
	"net/netip"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/skip2/go-qrcode"
)

type lan struct {
	port       string
	interfaces map[string]netip.Prefix
}

func localNetwork(port int, localOnly bool) lan {
	l := lan{strconv.Itoa(port), map[string]netip.Prefix{}}
	if localOnly {
		return l
	}
	nics, _ := net.Interfaces()
	for _, nic := range nics {
		if nic.Flags&net.FlagUp == 0 || nic.Flags&net.FlagLoopback != 0 {
			continue
		}
		addrs, _ := nic.Addrs()
		for _, a := range addrs {
			p, err := netip.ParsePrefix(a.String())
			if err == nil && p.Addr().Is4() && p.Addr().IsPrivate() {
				l.interfaces[p.Addr().String()] = p.Masked()
			}
		}
	}
	return l
}
func (l lan) urls() []string {
	out := []string{}
	for ip := range l.interfaces {
		out = append(out, "http://"+net.JoinHostPort(ip, l.port))
	}
	sort.Strings(out)
	return out
}

// Only a loopback peer using a loopback host gets host privileges. Never trust
// forwarded headers. Opening a LAN link from the PC exercises the phone flow.
func (l lan) access(r *http.Request) (host, allowed bool) {
	remote, err := netip.ParseAddrPort(r.RemoteAddr)
	if err != nil {
		return false, false
	}
	ip := remote.Addr().Unmap()
	h, port, err := net.SplitHostPort(r.Host)
	if err != nil && l.port == "80" {
		h, port = r.Host, "80"
	}
	if port != l.port {
		return false, false
	}
	if h == "127.0.0.1" || h == "localhost" {
		return ip.IsLoopback(), ip.IsLoopback()
	}
	p, ok := l.interfaces[h]
	return false, ok && (ip.IsLoopback() || (ip.IsPrivate() && p.Contains(ip)))
}

const cookieName = "lanplayer_device"

func tokenHash(s string) string { return fmt.Sprintf("%x", sha256.Sum256([]byte(s))) }
func (s *server) guard(m *http.ServeMux) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		h := w.Header()
		h.Set("X-Content-Type-Options", "nosniff")
		h.Set("Referrer-Policy", "no-referrer")
		h.Set("Cross-Origin-Resource-Policy", "same-origin")
		h.Set("Content-Security-Policy", "default-src 'self'; img-src 'self' data: blob:; media-src 'self' blob:; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; object-src 'none'")
		h.Set("Cache-Control", "private, no-store")
		host, ok := s.network.access(r)
		if !ok {
			fail(w, 403, "请通过主机显示的本机地址或局域网地址访问")
			return
		}
		if origin := r.Header.Get("Origin"); origin != "" && origin != "http://"+r.Host {
			fail(w, 403, "请求来源不正确")
			return
		}
		if r.Method != "GET" && r.Method != "HEAD" && r.Header.Get("X-LanPlayer") != "1" {
			fail(w, 403, "请求缺少验证标记")
			return
		}
		_, pattern := m.Handler(r)
		_, route, _ := strings.Cut(pattern, " ")
		if strings.HasPrefix(route, "/api/admin/") && !host {
			fail(w, 403, "仅限主机本地管理")
			return
		}
		if strings.HasPrefix(route, "/api/") {
			v := s.identify(r, host)
			if route != "/api/session" && route != "/api/pair" && v.ID == 0 {
				fail(w, 401, "请先在主机上获取配对码")
				return
			}
			if v.Device != 0 {
				s.live.seen(v.Device, r.RemoteAddr)
			}
			r = r.WithContext(context.WithValue(r.Context(), identityKey{}, v))
		}
		m.ServeHTTP(w, r)
	})
}

type pairing struct {
	mu       sync.Mutex
	code     string
	expires  time.Time
	attempts int
	user     int64
}

func (s *server) session(w http.ResponseWriter, r *http.Request) {
	host, _ := s.network.access(r)
	reply(w, map[string]any{"host": host, "authorized": current(r).ID > 0, "user": current(r), "version": version})
}

func (s *server) newCode(w http.ResponseWriter, r *http.Request) {
	var req struct{ User int64 }
	if r.ContentLength != 0 && !body(w, r, &req) {
		return
	}
	if req.User == 0 {
		req.User = 1
	}
	var enabled bool
	if err := s.db.QueryRow("SELECT enabled FROM users WHERE id=?", req.User).Scan(&enabled); err != nil || !enabled {
		fail(w, 400, "用户已停用或不存在")
		return
	}
	p := &s.pair
	p.mu.Lock()
	defer p.mu.Unlock()
	n, err := rand.Int(rand.Reader, big.NewInt(1000000))
	if err != nil {
		fail(w, 500, "无法生成配对码")
		return
	}
	p.code = fmt.Sprintf("%06d", n)
	p.expires = time.Now().Add(5 * time.Minute)
	p.attempts = 0
	p.user = req.User
	reply(w, map[string]any{"code": p.code, "ttl": 300})
}

func (p *pairing) activeCode() (string, int, int64) {
	p.mu.Lock()
	defer p.mu.Unlock()
	remaining := time.Until(p.expires)
	if p.code == "" || p.attempts >= 8 || remaining <= 0 {
		return "", 0, 0
	}
	return p.code, int(remaining/time.Second) + 1, p.user
}

func (s *server) authorize(w http.ResponseWriter, r *http.Request) {
	var req struct{ Code, Name string }
	if !body(w, r, &req) {
		return
	}
	if strings.TrimSpace(req.Name) == "" || len([]rune(req.Name)) > 40 {
		fail(w, 400, "请填写 1 到 40 个字符的设备名称")
		return
	}
	p := &s.pair
	p.mu.Lock()
	defer p.mu.Unlock()
	if p.code == "" || time.Now().After(p.expires) {
		fail(w, 400, "配对码已失效，请在主机上重新生成")
		return
	}
	if p.attempts >= 8 {
		fail(w, 429, "尝试次数过多，请在主机上重新生成配对码")
		return
	}
	if req.Code != p.code {
		p.attempts++
		fail(w, 400, "配对码不正确")
		return
	}
	raw := make([]byte, 32)
	rand.Read(raw)
	token := base64.RawURLEncoding.EncodeToString(raw)
	exp := time.Now().Add(90 * 24 * time.Hour)
	res, err := s.db.Exec("INSERT INTO devices(name,token,expires,user) SELECT ?,?,?,id FROM users WHERE id=? AND enabled", strings.TrimSpace(req.Name), tokenHash(token), exp.UnixMilli(), p.user)
	if err != nil {
		dbError(w, err)
		return
	}
	if n, _ := res.RowsAffected(); n == 0 {
		fail(w, 400, "用户不可用，请重新配对")
		return
	}
	p.code = ""
	http.SetCookie(w, &http.Cookie{Name: cookieName, Value: token, Path: "/", Expires: exp, HttpOnly: true, SameSite: http.SameSiteStrictMode})
	w.WriteHeader(204)
}

func (s *server) logout(w http.ResponseWriter, r *http.Request) {
	if c, err := r.Cookie(cookieName); err == nil {
		if _, err = s.db.Exec("DELETE FROM devices WHERE token=?", tokenHash(c.Value)); err != nil {
			dbError(w, err)
			return
		}
	}
	if v := current(r); v.Device > 0 {
		s.live.interrupt(0, v.Device, 0)
	}
	http.SetCookie(w, &http.Cookie{Name: cookieName, Path: "/", MaxAge: -1, HttpOnly: true, SameSite: http.SameSiteStrictMode})
	w.WriteHeader(204)
}

type device struct {
	User     int64    `json:"user"`
	Username string   `json:"username"`
	Enabled  bool     `json:"enabled"`
	Presence presence `json:"presence"`
	ID       int64    `json:"id"`
	Name     string   `json:"name"`
	Expires  int64    `json:"expires"`
}

func (s *server) devices(w http.ResponseWriter, r *http.Request) {
	links := []map[string]string{}
	for _, u := range s.network.urls() {
		img, err := qrcode.Encode(u, qrcode.Medium, 240)
		if err != nil {
			fail(w, 500, "无法生成二维码")
			return
		}
		links = append(links, map[string]string{"url": u, "qr": "data:image/png;base64," + base64.StdEncoding.EncodeToString(img)})
	}
	if _, err := s.db.Exec("DELETE FROM devices WHERE expires<=?", now()); err != nil {
		dbError(w, err)
		return
	}
	rows, err := s.db.Query("SELECT d.id,d.name,d.expires,d.user,u.name,u.enabled FROM devices d JOIN users u ON d.user=u.id ORDER BY d.id DESC")
	if err != nil {
		dbError(w, err)
		return
	}
	defer rows.Close()
	list := []device{}
	for rows.Next() {
		var d device
		if err = rows.Scan(&d.ID, &d.Name, &d.Expires, &d.User, &d.Username, &d.Enabled); err != nil {
			dbError(w, err)
			return
		}
		d.Presence = s.live.snapshot(d.ID)
		list = append(list, d)
	}
	if err = rows.Err(); err != nil {
		dbError(w, err)
		return
	}
	code, ttl, user := s.pair.activeCode()
	reply(w, map[string]any{"links": links, "devices": list, "code": code, "ttl": ttl, "user": user})
}

func (s *server) revoke(w http.ResponseWriter, r *http.Request) {
	if _, err := s.db.Exec("DELETE FROM devices WHERE id=?", idOf(r)); err != nil {
		dbError(w, err)
		return
	}
	if idOf(r) > 0 {
		s.live.interrupt(0, idOf(r), 0)
	}
	w.WriteHeader(204)
}
