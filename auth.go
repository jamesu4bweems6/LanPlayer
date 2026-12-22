package main

import (
	"context"
	"crypto/pbkdf2"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"database/sql"
	"encoding/base64"
	"errors"
	"fmt"
	"net"
	"net/http"
	"net/netip"
	"sort"
	"strconv"
	"strings"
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

// Check both the peer and Host header. Loopback is only special during an
// upgrade, when the local owner must set a password on the original profile.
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
	if h == "127.0.0.1" || h == "localhost" || h == "::1" {
		return ip.IsLoopback(), ip.IsLoopback()
	}
	p, ok := l.interfaces[h]
	return false, ok && (ip.IsLoopback() || (ip.IsPrivate() && p.Contains(ip)))
}

const sessionCookie = "lanplayer_session"

func tokenHash(s string) string { return fmt.Sprintf("%x", sha256.Sum256([]byte(s))) }

func (s *server) guard(m *http.ServeMux) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		h := w.Header()
		h.Set("X-Content-Type-Options", "nosniff")
		h.Set("Referrer-Policy", "no-referrer")
		h.Set("Cross-Origin-Resource-Policy", "same-origin")
		h.Set("Content-Security-Policy", "default-src 'self'; img-src 'self' data: blob:; media-src 'self' blob:; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'; object-src 'none'")
		h.Set("Cache-Control", "private, no-store")
		acc := s.inspectRequest(r)
		if !acc.allowed {
			if acc.extEnabled {
				fail(w, 403, "请通过本机地址、局域网地址或已配置的外部网址访问")
			} else {
				fail(w, 403, "请通过主机显示的本机地址或局域网地址访问")
			}
			return
		}
		if origin := r.Header.Get("Origin"); origin != "" && !s.allowOrigin(r, &acc, origin) {
			fail(w, 403, "请求来源不正确")
			return
		}
		if r.Method != "GET" && r.Method != "HEAD" && r.Header.Get("X-LanPlayer") != "1" {
			fail(w, 403, "请求缺少验证标记")
			return
		}
		r = withAccess(r, acc)
		_, pattern := m.Handler(r)
		_, route, _ := strings.Cut(pattern, " ")
		if strings.HasPrefix(route, "/api/") {
			v, err := s.identify(r)
			if err != nil {
				dbError(w, err)
				return
			}
			switch route {
			case "/api/session", "/api/register", "/api/login", "/api/logout":
			default:
				if v.ID == 0 && s.config.get().LoginRequired {
					fail(w, 401, "请先登录")
					return
				}
				if strings.HasPrefix(route, "/api/admin/") && !v.Admin {
					fail(w, 403, "仅限管理员访问")
					return
				}
			}
			if v.Device != 0 {
				s.live.seen(v.Device, acc.clientIP)
			}
			r = r.WithContext(context.WithValue(r.Context(), identityKey{}, v))
		}
		m.ServeHTTP(w, r)
	})
}

// A previous installation has a local owner profile but no credentials.
// Only the person on the original host may claim that profile.
type setupState struct {
	Registered bool
	LocalSetup bool
}

func setup(q interface{ QueryRow(string, ...any) *sql.Row }) (setupState, error) {
	var state setupState
	var owner bool
	err := q.QueryRow("SELECT EXISTS(SELECT 1 FROM users WHERE admin), EXISTS(SELECT 1 FROM users WHERE id=1)").Scan(&state.Registered, &owner)
	state.LocalSetup = owner && !state.Registered
	return state, err
}

func (s *server) session(w http.ResponseWriter, r *http.Request) {
	state, err := setup(s.db)
	if err != nil {
		dbError(w, err)
		return
	}
	host := reqAccess(r).host
	v := current(r)
	required := s.config.get().LoginRequired
	reply(w, map[string]any{"authorized": v.ID != 0 || !required, "authenticated": v.ID != 0, "loginRequired": required,
		"registered": state.Registered, "localSetup": state.LocalSetup, "host": host, "user": v, "version": version})
}

type credentials struct {
	Username string `json:"username"`
	Password string `json:"password"`
}

const passwordHint = "密码需要 8 到 128 个字符"

func validName(name string) bool {
	return name != "" && len([]rune(name)) <= 32 && !strings.ContainsAny(name, "\x00\r\n")
}
func validPassword(password string) bool {
	n := len([]rune(password))
	return n >= 8 && n <= 128 && strings.TrimSpace(password) != ""
}

func derivePassword(password string, salt []byte) []byte {
	hash, err := pbkdf2.Key(sha256.New, password, salt, 600000, 32)
	if err != nil {
		panic(err)
	}
	return hash
}
func newPassword(password string) ([]byte, []byte) {
	salt := make([]byte, 16)
	rand.Read(salt)
	return salt, derivePassword(password, salt)
}

func (s *server) readCredentials(w http.ResponseWriter, r *http.Request) (credentials, bool) {
	var in credentials
	if !body(w, r, &in) {
		return in, false
	}
	in.Username = strings.TrimSpace(in.Username)
	if !validName(in.Username) {
		fail(w, 400, "请输入 1 到 32 个字符的用户名")
		return in, false
	}
	if !validPassword(in.Password) {
		fail(w, 400, passwordHint)
		return in, false
	}
	ip := reqAccess(r).clientIP
	if ip == "" {
		ip, _, _ = net.SplitHostPort(r.RemoteAddr)
	}
	if !s.live.allowAuth(ip) {
		fail(w, 429, "尝试次数过多，请一分钟后再试")
		return in, false
	}
	return in, true
}

