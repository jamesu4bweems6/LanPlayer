package main

import (
	"context"
	"encoding/json"
	"io/fs"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"testing/fstest"
	"time"
)

func openTestServer(t *testing.T, data string) *server {
	t.Helper()
	ui := fstest.MapFS{"index.html": &fstest.MapFile{Data: []byte("lanplayer")}}
	s, err := newServer(context.Background(), data, t.TempDir(), 8098, true, ui)
	if err != nil {
		t.Fatal(err)
	}
	s.network.interfaces["192.168.3.10"] = netip.MustParsePrefix("192.168.3.0/24")
	return s
}

func waitScan(t *testing.T, s *server) {
	t.Helper()
	deadline := time.Now().Add(20 * time.Second)
	for s.scan.state().Running {
		if time.Now().After(deadline) {
			t.Fatalf("scan timeout: %+v", s.scan.state())
		}
		time.Sleep(20 * time.Millisecond)
	}
}

type client struct {
	t          *testing.T
	handler    http.Handler
	host, addr string
	cookie     *http.Cookie
}

func (c client) call(status int, method, path string, input any, extra ...string) *httptest.ResponseRecorder {
	c.t.Helper()
	data, err := json.Marshal(input)
	if err != nil {
		c.t.Fatal(err)
	}
	r := httptest.NewRequest(method, "http://"+c.host+path, strings.NewReader(string(data)))
	r.RemoteAddr = c.addr
	r.Header.Set("X-LanPlayer", "1")
	if c.cookie != nil {
		r.AddCookie(c.cookie)
	}
	for i := 0; i < len(extra); i += 2 {
		r.Header.Set(extra[i], extra[i+1])
	}
	out := httptest.NewRecorder()
	c.handler.ServeHTTP(out, r)
	if out.Code != status {
		c.t.Fatalf("%s %s: expected %d, got %d %s", method, path, status, out.Code, out.Body.String())
	}
	return out
}
func decode[T any](t *testing.T, res *httptest.ResponseRecorder) T {
	t.Helper()
	var dest T
	if err := json.Unmarshal(res.Body.Bytes(), &dest); err != nil {
		t.Fatal(err)
	}
	return dest
}
func clients(t *testing.T, s *server) (client, client) {
	h := s.handler()
	return client{t, h, "127.0.0.1:8098", "127.0.0.1:52100", nil}, client{t, h, "192.168.3.10:8098", "192.168.3.41:50002", nil}
}

const testPassword = "film-pass-123"

func (c client) signIn(action, name, password string) client {
	c.t.Helper()
	res := c.call(204, "POST", "/api/"+action, credentials{Username: name, Password: password})
	cookies := res.Result().Cookies()
	if len(cookies) != 1 || cookies[0].Name != sessionCookie || !cookies[0].HttpOnly || cookies[0].SameSite != http.SameSiteStrictMode {
		c.t.Fatal("expected one protected login cookie")
	}
	c.cookie = cookies[0]
	return c
}

func registeredClients(t *testing.T, s *server) (client, client) {
	t.Helper()
	host, phone := clients(t, s)
	return host.signIn("register", "owner", testPassword), phone
}