func (s *server) register(w http.ResponseWriter, r *http.Request) {
	in, ok := s.readCredentials(w, r)
	if !ok {
		return
	}
	salt, hash := newPassword(in.Password)
	// One transaction on our single SQLite connection elects the first admin,
	// creates their session and preserves the previous owner's history on upgrade.
	tx, err := s.db.Begin()
	if err != nil {
		dbError(w, err)
		return
	}
	defer tx.Rollback()
	state, err := setup(tx)
	if err != nil {
		dbError(w, err)
		return
	}
	var id int64
	if state.LocalSetup {
		if !reqAccess(r).host {
			fail(w, 403, "请先在主机上为原有账户设置管理员密码")
			return
		}
		id = 1
		_, err = tx.Exec(`UPDATE users SET name=?,password_salt=?,password_hash=?,admin=1,enabled=1,unrestricted=1,transcode=1 WHERE id=1`, in.Username, salt, hash)
	} else {
		var result sql.Result
		admin := !state.Registered
		result, err = tx.Exec(`INSERT INTO users(name,password_salt,password_hash,admin,enabled,unrestricted,transcode)
			VALUES(?,?,?,?,1,?,1)`, in.Username, salt, hash, admin, admin)
		if err == nil {
			id, err = result.LastInsertId()
		}
	}
	if err != nil {
		fail(w, 409, "用户名已被使用，请换一个")
		return
	}
	s.startSession(w, r, tx, id, hash)
}

func (s *server) login(w http.ResponseWriter, r *http.Request) {
	in, ok := s.readCredentials(w, r)
	if !ok {
		return
	}
	var id int64
	var salt, hash []byte
	err := s.db.QueryRow("SELECT id,password_salt,password_hash FROM users WHERE name=? AND enabled", in.Username).Scan(&id, &salt, &hash)
	if err != nil && !errors.Is(err, sql.ErrNoRows) {
		dbError(w, err)
		return
	}
	// Do the same work for names that are missing, disabled or awaiting a password.
	if len(salt) == 0 {
		salt = make([]byte, 16)
	}
	if subtle.ConstantTimeCompare(derivePassword(in.Password, salt), hash) != 1 {
		fail(w, 401, "用户名或密码不正确")
		return
	}
	tx, err := s.db.Begin()
	if err != nil {
		dbError(w, err)
		return
	}
	defer tx.Rollback()
	s.startSession(w, r, tx, id, hash)
}

func (s *server) startSession(w http.ResponseWriter, r *http.Request, tx *sql.Tx, user int64, hash []byte) {
	raw := make([]byte, 32)
	rand.Read(raw)
	token := base64.RawURLEncoding.EncodeToString(raw)
	exp := time.Now().Add(90 * 24 * time.Hour)
	label := "浏览器"
	for _, platform := range []string{"Android", "iPhone", "iPad", "Windows", "Macintosh", "Linux"} {
		if strings.Contains(r.UserAgent(), platform) {
			label = platform
			break
		}
	}
	old := current(r).Device
	if _, err := tx.Exec("DELETE FROM devices WHERE id=? OR expires<=?", old, now()); err != nil {
		dbError(w, err)
		return
	}
	// Recheck credentials in case an admin reset the password during verification.
	res, err := tx.Exec(`INSERT INTO devices(name,token,expires,user)
		SELECT ?,?,?,id FROM users WHERE id=? AND enabled AND password_hash=?`, label, tokenHash(token), exp.UnixMilli(), user, hash)
	if err != nil {
		dbError(w, err)
		return
	}
	if n, _ := res.RowsAffected(); n == 0 {
		fail(w, 401, "账户已变更，请重新登录")
		return
	}
	if err = tx.Commit(); err != nil {
		dbError(w, err)
		return
	}
	if old != 0 {
		s.live.interrupt(0, old, 0)
	}
	http.SetCookie(w, &http.Cookie{Name: sessionCookie, Value: token, Path: "/", Expires: exp, HttpOnly: true, Secure: reqAccess(r).https, SameSite: http.SameSiteStrictMode})
	w.WriteHeader(http.StatusNoContent)
}

func (s *server) logout(w http.ResponseWriter, r *http.Request) {
	if id := current(r).Device; id != 0 {
		if _, err := s.db.Exec("DELETE FROM devices WHERE id=?", id); err != nil {
			dbError(w, err)
			return
		}
		s.live.interrupt(0, id, 0)
	}
	http.SetCookie(w, &http.Cookie{Name: sessionCookie, Path: "/", MaxAge: -1, HttpOnly: true, Secure: reqAccess(r).https, SameSite: http.SameSiteStrictMode})
	w.WriteHeader(http.StatusNoContent)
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

func (s *server) links(w http.ResponseWriter, r *http.Request) {
	links := []map[string]string{}
	add := func(kind string, urls []string) bool {
		for _, u := range urls {
			img, err := qrcode.Encode(u, qrcode.Medium, 240)
			if err != nil {
				fail(w, 500, "无法生成二维码")
				return false
			}
			links = append(links, map[string]string{"url": u, "qr": "data:image/png;base64," + base64.StdEncoding.EncodeToString(img), "kind": kind})
		}
		return true
	}
	if !add("lan", s.network.urls()) || !add("external", s.config.externalURLs()) {
		return
	}
	reply(w, links)
}

func (s *server) sessions(w http.ResponseWriter, r *http.Request) {
	rows, err := s.db.Query("SELECT d.id,d.name,d.expires,d.user,u.name,u.enabled FROM devices d JOIN users u ON d.user=u.id WHERE d.expires>? ORDER BY d.id DESC", now())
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
	reply(w, list)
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