func TestAccessControl(t *testing.T) {
	s := openTestServer(t, t.TempDir())
	defer s.close()
	host, phone := clients(t, s)
	phone.call(200, "GET", "/", nil)
	phone.call(401, "GET", "/api/videos/2/stream", nil)
	phone.call(401, "GET", "/api/videos/2/cover", nil)
	phone.call(401, "GET", "/api/admin/status", nil, "X-Forwarded-For", "127.0.0.1")
	phone.call(401, "GET", "/api/%61dmin/folders", nil)
	host.call(403, "POST", "/api/admin/scan", nil, "Origin", "http://unrelated.test")
	host.call(403, "POST", "/api/admin/scan", nil, "X-LanPlayer", "")
	bad := phone
	bad.host = host.host
	bad.call(403, "GET", "/api/admin/folders", nil)
	bad = phone
	bad.addr = "192.168.4.1:1234"
	bad.call(403, "GET", "/api/session", nil)
	host.call(401, "GET", "/api/admin/users", nil)
	host.call(401, "GET", "/api/home", nil)
	phone.call(404, "POST", "/api/pair", nil)
	host.call(404, "POST", "/api/admin/code", nil)
	phone = phone.signIn("register", "owner", testPassword)
	phone.call(200, "GET", "/api/admin/status", nil)
	host = host.signIn("register", "member", testPassword)
	host.call(200, "GET", "/api/home", nil)
	host.call(403, "GET", "/api/admin/sessions", nil)
	host.call(403, "GET", "/api/%61dmin/folders", nil)
	host.call(403, "PUT", "/api/admin/config", map[string]bool{"loginRequired": false})
	sessions := decode[[]device](t, phone.call(200, "GET", "/api/admin/sessions", nil))
	if len(sessions) != 2 || sessions[0].Username != "member" {
		t.Fatal(sessions)
	}
	phone.call(204, "DELETE", "/api/admin/sessions/"+strconv.FormatInt(sessions[0].ID, 10), nil)
	host.call(401, "GET", "/api/home", nil)
	host = host.signIn("login", "OWNER", testPassword)
	host.call(200, "GET", "/api/admin/status", nil)
	host.call(204, "POST", "/api/logout", nil)
	host.call(401, "GET", "/api/home", nil)
	phone.call(200, "GET", "/api/admin/status", nil)
}

func TestLibraryStreamAndResume(t *testing.T) {
	data, root := t.TempDir(), t.TempDir()
	folder := filepath.Join(root, "旅行%", "第一站")
	if err := os.MkdirAll(folder, 0700); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(folder, "示例.mp4")
	if err := os.WriteFile(path, []byte("0123456789"), 0600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(root, "note.txt"), []byte("ignored"), 0600); err != nil {
		t.Fatal(err)
	}
	s := openTestServer(t, data)
	defer func() { s.close() }()
	host, _ := registeredClients(t, s)
	lib := library{Name: "家庭录像", Kind: "video", Root: root}
	host.call(200, "POST", "/api/admin/libraries", lib)
	host.call(409, "POST", "/api/admin/libraries", lib)
	waitScan(t, s)
	res := host.call(200, "GET", "/api/home", nil)
	if strings.Contains(res.Body.String(), "root") {
		t.Fatal("root exposed")
	}
	out := decode[struct{ Latest map[int][]video }](t, res)
	if len(out.Latest[1]) != 1 {
		t.Fatalf("unexpected index: %+v", out)
	}
	list := decode[struct{ Folders []folderJSON }](t, host.call(200, "GET", "/api/videos?lib=1&folder=", nil))
	if len(list.Folders) != 1 || list.Folders[0].Name != "旅行%" {
		t.Fatal(list)
	}
	list = decode[struct{ Folders []folderJSON }](t, host.call(200, "GET", "/api/videos?lib=1&folder=旅行%25", nil))
	if len(list.Folders) != 1 || list.Folders[0].Name != "第一站" {
		t.Fatal(list)
	}
	search := decode[struct{ Items []video }](t, host.call(200, "GET", "/api/videos?q=示例", nil))
	if len(search.Items) != 1 {
		t.Fatal(search)
	}
	url := "/api/videos/" + strconv.FormatInt(search.Items[0].ID, 10)
	host.call(200, "GET", url, nil)
	part := host.call(206, "GET", url+"/stream", nil, "Range", "bytes=3-6")
	if part.Body.String() != "3456" || part.Header().Get("Content-Range") != "bytes 3-6/10" {
		t.Fatal(part)
	}
	host.call(416, "GET", url+"/stream", nil, "Range", "bytes=200-")
	host.call(400, "POST", url+"/progress", map[string]int{"position": 101, "duration": 10})
	host.call(204, "POST", url+"/progress", map[string]int{"position": 35, "duration": 100})
	s.close()
	s = openTestServer(t, data)
	waitScan(t, s)
	host.handler = s.handler()
	home := decode[struct{ Continue []video }](t, host.call(200, "GET", "/api/home", nil))
	if len(home.Continue) != 1 || home.Continue[0].Position != 35 {
		t.Fatal(home)
	}
	host.call(204, "POST", url+"/progress", map[string]any{"duration": 100, "ended": true})
	hist := decode[struct{ Items []video }](t, host.call(200, "GET", "/api/videos?filter=history", nil))
	if len(hist.Items) != 1 || !hist.Items[0].Ended {
		t.Fatal(hist)
	}
	host.call(204, "DELETE", url+"/progress", nil)
	host.call(204, "DELETE", "/api/admin/libraries/1", nil)
	waitScan(t, s)
	host.call(404, "GET", url+"/stream", nil)
	if b, err := os.ReadFile(path); err != nil || string(b) != "0123456789" {
		t.Fatal("original changed")
	}
}

type folderJSON = folder

func TestAutomaticScan(t *testing.T) {
	root := t.TempDir()
	s := openTestServer(t, t.TempDir())
	defer s.close()
	host, _ := registeredClients(t, s)
	host.call(200, "POST", "/api/admin/libraries", library{Name: "自动扫描", Kind: "movie", Root: root})
	waitScan(t, s)
	if s.scan.watcher == nil {
		t.Skip("no filesystem watcher")
	}
	check := func(n int) {
		t.Helper()
		until := time.Now().Add(9 * time.Second)
		for time.Now().Before(until) {
			libs, err := s.listLibraries(false)
			if err == nil && len(libs) == 1 && libs[0].Count == n && !s.scan.state().Running {
				return
			}
			time.Sleep(75 * time.Millisecond)
		}
		t.Fatalf("expected %d videos after directory change", n)
	}
	path := filepath.Join(root, "test.mp4")
	if err := os.WriteFile(path, []byte("temporary fixture"), 0600); err != nil {
		t.Fatal(err)
	}
	check(1)
	if err := os.Remove(path); err != nil {
		t.Fatal(err)
	}
	check(0)
}

func TestMediaTools(t *testing.T) {
	tools := findTools(t.TempDir())
	if tools.mask() != 3 {
		t.Skip("FFmpeg and FFprobe are optional")
	}
	root := t.TempDir()
	path := filepath.Join(root, "样片.mp4")
	args := []string{"-nostdin", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=size=320x180:rate=12", "-t", "2", "-c:v", "mpeg4", path}
	if b, err := exec.Command(tools.ffmpeg, args...).CombinedOutput(); err != nil {
		t.Fatal(err, string(b))
	}
	meta := tools.inspect(t.Context(), path)
	if meta.duration != 2 || meta.width != 320 || meta.height != 180 || len(meta.image) < 1000 || meta.codec != "mpeg4" {
		t.Fatalf("unexpected metadata: %f %dx%d %d %s", meta.duration, meta.width, meta.height, len(meta.image), meta.codec)
	}
	if entries, _ := fs.ReadDir(os.DirFS(root), "."); len(entries) != 1 {
		t.Fatal(entries)
	}
	s := openTestServer(t, t.TempDir())
	defer s.close()
	host, _ := registeredClients(t, s)
	host.call(200, "POST", "/api/admin/libraries", library{Name: "封面测试", Kind: "tv", Root: root})
	waitScan(t, s)
	videos, err := s.selectVideos("WHERE v.id=1")
	if err != nil || len(videos) != 1 || videos[0].Cover == 0 {
		t.Fatal(videos, err)
	}
	cover := s.coverPath(1, videos[0].Cover)
	host.call(200, "GET", "/api/videos/1/cover", nil)
	if err := os.Remove(cover); err != nil {
		t.Fatal(err)
	}
	host.call(204, "POST", "/api/admin/scan", nil)
	waitScan(t, s)
	host.call(200, "GET", "/api/videos/1/cover", nil)
}
